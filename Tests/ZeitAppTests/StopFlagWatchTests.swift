import Foundation
import Testing

@testable import ZeitApp

/// The menubar reads the tracking state on a timer of its own. A pause made
/// outside the app — `zeit service stop`, a StreamDock key — used to wait for
/// that timer, so the menubar went on saying "Tracking active" for up to a
/// minute after the user paused, and read as the pause having failed.
@Suite
struct StopFlagWatchTests {
    /// How long a test gives the file system to report a change: long enough
    /// that a loaded machine does not fail the test, and waited out only by a
    /// test that expects no change at all.
    static let patience = Duration.seconds(2)

    /// Runs `body` with a directory of its own, removed afterwards.
    private func withDirectory(_ body: (URL) async throws -> Void) async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    /// An observer of `directory`, reading the pause the way the app does:
    /// the flag being there.
    private func watcher(on directory: URL) -> StopFlagObserver {
        let flag = directory.appendingPathComponent(".zeit_stop")
        return StopFlagObserver(directory: directory) {
            FileManager.default.fileExists(atPath: flag.path)
        }
    }

    /// Whether `observer` reports a change within `patience`. An observer
    /// answers one of these, a stream being read once.
    private func reportsAChange(_ observer: StopFlagObserver) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in observer.stream { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: Self.patience)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    @Test
    func aPauseIsReported() async throws {
        try await withDirectory { directory in
            let observer = watcher(on: directory)

            FileManager.default.createFile(
                atPath: directory.appendingPathComponent(".zeit_stop").path, contents: nil
            )

            let reported = await reportsAChange(observer)
            #expect(reported)
        }
    }

    @Test
    func aResumeIsReported() async throws {
        try await withDirectory { directory in
            let flag = directory.appendingPathComponent(".zeit_stop")
            FileManager.default.createFile(atPath: flag.path, contents: nil)
            let observer = watcher(on: directory)

            try FileManager.default.removeItem(at: flag)

            let reported = await reportsAChange(observer)
            #expect(reported)
        }
    }

    @Test
    func whatZeitWritesBesideTheFlagIsNotAPause() async throws {
        try await withDirectory { directory in
            let observer = watcher(on: directory)

            // What SQLite writes beside the database: it comes and goes while
            // Zeit records, and says nothing about the pause.
            FileManager.default.createFile(
                atPath: directory.appendingPathComponent("zeit.db-wal").path, contents: nil
            )

            let reported = await reportsAChange(observer)
            #expect(reported == false)
        }
    }
}
