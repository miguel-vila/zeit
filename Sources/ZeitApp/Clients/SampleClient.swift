#if DEBUG
import AppKit
import Dependencies
import DependenciesMacros
import Foundation

// MARK: - Client Interface

/// Sample collection and review, for the menubar's debug section.
@DependencyClient
struct SampleClient: Sendable {
    var collection: @Sendable () -> SampleCollection = { .idle(count: 0) }

    /// Have the tracker sample every tick until `goal` samples are on disk.
    var startCollecting: @Sendable (_ goal: Int) throws -> Void

    var stopCollecting: @Sendable () throws -> Void

    /// Serve the review page, unless it is served already, and open it in the
    /// browser.
    var openReview: @Sendable () async throws -> Void
}

// MARK: - Dependency Registration

extension DependencyValues {
    var sampleClient: SampleClient {
        get { self[SampleClient.self] }
        set { self[SampleClient.self] = newValue }
    }
}

// MARK: - Live Implementation

extension SampleClient: DependencyKey {
    static let liveValue: SampleClient = {
        let store = SampleStore.live
        let host = ReviewHost()
        return SampleClient(
            collection: { store.collection() },
            startCollecting: { goal in try store.startCollecting(goal: goal) },
            stopCollecting: { try store.stopCollecting() },
            openReview: {
                let url = try await host.url()
                _ = await MainActor.run { NSWorkspace.shared.open(url) }
            }
        )
    }()

    /// Inert, so a feature test that refreshes the menubar sees no collection
    /// and needs nothing set up for it.
    static let testValue = SampleClient(
        collection: { .idle(count: 0) },
        startCollecting: { _ in },
        stopCollecting: {},
        openReview: {}
    )
}

/// The one review server the app runs, started on first use and kept for the
/// app's lifetime so the page stays open across menubar visits.
private actor ReviewHost {
    private var server: LoopbackHTTPServer?

    func url() async throws -> URL {
        if let server { return server.url }
        let started = try await SampleReviewAPI.live.serve()
        server = started
        return started.url
    }
}
#endif
