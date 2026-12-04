#if DEBUG
import Foundation

// MARK: - Records

/// What the vision stage saw and said, as `vision.json` holds it.
///
/// The records are the on-disk format: the files are these types encoded, so
/// the writer and every reader agree by construction. Fields added after the
/// first samples were taken are optional, so those samples still read.
struct VisionRecord: Codable, Equatable, Sendable {
    /// When the screenshots were taken.
    let timestamp: Date
    let activeScreen: Int?
    let frontmostApp: String?
    let model: String
    let prompt: String
    let thinking: String?
    let response: String
    let timing: StageTiming?
}

/// What the classification stage was given and answered, as
/// `classification.json` holds it.
struct ClassificationRecord: Codable, Equatable, Sendable {
    let model: String
    let provider: String
    /// The text the model was given, schema hint included.
    let prompt: String
    /// The types the model could choose from, as configured at the time.
    let activityTypes: [ActivityType]?
    let thinking: String?
    let response: String
    let parsedActivity: String
    let parsedReasoning: String?
    let timing: StageTiming?
}

/// Everything a sample is made from, before it is written.
struct SampleData {
    let screenshotURLs: [URL]
    let vision: VisionRecord
    let classification: ClassificationRecord
}

// MARK: - Identity

/// A sample's name: the moment its screenshots were taken, to the second, in
/// local time, with dashes for colons so it is a valid file name.
///
/// Only names in this form can be built, so an id taken from a request cannot
/// point outside the samples directory.
struct SampleID: Hashable, Comparable, Sendable, CustomStringConvertible {
    let rawValue: String

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return formatter
    }()

    init(date: Date) {
        rawValue = Self.formatter.string(from: date)
    }

    init?(rawValue: String) {
        guard let date = Self.formatter.date(from: rawValue),
              Self.formatter.string(from: date) == rawValue
        else { return nil }
        self.rawValue = rawValue
    }

    var description: String { rawValue }

    static func < (lhs: SampleID, rhs: SampleID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Review

/// A person's judgement of a sample's final classification.
///
/// Coded flat, as `{"verdict": "incorrect", "note": ..., "expected_activity": ...}`,
/// which is both how `review.json` stores it and how the review page sends it.
enum SampleVerdict: Codable, Equatable, Sendable {
    case correct
    /// `note` is never blank: a wrong answer is only useful with the reason.
    /// `expectedActivity` is the type that should have been chosen, if known.
    case incorrect(note: String, expectedActivity: String?)

    private enum CodingKeys: String, CodingKey {
        case verdict, note, expectedActivity
    }

    private enum Kind: String, Codable {
        case correct, incorrect
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .verdict) {
        case .correct:
            self = .correct
        case .incorrect:
            let note = try container.decode(String.self, forKey: .note)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !note.isEmpty else {
                throw DecodingError.dataCorruptedError(
                    forKey: .note,
                    in: container,
                    debugDescription: "An incorrect verdict needs a note saying why"
                )
            }
            let expected = try container.decodeIfPresent(String.self, forKey: .expectedActivity)
            self = .incorrect(note: note, expectedActivity: expected?.isEmpty == true ? nil : expected)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .correct:
            try container.encode(Kind.correct, forKey: .verdict)
        case .incorrect(let note, let expectedActivity):
            try container.encode(Kind.incorrect, forKey: .verdict)
            try container.encode(note, forKey: .note)
            try container.encodeIfPresent(expectedActivity, forKey: .expectedActivity)
        }
    }
}

/// A verdict and when it was given, as `review.json` holds it: the verdict's
/// fields with `reviewed_at` beside them.
struct SampleReview: Codable, Equatable, Sendable {
    let verdict: SampleVerdict
    let reviewedAt: Date

    private enum CodingKeys: String, CodingKey {
        case reviewedAt
    }

    init(verdict: SampleVerdict, reviewedAt: Date) {
        self.verdict = verdict
        self.reviewedAt = reviewedAt
    }

