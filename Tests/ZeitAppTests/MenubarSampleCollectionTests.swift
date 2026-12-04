import ComposableArchitecture
import Foundation
import Testing

@testable import ZeitApp

/// The debug section's one control for a collection: it starts one toward the
/// default goal, stops one that runs, and says so when a goal is already met.
@Suite
@MainActor
struct MenubarSampleCollectionTests {
    @Test
    func startingACollectionAimsForTheDefaultGoal() async {
        let goal = LockIsolated<Int?>(nil)

        let store = TestStore(initialState: MenubarFeature.State()) {
            MenubarFeature()
        } withDependencies: {
            $0.sampleClient.startCollecting = { goal.setValue($0) }
            $0.sampleClient.collection = { .collecting(count: 3, goal: SampleCollection.defaultGoal) }
        }

        await store.send(.toggleSampleCollection)
        await store.receive(\.sampleCollectionUpdated) {
            $0.sampleCollection = .collecting(count: 3, goal: SampleCollection.defaultGoal)
        }

        #expect(goal.value == SampleCollection.defaultGoal)
    }

    @Test
    func aRunningCollectionStops() async {
        let stopped = LockIsolated(false)

        let store = TestStore(
            initialState: MenubarFeature.State(sampleCollection: .collecting(count: 40, goal: 200))
        ) {
            MenubarFeature()
        } withDependencies: {
            $0.sampleClient.stopCollecting = { stopped.setValue(true) }
            $0.sampleClient.collection = { .idle(count: 40) }
        }

        await store.send(.toggleSampleCollection)
        await store.receive(\.sampleCollectionUpdated) {
            $0.sampleCollection = .idle(count: 40)
        }

        #expect(stopped.value)
    }

    @Test
    func aGoalAlreadyMetIsReported() async {
        let shown = LockIsolated<[String]>([])

        let store = TestStore(initialState: MenubarFeature.State()) {
            MenubarFeature()
        } withDependencies: {
            $0.sampleClient.collection = { .idle(count: 250) }
            $0.notificationClient.show = { _, title, _ in shown.withValue { $0.append(title) } }
        }

        await store.send(.toggleSampleCollection)
        await store.receive(\.sampleCollectionUpdated) {
            $0.sampleCollection = .idle(count: 250)
        }

        #expect(shown.value == ["Nothing to Collect"])
    }
}
