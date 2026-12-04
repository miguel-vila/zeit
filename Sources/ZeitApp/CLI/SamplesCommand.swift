#if DEBUG
import AppKit
import ArgumentParser
import Foundation

/// Collect pipeline samples and review them (debug builds only)
struct SamplesCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "samples",
        abstract: "Collect pipeline samples and review their classifications",
        subcommands: [
            SamplesStatusCommand.self,
            SamplesCollectCommand.self,
            SamplesStopCommand.self,
            SamplesReviewCommand.self,
        ],
        defaultSubcommand: SamplesStatusCommand.self
    )
}

// MARK: - Status

struct SamplesStatusCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show the collection and how many samples are reviewed"
    )

    func run() throws {
        let store = SampleStore.live
        switch store.collection() {
        case .collecting(let count, let goal):
            print("Collecting: \(count) of \(goal) samples")
        case .idle(let count):
            print("Not collecting: \(count) samples")
        }

        let reviews = store.samples().compactMap(\.review)
        let correct = reviews.filter { $0.verdict == .correct }.count
        print("Reviewed: \(reviews.count), correct: \(correct)")
        print("Directory: \(store.directory.path)")
    }
}

// MARK: - Collect

struct SamplesCollectCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "collect",
        abstract: "Sample every tracked tick until the goal is reached",
        discussion: """
        The goal counts every sample on disk, so a collection resumes where it \
        left off and stops by itself. Only ticks that track anyway are sampled; \
        the schedule, the stop flag and idle time still apply. The tracker must \
        be a debug build.
        """
    )

    @Option(name: .long, help: "Number of samples on disk to stop at")
    var goal: Int = SampleCollection.defaultGoal

    func validate() throws {
        guard goal > 0 else {
            throw ValidationError("--goal must be above 0")
        }
    }

    func run() throws {
        let store = SampleStore.live
        try store.startCollecting(goal: goal)
        switch store.collection() {
        case .collecting(let count, let goal):
            print("Collecting: \(count) of \(goal) samples")
        case .idle(let count):
            print("Already \(count) samples, which meets a goal of \(goal)")
        }
    }
}

// MARK: - Stop

struct SamplesStopCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "stop",
        abstract: "Stop collecting samples"
    )

    func run() throws {
        try SampleStore.live.stopCollecting()
        print("Not collecting")
    }
}

// MARK: - Review

struct SamplesReviewCommand: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "review",
        abstract: "Serve the review page on this machine until interrupted"
    )

    @Option(name: .long, help: "Port to listen on (0 picks a free one)")
    var port: UInt16 = 0

    @Flag(name: .long, help: "Do not open the page in the browser")
    var noOpen: Bool = false

    @Option(name: .long, help: "Review the samples in this directory instead of the data directory's")
    var directory: String?

    func run() async throws {
        var api = SampleReviewAPI.live
        if let directory {
            api = SampleReviewAPI(
                store: SampleStore(directory: URL(fileURLWithPath: (directory as NSString).expandingTildeInPath)),
                currentActivityTypes: api.currentActivityTypes
            )
        }
        let server = try await api.serve(port: port)
        print("Reviewing samples at \(server.url.absoluteString) (Ctrl-C to stop)")
        if !noOpen {
            NSWorkspace.shared.open(server.url)
        }
        while true {
            try await Task.sleep(nanoseconds: 3_600_000_000_000)
        }
    }
}
#endif
