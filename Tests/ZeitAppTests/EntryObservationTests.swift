import Foundation
import GRDB
import Testing

@testable import ZeitApp

/// Entries live as a JSON array in one column, so the decoder is the only thing
/// standing between a stored day and the shape the code expects. It has to read
/// both: what Zeit writes now, and what it wrote while idle was an activity.
@Suite
struct EntryCodingTests {
    /// A day as it was stored before the split: the classification inline, with
    /// `idle` as one of the activity ids.
    private let legacyDay = """
        [
          {
            "timestamp": "2026-12-01T13:59:29Z",
            "activity": "idle",
            "description": "System idle for 30443 seconds",
            "device": "Miguel's MacBook Pro"
          },
          {
            "timestamp": "2026-12-01T14:00:29Z",
            "activity": "work_coding",
            "reasoning": "An editor is open on a Swift file",
            "description": "Writing Swift in Xcode",
            "device": "Miguel's MacBook Pro"
          },
          {
            "timestamp": "2026-12-01T14:01:29Z",
            "activity": "retired_type"
          }
        ]
        """

    private func decode(_ json: String) throws -> [ActivityEntry] {
        try JSONDecoder().decode([ActivityEntry].self, from: Data(json.utf8))
    }

    private func encode(_ entries: [ActivityEntry]) throws -> String {
        String(decoding: try JSONEncoder().encode(entries), as: UTF8.self)
    }

    @Test
    func aLegacyClassifiedEntryKeepsItsReasoningAndDescription() throws {
        let entries = try decode(legacyDay)

        #expect(entries[1].observation == .classified(
            .workCoding,
            reasoning: "An editor is open on a Swift file",
            description: "Writing Swift in Xcode"
        ))
        #expect(entries[1].device == "Miguel's MacBook Pro")
    }

    /// The reading is not recovered from the description it was phrased into:
    /// nothing ever read it, and parsing prose to get a number back would make
    /// the sentence a format.
    @Test
    func aLegacyIdleEntryBecomesAnIdleObservationWithoutItsReading() throws {
        let entries = try decode(legacyDay)

        #expect(entries[0].observation == .idle(seconds: nil))
        #expect(entries[0].activity == nil)
        #expect(entries[0].device == "Miguel's MacBook Pro")
    }

    /// An id the catalog has lost is still a classification, not an absence:
    /// the entry says what was on screen, and only the catalog has forgotten.
    @Test
    func aLegacyEntryNamingAnUnknownTypeStaysClassified() throws {
        let entries = try decode(legacyDay)

        #expect(entries[2].activity == Activity(rawValue: "retired_type"))
        #expect(entries[2].reasoning == nil)
        #expect(entries[2].device == nil)
    }

    @Test
    func bothObservationsSurviveARoundTrip() throws {
        let written = [
            ActivityEntry(
                timestamp: "2026-12-01T19:13:39Z",
                activity: .workCoding,
                reasoning: "An editor is open",
                description: "Writing Swift",
                device: "Work MBP"
            ),
            ActivityEntry(
                timestamp: "2026-12-01T19:14:39Z",
                observation: .idle(seconds: 312),
                device: "Work MBP"
            ),
        ]

        #expect(try decode(try encode(written)) == written)
    }

    /// Appending to a day re-encodes the whole day, so a legacy entry is read
    /// and written back on the next tick. Decoding what that produced has to
    /// give the same entry, or a day would drift every time it was appended to.
    @Test
    func aLegacyDayIsStableOnceRewritten() throws {
        let once = try decode(legacyDay)
        let twice = try decode(try encode(once))

        #expect(once == twice)
    }

    /// The legacy keys are read, never written: a rewritten day leaves the old
    /// shape behind rather than storing both.
    @Test
    func encodingWritesTheObservationAndNoLegacyKeys() throws {
        let json = try encode(try decode(legacyDay))

        #expect(json.contains("\"observation\""))
        #expect(!json.contains("\"activity\":\"idle\""))
        #expect(json.contains("\"kind\":\"idle\""))
    }

    @Test
    func anEntryThatIsNeitherShapeFailsToDecode() throws {
        #expect(throws: (any Error).self) {
            try decode("""
                [{"timestamp": "2026-12-01T19:13:39Z", "device": "Work MBP"}]
                """)
        }
    }
}

