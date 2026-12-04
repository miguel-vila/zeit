import Foundation
import Testing

@testable import ZeitApp

/// Samples are the evaluation set for the classification pipeline: a
/// collection gathers them while the tracker runs, and the review page records
/// a verdict on each. The store is the only code that knows their layout.
@Suite
struct SampleStoreTests {
    private let start = Date(timeIntervalSince1970: 1_767_610_800)

    /// Runs `body` with a store in a directory of its own, removed afterwards.
    private func withStore(_ body: (SampleStore, URL) async throws -> Void) async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try await body(SampleStore(directory: root.appendingPathComponent("samples")), root)
    }

    /// A sample taken `offset` seconds after `start`, with `screens` screenshots.
    private func sampleData(_ offset: TimeInterval, screens: Int = 2, in root: URL) throws -> SampleData {
        let shots = try (1...screens).map { n -> URL in
            let url = root.appendingPathComponent("capture-\(offset)-\(n).png")
            try Data("png \(n)".utf8).write(to: url)
            return url
        }
        return SampleData(
            screenshotURLs: shots,
            vision: VisionRecord(
                timestamp: start.addingTimeInterval(offset),
                activeScreen: 2,
                frontmostApp: "Xcode",
                model: "qwen3-vl:4b",
                prompt: "Describe",
                thinking: nil,
                response: "Editing Swift in Xcode",
                timing: StageTiming(loadSeconds: 1.5, generateSeconds: 20)
            ),
            classification: ClassificationRecord(
                model: "qwen3:8b",
                provider: "mlx",
                prompt: "Classify",
                activityTypes: ActivityCatalog.starterSet,
                thinking: "It is code",
                response: #"{"main_activity": "work_coding", "reasoning": "Xcode"}"#,
                parsedActivity: "work_coding",
                parsedReasoning: "Xcode",
                timing: StageTiming(loadSeconds: 3, generateSeconds: 40)
            )
        )
    }

    // MARK: - Writing and reading

    @Test
    func aWrittenSampleReadsBackWhole() async throws {
        try await withStore { store, root in
            let data = try sampleData(0, in: root)
            try store.write(data)

            let id = try #require(store.ids().first)
            let sample = try store.sample(id)

            #expect(sample.vision == data.vision)
            #expect(sample.classification == data.classification)
            #expect(sample.screenCount == 2)
            #expect(sample.review == nil)
            #expect(try Data(contentsOf: #require(store.screenshot(of: id, screen: 2))) == Data("png 2".utf8))
            #expect(store.screenshot(of: id, screen: 3) == nil)
        }
    }

    @Test
    func samplesListOldestFirst() async throws {
        try await withStore { store, root in
            for offset in [120.0, 0, 60] {
                try store.write(sampleData(offset, in: root))
            }

            #expect(store.samples().map(\.vision.timestamp) == [
                start, start.addingTimeInterval(60), start.addingTimeInterval(120),
            ])
        }
    }

    /// A sample is assembled out of sight, so a half-written one is never
    /// listed, and neither is anything else in the directory.
    @Test
    func onlyFinishedSampleDirectoriesAreListed() async throws {
        try await withStore { store, root in
            try store.write(sampleData(0, in: root))
            let fm = FileManager.default
            try fm.createDirectory(
                at: store.directory.appendingPathComponent(".2026-01-05T12-00-00-staging"),
                withIntermediateDirectories: true
            )
            try fm.createDirectory(at: store.directory.appendingPathComponent("notes"), withIntermediateDirectories: true)
            try store.startCollecting(goal: 10)

            #expect(store.ids().count == 1)
        }
    }

    /// Samples taken before timings and the type snapshot were recorded.
    @Test
    func aSampleInTheFirstFormatStillReads() async throws {
        try await withStore { store, _ in
            let dir = store.directory.appendingPathComponent("2026-02-27T01-34-27")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(#"""
            {"active_screen": 2, "frontmost_app": "System Settings", "model": "qwen3-vl:4b",
             "prompt": "p", "response": "r", "timestamp": "2026-02-27T06:34:27Z"}
            """#.utf8).write(to: dir.appendingPathComponent("vision.json"))
            try Data(#"""
            {"model": "qwen3:8b", "provider": "mlx", "prompt": "p", "thinking": "t", "response": "{}",
             "parsed_activity": "personal_ai_use", "parsed_reasoning": "AI"}
            """#.utf8).write(to: dir.appendingPathComponent("classification.json"))

            let sample = try #require(store.samples().first)

            #expect(sample.classification.parsedActivity == "personal_ai_use")
            #expect(sample.classification.activityTypes == nil)
            #expect(sample.vision.timing == nil)
            #expect(sample.screenCount == 0)
        }
    }

    // MARK: - Collection

    @Test
    func aCollectionEndsWhenItsGoalIsReached() async throws {
        try await withStore { store, root in
            #expect(store.collection() == .idle(count: 0))

            try store.startCollecting(goal: 2)
            #expect(store.collection() == .collecting(count: 0, goal: 2))

            try store.write(sampleData(0, in: root))
            #expect(store.collection() == .collecting(count: 1, goal: 2))

            try store.write(sampleData(60, in: root))
            #expect(store.collection() == .idle(count: 2))
            #expect(!FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("collection.json").path))
        }
    }

    /// The goal counts samples on disk, so a goal already met never collects.
    @Test
    func aGoalAlreadyMetDoesNotCollect() async throws {
        try await withStore { store, root in
            try store.write(sampleData(0, in: root))
            try store.startCollecting(goal: 1)

            #expect(store.collection() == .idle(count: 1))
        }
    }

    @Test
    func aStoppedCollectionIsIdle() async throws {
        try await withStore { store, _ in
            try store.startCollecting(goal: 5)
            try store.stopCollecting()

            #expect(store.collection() == .idle(count: 0))
        }
    }

    // MARK: - Reviews

    @Test
    func aReviewIsStoredBesideItsSampleAndCanBeCleared() async throws {
        try await withStore { store, root in
            try store.write(sampleData(0, in: root))
            let id = try #require(store.ids().first)
            let review = SampleReview(
                verdict: .incorrect(note: "This is a personal repo", expectedActivity: "project_coding"),
                reviewedAt: start
            )

            try store.saveReview(review, of: id)
            #expect(try store.sample(id).review == review)

            try store.clearReview(of: id)
            #expect(try store.sample(id).review == nil)
        }
    }

    /// The file is flat and snake_case: the verdict's fields beside the time.
    @Test
    func aReviewIsWrittenFlat() throws {
        let review = SampleReview(
            verdict: .incorrect(note: "Personal repo", expectedActivity: "project_coding"),
            reviewedAt: start
        )
        let object = try JSONSerialization.jsonObject(with: SampleStore.encoder.encode(review)) as? [String: String]

        #expect(object == [
            "verdict": "incorrect",
            "note": "Personal repo",
            "expected_activity": "project_coding",
            "reviewed_at": "2026-01-05T11:00:00Z",
        ])
    }

    struct VerdictCase: CustomTestStringConvertible, Sendable {
        let json: String
        let verdict: SampleVerdict?
        var testDescription: String { json }
    }

    @Test(arguments: [
        VerdictCase(json: #"{"verdict": "correct"}"#, verdict: .correct),
        VerdictCase(
            json: #"{"verdict": "incorrect", "note": " Personal repo ", "expected_activity": "project_coding"}"#,
            verdict: .incorrect(note: "Personal repo", expectedActivity: "project_coding")
        ),
        VerdictCase(
            json: #"{"verdict": "incorrect", "note": "Personal repo", "expected_activity": ""}"#,
            verdict: .incorrect(note: "Personal repo", expectedActivity: nil)
        ),
        VerdictCase(json: #"{"verdict": "incorrect", "note": "  "}"#, verdict: nil),
        VerdictCase(json: #"{"verdict": "incorrect"}"#, verdict: nil),
        VerdictCase(json: #"{"verdict": "maybe"}"#, verdict: nil),
    ])
    func aVerdictDecodesOnlyWhenComplete(_ testCase: VerdictCase) {
        let decoded = try? SampleStore.decoder.decode(SampleVerdict.self, from: Data(testCase.json.utf8))
        #expect(decoded == testCase.verdict)
    }

    // MARK: - Deleting

    @Test
    func aDeletedSampleIsGoneWithItsReview() async throws {
        try await withStore { store, root in
            try store.write(sampleData(0, in: root))
            try store.write(sampleData(60, in: root))
            let (first, second) = try (#require(store.ids().first), #require(store.ids().last))
            try store.saveReview(SampleReview(verdict: .correct, reviewedAt: start), of: first)

            try store.delete(first)

            #expect(store.ids() == [second])
            #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path) == [second.rawValue])
            #expect(throws: SampleStoreError.self) { try store.delete(first) }
        }
    }

    /// The goal counts samples on disk, so a deleted one is taken again.
    @Test
    func aCollectionReplacesADeletedSample() async throws {
        try await withStore { store, root in
            try store.write(sampleData(0, in: root))
            try store.startCollecting(goal: 1)
            #expect(store.collection() == .idle(count: 1))

            try store.startCollecting(goal: 2)
            try store.delete(#require(store.ids().first))

            #expect(store.collection() == .collecting(count: 0, goal: 2))
        }
    }

    // MARK: - Identity

    @Test(arguments: ["2026-02-27T01-34-27"])
    func aSampleNameIsAnID(_ name: String) {
        #expect(SampleID(rawValue: name)?.rawValue == name)
    }

    @Test(arguments: ["..", "../conf.yml", "2026-02-27T01-34-27/..", "2026-02-27", "2026-02-30T01-34-27", ".2026-02-27T01-34-27"])
    func anythingElseIsNot(_ name: String) {
        #expect(SampleID(rawValue: name) == nil)
    }
}
