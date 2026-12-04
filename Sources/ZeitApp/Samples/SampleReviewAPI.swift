#if DEBUG
import Foundation

/// The review page and the API behind it, which reads samples and records a
/// verdict on each.
///
/// ```text
/// GET    /                               the review page
/// GET    /api/samples                    every sample, the collection, the configured types
/// DELETE /api/samples/<id>               the sample, for good
/// GET    /api/samples/<id>/screens/<n>   screenshot n, from 1
/// PUT    /api/samples/<id>/review        body: a SampleVerdict; answers the saved review
/// DELETE /api/samples/<id>/review
/// ```
struct SampleReviewAPI: Sendable {
    let store: SampleStore
    /// The configured types, offered for samples taken before each sample
    /// recorded its own.
    let currentActivityTypes: @Sendable () async -> [ActivityType]
    var now: @Sendable () -> Date = { Date() }

    static let live = SampleReviewAPI(
        store: .live,
        currentActivityTypes: { (try? await DatabaseHelper().getActivityTypes()) ?? [] }
    )

    /// Serve the page on this machine only. Port 0 picks a free one.
    func serve(port: UInt16 = 0) async throws -> LoopbackHTTPServer {
        try await LoopbackHTTPServer.start(port: port) { request in
            await respond(to: request)
        }
    }

    func respond(to request: HTTPRequest) async -> HTTPResponse {
        switch (request.method, Route(request.pathComponents)) {
        case ("GET", .page):
            return HTTPResponse(
                status: 200,
                contentType: "text/html; charset=utf-8",
                body: Data(SampleReviewPage.html.utf8)
            )

        case ("GET", .samples):
            return .json(
                Index(
                    collection: CollectionState(store.collection()),
                    activityTypes: await currentActivityTypes(),
                    samples: store.samples().map(SampleJSON.init)
                ),
                encoder: SampleStore.encoder
            )

        case ("GET", .screen(let id, let screen)):
            guard let file = store.screenshot(of: id, screen: screen),
                  let data = try? Data(contentsOf: file)
            else { return .notFound }
            return HTTPResponse(status: 200, contentType: "image/png", body: data)

        case ("PUT", .review(let id)):
            guard store.ids().contains(id) else { return .notFound }
            let verdict: SampleVerdict
            do {
                verdict = try SampleStore.decoder.decode(SampleVerdict.self, from: request.body)
            } catch {
                return .text("Not a verdict: \(error)", status: 400)
            }
            let review = SampleReview(verdict: verdict, reviewedAt: now())
            do {
                try store.saveReview(review, of: id)
            } catch {
                return .text("Could not save the review: \(error.localizedDescription)", status: 500)
            }
            return .json(review, encoder: SampleStore.encoder)

        case ("DELETE", .sample(let id)):
            guard store.ids().contains(id) else { return .notFound }
            do {
                try store.delete(id)
            } catch {
                return .text("Could not delete the sample: \(error.localizedDescription)", status: 500)
            }
            return .noContent

        case ("DELETE", .review(let id)):
            guard store.ids().contains(id) else { return .notFound }
            do {
                try store.clearReview(of: id)
            } catch {
                return .text("Could not clear the review: \(error.localizedDescription)", status: 500)
            }
            return .noContent

        case (_, .unknown):
            return .notFound

        default:
            return .text("Method not allowed", status: 405)
        }
    }

    /// What a path names. A sample id that is not in the sample naming form
    /// is no route at all, so no handler sees one.
    private enum Route {
        case page
        case samples
        case sample(SampleID)
        case screen(SampleID, Int)
        case review(SampleID)
        case unknown

        init(_ parts: [String]) {
            switch parts.count {
            case 0:
                self = .page
            case 2 where parts == ["api", "samples"]:
                self = .samples
            case 3 where parts[0...1] == ["api", "samples"]:
                self = SampleID(rawValue: parts[2]).map(Route.sample) ?? .unknown
            case 4 where parts[0...1] == ["api", "samples"] && parts[3] == "review":
                self = SampleID(rawValue: parts[2]).map(Route.review) ?? .unknown
            case 5 where parts[0...1] == ["api", "samples"] && parts[3] == "screens":
                if let id = SampleID(rawValue: parts[2]), let screen = Int(parts[4]) {
                    self = .screen(id, screen)
                } else {
                    self = .unknown
                }
            default:
                self = .unknown
            }
        }
    }

    // MARK: - Wire Shapes

    private struct Index: Encodable {
        let collection: CollectionState
        let activityTypes: [ActivityType]
        let samples: [SampleJSON]
    }

    /// `goal` is absent unless a collection is running.
    private struct CollectionState: Encodable {
        let count: Int
        let goal: Int?

        init(_ collection: SampleCollection) {
            count = collection.count
            if case .collecting(_, let goal) = collection {
                self.goal = goal
            } else {
                goal = nil
            }
        }
    }

    private struct SampleJSON: Encodable {
        let id: String
        let screenCount: Int
        let vision: VisionRecord
        let classification: ClassificationRecord
        let review: SampleReview?

        init(_ sample: Sample) {
            id = sample.id.rawValue
            screenCount = sample.screenCount
            vision = sample.vision
            classification = sample.classification
            review = sample.review
        }
    }
}
#endif