/// The stored shape is converted once, rather than day by day as each is next
/// appended to.
@Suite
struct EntryObservationMigrationTests {
    private func databaseWithStoredDay(_ json: String) throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try ZeitDatabase.migrator.migrate(queue, upTo: "activity-group")

        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO daily_activities (date, activities, created_at, updated_at)
                    VALUES ('2026-12-01', ?, '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z')
                    """,
                arguments: [json]
            )
        }

        return queue
    }

    private func storedDay(in queue: DatabaseQueue) throws -> String {
        try queue.read { db in
            try String.fetchOne(
                db, sql: "SELECT activities FROM daily_activities WHERE date = '2026-12-01'"
            ) ?? ""
        }
    }

    private let legacyDay = """
        [{"timestamp":"2026-12-01T13:59:29Z","activity":"idle",\
        "description":"System idle for 30443 seconds","device":"Work MBP"},\
        {"timestamp":"2026-12-01T14:00:29Z","activity":"work_coding",\
        "reasoning":"An editor is open","description":"Writing Swift","device":"Work MBP"}]
        """

    @Test
    func theStoredDayIsRewrittenWithoutLosingAnEntry() throws {
        let queue = try databaseWithStoredDay(legacyDay)

        try ZeitDatabase.migrator.migrate(queue)

        let stored = try storedDay(in: queue)
        #expect(stored.contains("\"observation\""))
        #expect(!stored.contains("System idle for 30443 seconds"))

        let entries = try JSONDecoder().decode(
            [ActivityEntry].self, from: Data(stored.utf8)
        )
        #expect(entries.map(\.observation) == [
            .idle(seconds: nil),
            .classified(
                .workCoding, reasoning: "An editor is open", description: "Writing Swift"
            ),
        ])
    }

    /// A row nothing can decode keeps its bytes. It is still readable through
    /// the legacy path, which beats a migration that drops what it could not
    /// understand.
    @Test
    func aRowThatCannotBeDecodedIsLeftAlone() throws {
        let damaged = "[{\"timestamp\":\"2026-12-01T13:59:29Z\"},{truncated"
        let queue = try databaseWithStoredDay(damaged)

        try ZeitDatabase.migrator.migrate(queue)

        #expect(try storedDay(in: queue) == damaged)
    }

    /// `updated_at` says when the day's entries last changed, and re-encoding
    /// them changed none of them.
    @Test
    func rewritingTheShapeDoesNotTouchWhenTheDayWasUpdated() throws {
        let queue = try databaseWithStoredDay(legacyDay)

        try ZeitDatabase.migrator.migrate(queue)

        let updatedAt = try queue.read { db in
            try String.fetchOne(
                db, sql: "SELECT updated_at FROM daily_activities WHERE date = '2026-12-01'"
            )
        }
        #expect(updatedAt == "2026-12-01T00:00:00Z")
    }
}

/// Appending re-encodes the whole day, so what the decoder makes of the day
/// already stored decides what survives the write.
@Suite
struct AppendingToAStoredDayTests
{
    private func database(storing json: String?) throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try ZeitDatabase.migrator.migrate(queue, upTo: "activity-group")

        if let json {
            try queue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO daily_activities (date, activities, created_at, updated_at)
                        VALUES ('2026-12-01', ?, '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z')
                        """,
                    arguments: [json]
                )
            }
        }

        try ZeitDatabase.prepare(queue)
        return queue
    }

    private let newEntry = ActivityEntry(
        timestamp: "2026-12-01T19:13:39Z",
        activity: .workCoding,
        reasoning: "An editor is open",
        description: "Writing Swift",
        device: "Work MBP"
    )

    @Test
    func anAppendKeepsTheEntriesTheDayAlreadyHeld() async throws {
        let queue = try database(storing: """
            [{"timestamp":"2026-12-01T13:59:29Z","activity":"idle","device":"Work MBP"}]
            """)
        let db = DatabaseHelper(queue: queue)

        try await db.insertActivity(newEntry)

        let record = try await db.getDayRecord(date: "2026-12-01")
        #expect(record?.activities.map(\.observation) == [
            .idle(seconds: nil),
            .classified(
                .workCoding, reasoning: "An editor is open", description: "Writing Swift"
            ),
        ])
    }

    /// The bug this guards: an append that treated an unreadable day as an
    /// empty one replaced every entry in it with the one being written.
    @Test
    func anAppendToADayThatCannotBeDecodedFailsAndChangesNothing() async throws {
        let damaged = "[{\"timestamp\":\"2026-12-01T13:59:29Z\"},{truncated"
        let queue = try database(storing: damaged)
        let db = DatabaseHelper(queue: queue)

        await #expect(throws: (any Error).self) {
            try await db.insertActivity(newEntry)
        }

        let stored = try await queue.read { db in
            try String.fetchOne(
                db, sql: "SELECT activities FROM daily_activities WHERE date = '2026-12-01'"
            )
        }
        #expect(stored == damaged)
    }

    @Test
    func thefirstEntryOfADayCreatesTheRow() async throws {
        let db = DatabaseHelper(queue: try database(storing: nil))

        try await db.insertActivity(newEntry)

        let record = try await db.getDayRecord(date: "2026-12-01")
        #expect(record?.activities == [newEntry])
    }
}