    init(from decoder: Decoder) throws {
        verdict = try SampleVerdict(from: decoder)
        reviewedAt = try decoder.container(keyedBy: CodingKeys.self).decode(Date.self, forKey: .reviewedAt)
    }

    func encode(to encoder: Encoder) throws {
        try verdict.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(reviewedAt, forKey: .reviewedAt)
    }
}

// MARK: - Collection

/// Whether the tracker is gathering samples toward a goal.
///
/// The goal is a number of samples on disk, not of samples taken since it was
/// set, so a collection resumes where it left off and stops by itself.
enum SampleCollection: Equatable, Sendable {
    case idle(count: Int)
    /// `count` is always below `goal`.
    case collecting(count: Int, goal: Int)

    /// How many samples a collection aims for unless told otherwise.
    static let defaultGoal = 200

    var count: Int {
        switch self {
        case .idle(let count), .collecting(let count, _): return count
        }
    }

    var isCollecting: Bool {
        if case .collecting = self { return true }
        return false
    }
}

// MARK: - Sample

/// One stored run of the pipeline, read back.
struct Sample: Equatable, Sendable {
    let id: SampleID
    let vision: VisionRecord
    let classification: ClassificationRecord
    /// Screenshots are numbered from 1, in screen order.
    let screenCount: Int
    let review: SampleReview?
}

// MARK: - Store

/// The samples directory: one subdirectory per sample, holding its
/// screenshots, the two stage records and, once reviewed, `review.json`.
///
/// ```text
/// samples/
/// ├── collection.json          # {"goal": 200} while collecting
/// └── 2026-02-27T14-30-00/
///     ├── screen_1.png
///     ├── vision.json
///     ├── classification.json
///     └── review.json
/// ```
///
/// Samples are deleted only on request, never by age. They are taken on
/// request or toward a bounded goal, and a reviewed set is worth keeping for
/// as long as it is used.
struct SampleStore: Sendable {
    let directory: URL

    static let live = SampleStore(
        directory: ZeitConfig.dataDir.appendingPathComponent("samples")
    )

    /// Encodes every file and every API response, so both are snake_case
    /// with internet dates.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private static let visionFile = "vision.json"
    private static let classificationFile = "classification.json"
    private static let reviewFile = "review.json"
    private static let collectionFile = "collection.json"

    private var fm: FileManager { .default }

    // MARK: Writing

    /// Write a sample and return its directory.
    ///
    /// The sample is assembled in a hidden directory and moved into place, so
    /// a reader never finds one half written. A write that reaches the
    /// collection's goal ends the collection.
    @discardableResult
    func write(_ data: SampleData) throws -> URL {
        let id = SampleID(date: data.vision.timestamp)
        let destination = directory.appendingPathComponent(id.rawValue)
        let staging = directory.appendingPathComponent(".\(id.rawValue)-\(UUID().uuidString)")

        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            for (index, screenshot) in data.screenshotURLs.enumerated() {
                try fm.copyItem(at: screenshot, to: staging.appendingPathComponent(Self.screenFile(index + 1)))
            }
            try Self.encoder.encode(data.vision)
                .write(to: staging.appendingPathComponent(Self.visionFile))
            try Self.encoder.encode(data.classification)
                .write(to: staging.appendingPathComponent(Self.classificationFile))
            try fm.moveItem(at: staging, to: destination)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }

        if let goal = readGoal(), ids().count >= goal {
            try? fm.removeItem(at: collectionURL)
        }

        return destination
    }

    // MARK: Reading

    /// Every sample's id, oldest first.
    func ids() -> [SampleID] {
        let names = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        return names
            .compactMap(SampleID.init(rawValue:))
            .filter { isDirectory(url(of: $0)) }
            .sorted()
    }

    func sample(_ id: SampleID) throws -> Sample {
        let dir = url(of: id)
        let vision = try Self.decoder.decode(
            VisionRecord.self,
            from: Data(contentsOf: dir.appendingPathComponent(Self.visionFile))
        )
        let classification = try Self.decoder.decode(
            ClassificationRecord.self,
            from: Data(contentsOf: dir.appendingPathComponent(Self.classificationFile))
        )
        let screenCount = (1...).prefix { fm.fileExists(atPath: dir.appendingPathComponent(Self.screenFile($0)).path) }.count

        return Sample(
            id: id,
            vision: vision,
            classification: classification,
            screenCount: screenCount,
            review: try review(of: id)
        )
    }

    /// Every sample that reads, oldest first. One that does not — written by
    /// an older format this one cannot decode — is left out rather than
    /// hiding all the others.
    func samples() -> [Sample] {
        ids().compactMap { try? sample($0) }
    }

    /// The file of screenshot `screen`, counted from 1, if the sample has it.
    func screenshot(of id: SampleID, screen: Int) -> URL? {
        guard screen >= 1 else { return nil }
        let file = url(of: id).appendingPathComponent(Self.screenFile(screen))
        return fm.fileExists(atPath: file.path) ? file : nil
    }

    // MARK: Reviews

    func review(of id: SampleID) throws -> SampleReview? {
        let file = url(of: id).appendingPathComponent(Self.reviewFile)
        guard fm.fileExists(atPath: file.path) else { return nil }
        return try Self.decoder.decode(SampleReview.self, from: Data(contentsOf: file))
    }

    func saveReview(_ review: SampleReview, of id: SampleID) throws {
        guard isDirectory(url(of: id)) else { throw SampleStoreError.noSuchSample(id) }
        try Self.encoder.encode(review)
            .write(to: url(of: id).appendingPathComponent(Self.reviewFile), options: .atomic)
    }

    func clearReview(of id: SampleID) throws {
        let file = url(of: id).appendingPathComponent(Self.reviewFile)
        if fm.fileExists(atPath: file.path) {
            try fm.removeItem(at: file)
        }
    }

    // MARK: Deleting

    /// Delete a sample with everything in it, its review included.
    ///
    /// The directory is first renamed out of sight, so a reader finds the
    /// sample whole or not at all. A running collection counts what is on
    /// disk, so it takes another sample in this one's place.
    func delete(_ id: SampleID) throws {
        let dir = url(of: id)
        guard isDirectory(dir) else { throw SampleStoreError.noSuchSample(id) }
        let doomed = directory.appendingPathComponent(".\(id.rawValue)-deleted-\(UUID().uuidString)")
        try fm.moveItem(at: dir, to: doomed)
        try fm.removeItem(at: doomed)
    }

    // MARK: Collection

    func collection() -> SampleCollection {
        let count = ids().count
        if let goal = readGoal(), count < goal {
            return .collecting(count: count, goal: goal)
        }
        return .idle(count: count)
    }

    func startCollecting(goal: Int = SampleCollection.defaultGoal) throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encoder.encode(GoalFile(goal: goal)).write(to: collectionURL, options: .atomic)
    }

    func stopCollecting() throws {
        if fm.fileExists(atPath: collectionURL.path) {
            try fm.removeItem(at: collectionURL)
        }
    }

    // MARK: Private

    private struct GoalFile: Codable {
        let goal: Int
    }

    private var collectionURL: URL {
        directory.appendingPathComponent(Self.collectionFile)
    }

    private func readGoal() -> Int? {
        guard let data = try? Data(contentsOf: collectionURL) else { return nil }
        return (try? Self.decoder.decode(GoalFile.self, from: data))?.goal
    }

    private func url(of id: SampleID) -> URL {
        directory.appendingPathComponent(id.rawValue)
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func screenFile(_ screen: Int) -> String {
        "screen_\(screen).png"
    }
}

enum SampleStoreError: LocalizedError {
    case noSuchSample(SampleID)

    var errorDescription: String? {
        switch self {
        case .noSuchSample(let id):
            return "No sample named \(id)"
        }
    }
}
#endif
