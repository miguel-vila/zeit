import ComposableArchitecture
import Foundation

struct ForceTrackInfo: Equatable {
    let activityName: String
    let description: String
}

#if DEBUG
struct SampleInfo: Equatable {
    let activityName: String
    let samplePath: String
}
#endif

@Reducer
struct MenubarFeature {
    @ObservableState
    struct State: Equatable {
        var trackingState: TrackingState = .pausedManual
        var todayStats: [ActivityStat] = []
        var totalActivities: Int = 0
        /// The group this machine is judged by, read from the config on refresh.
        var primaryGroup: ActivityGroup = ZeitConfig.defaultClassification.primaryGroup
        var todayDate: String = ""
        var dayObjectives: DayObjectives?

        /// Whether the user's stop flag is set: what the pause button acts on.
        ///
        /// Kept apart from `trackingState`, which says whether a tick records
        /// now. A battery hold stops the ticks without touching the flag, so a
        /// button driven by the state alone would offer "Resume Tracking" and
        /// then remove a flag that was never there.
        var isPausedByUser: Bool = false

        /// How old the newest stored entry is, for any reason at all.
        var entryAge: EntryAge?

        /// Share of today's non-idle tracked entries that fall in `group`.
        func percentage(of group: ActivityGroup) -> Double {
            share(of: group, in: todayStats)
        }

        /// The number the menubar icon shows.
        var primaryGroupPercentage: Double { percentage(of: primaryGroup) }

        /// Share of today's entries whose type is no longer configured.
        var unclassifiedPercentage: Double { unclassifiedShare(in: todayStats) }

        // Child feature states
        @Presents var details: DetailsFeature.State?
        @Presents var objectives: ObjectivesFeature.State?
        @Presents var onboarding: OnboardingFeature.State?
        @Presents var settings: SettingsFeature.State?

        // Settings
        var launchAtLogin: Bool = false

        // Force track
        var isForceTracking: Bool = false

        // Clear today's data
        var isClearingTodayData: Bool = false

        #if DEBUG
        // Sampling
        var isSampling: Bool = false
        var showDelayInput: Bool = false
        var sampleCollection: SampleCollection = .idle(count: 0)
        #endif

        // Loading state
        var isLoading: Bool = false
    }

    enum Action {
        // Lifecycle
        case task
        case refreshTick
        case refreshData
        case modelsCheckCompleted(allDownloaded: Bool)

        // Data responses
        case dataLoaded(
            DayRecord?,
            DayObjectives?,
            [ActivityType],
            primaryGroup: ActivityGroup,
            newestEntry: Date?
        )
        case trackingStateUpdated(TrackingState)

        // User actions
        case toggleTracking
        case trackingToggled(Result<Void, Error>)
        case showDetails
        case showObjectives
        case toggleLaunchAtLogin
        case launchAtLoginToggled(Bool)
        case showSettings(SettingsFeature.State.Tab)
        case forceTrack
        case forceTrackCompleted(Result<ForceTrackInfo, Error>)
        case clearTodayData
        case clearTodayDataCompleted(Result<Void, Error>)
        #if DEBUG
        case forceTrackAndSample
        case forceTrackAndSampleWithDelay
        case sampleWithDelayConfirmed(seconds: Int)
        case sampleCompleted(Result<SampleInfo, Error>)
        case toggleSampleCollection
        case sampleCollectionUpdated(SampleCollection)
        case reviewSamples
        #endif
        case quitApp

        // Child feature actions
        case details(PresentationAction<DetailsFeature.Action>)
        case objectives(PresentationAction<ObjectivesFeature.Action>)
        case onboarding(PresentationAction<OnboardingFeature.Action>)
        case settings(PresentationAction<SettingsFeature.Action>)
    }

    @Dependency(\.databaseClient) var database
    @Dependency(\.classificationClient) var classification
    @Dependency(\.trackingClient) var tracking
    @Dependency(\.launchAgentClient) var launchAgent
    @Dependency(\.notificationClient) var notification
    @Dependency(\.permissionsClient) var permissions
    @Dependency(\.modelClient) var modelClient
    @Dependency(\.continuousClock) var clock
    #if DEBUG
    @Dependency(\.sampleClient) var samples
    #endif
    @Dependency(\.date) var date

    private enum CancelID { case timer, pauseObserver }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                // Initial setup
                state.todayDate = todayString()
                state.launchAtLogin = launchAgent.isLaunchAtLoginEnabled()

                // Show onboarding if permissions aren't granted
                if !permissions.allPermissionsGranted() {
                    state.onboarding = OnboardingFeature.State()
                }

                return .merge(
                    .send(.refreshData),
                    startRefreshTimer(),
                    startPauseObserver(),
                    .run { send in
                        let allDownloaded = await modelClient.allModelsDownloaded()
                        await send(.modelsCheckCompleted(allDownloaded: allDownloaded))
                    },
                    // Reload tracker service to reset any launchd throttle from prior failures
                    .run { _ in
                        try? await launchAgent.reloadTrackerService()
                    }
                )

            case .modelsCheckCompleted(let allDownloaded):
                // If models aren't downloaded and onboarding isn't already showing,
                // show onboarding starting at the model download step
                if !allDownloaded && state.onboarding == nil {
                    var onboardingState = OnboardingFeature.State()
                    onboardingState.step = .modelDownload
                    state.onboarding = onboardingState
                }
                return .none

            case .refreshTick:
                // Update tracking state and refresh data periodically
                state.trackingState = tracking.getTrackingState()
                state.isPausedByUser = !tracking.isTrackingActive()
                return .send(.refreshData)

            case .refreshData:
                let today = todayString()
                state.todayDate = today
                state.isLoading = true

                return .run { send in
                    let record = try? await database.getDayRecord(today)
                    let objectives = try? await database.getDayObjectives(today)
                    let activityTypes = (try? await database.getActivityTypes()) ?? []
                    // The database's newest entry, not today's: early on a
                    // fresh day the gap that matters runs back into yesterday.
                    let newestEntry = try? await database.newestEntryTimestamp()
                    await send(
                        .dataLoaded(
                            record, objectives, activityTypes,
                            primaryGroup: classification.primaryGroup(),
                            newestEntry: newestEntry
                        )
                    )
                }

            case .dataLoaded(
                let record, let objectives, let activityTypes, let primaryGroup, let newestEntry
            ):
                state.isLoading = false
                state.trackingState = tracking.getTrackingState()
                state.isPausedByUser = !tracking.isTrackingActive()
                state.dayObjectives = objectives
                state.primaryGroup = primaryGroup
                #if DEBUG
                state.sampleCollection = samples.collection()
                #endif
                state.entryAge = newestEntry.map { newest in
                    EntryAge(
                        seconds: date.now.timeIntervalSince(newest),
                        intervalSeconds: tracking.cadenceSeconds()
                    )
                }

                if let record {
                    // The classified count, not every entry: it is shown beside
                    // the breakdown, which is a share of the same entries.
                    state.totalActivities = record.classified.count
                    state.todayStats = computeActivityBreakdown(
                        from: record.activities, activityTypes: activityTypes
                    )
                } else {
                    state.totalActivities = 0
                    state.todayStats = []
                }
                return .none

            case .trackingStateUpdated(let newState):
                state.trackingState = newState
                return .none

            case .toggleTracking:
                guard state.trackingState.canToggle else {
                    // Can't toggle outside the tracking schedule
                    return .run { _ in
                        await notification.show(
                            "Zeit",
                            "Cannot Toggle",
                            "Tracking cannot be toggled outside the tracking schedule"
                        )
                    }
                }

                // The flag, not the state: a tick held off on battery leaves
                // the flag alone, and this button is the flag's only control.
                let isPausedByUser = state.isPausedByUser

                return .run { send in
                    do {
                        if isPausedByUser {
                            try await tracking.startTracking()
                            await notification.show("Zeit", "Resumed", "Tracking has been resumed")
                        } else {
                            try await tracking.stopTracking()
                            await notification.show("Zeit", "Stopped", "Tracking has been paused")
                        }
                        await send(.trackingToggled(.success(())))
                    } catch {
                        await send(.trackingToggled(.failure(error)))
                    }
                }

            case .trackingToggled(.success):
                state.trackingState = tracking.getTrackingState()
                state.isPausedByUser = !tracking.isTrackingActive()
                return .none

            case .trackingToggled(.failure(let error)):
                return .run { _ in
                    await notification.show(
                        "Zeit Error",
                        "Toggle Failed",
                        error.localizedDescription
                    )
                }

            case .showDetails:
                guard state.totalActivities > 0 else {
                    return .run { [date = state.todayDate] _ in
                        await notification.show(
                            "Zeit",
                            "No Data",
                            "No activities tracked for \(date)"
                        )
                    }
                }
                state.details = DetailsFeature.State(
                    date: state.todayDate,
                    stats: state.todayStats,
                    totalActivities: state.totalActivities
                )
                return .none

            case .showObjectives:
                state.objectives = ObjectivesFeature.State(date: state.todayDate)
                return .none

            case .showSettings(let tab):
                state.settings = SettingsFeature.State(selectedTab: tab)
                return .none

            case .forceTrack:
                guard !state.isForceTracking else { return .none }
                state.isForceTracking = true

                return .run { send in
                    do {
                        let config = ZeitConfig.load()
                        let identifier = ActivityIdentifier(
                            visionModel: config.models.vision,
                            textModel: config.models.text.model,
                            textProvider: config.models.text.provider
                        )
                        let result = try await identifier.identifyCurrentActivity()
                        let entry = result.toActivityEntry(device: config.device.name)
                        let db = try DatabaseHelper()
                        try await db.insertActivity(entry)
                        await send(.forceTrackCompleted(.success(
                            ForceTrackInfo(
                                activityName: result.activity.displayName,
                                description: result.description
                            )
                        )))
                    } catch {
                        await send(.forceTrackCompleted(.failure(error)))
                    }
                }

            case .forceTrackCompleted(.success(let info)):
                state.isForceTracking = false
                return .merge(
                    .send(.refreshData),
                    .run { _ in
                        await notification.show(
                            "Zeit",
                            info.activityName,
                            info.description
                        )
                    }
                )

            case .forceTrackCompleted(.failure(let error)):
                state.isForceTracking = false
                return .run { _ in
                    await notification.show(
                        "Zeit Error",
                        "Force Track Failed",
                        error.localizedDescription
                    )
                }

            case .clearTodayData:
                guard !state.isClearingTodayData else { return .none }
                state.isClearingTodayData = true
                let today = todayString()

                return .run { send in
                    do {
                        _ = try await database.deleteDayActivities(today)
                        await send(.clearTodayDataCompleted(.success(())))
                    } catch {
                        await send(.clearTodayDataCompleted(.failure(error)))
                    }
                }

            case .clearTodayDataCompleted(.success):
                state.isClearingTodayData = false
                return .merge(
                    .send(.refreshData),
                    .run { _ in
                        await notification.show(
                            "Zeit",
                            "Data Cleared",
                            "Today's activity data has been cleared"
                        )
                    }
                )

            case .clearTodayDataCompleted(.failure(let error)):
                state.isClearingTodayData = false
                return .run { _ in
                    await notification.show(
                        "Zeit Error",
                        "Clear Failed",
                        error.localizedDescription
                    )
                }

            #if DEBUG
            case .forceTrackAndSample:
                guard !state.isSampling else { return .none }
                state.isSampling = true

                return .run { send in
                    do {
                        let config = ZeitConfig.load()
                        let identifier = ActivityIdentifier(
                            visionModel: config.models.vision,
                            textModel: config.models.text.model,
                            textProvider: config.models.text.provider
                        )
                        let result = try await identifier.identifyCurrentActivity(sample: true)
                        let entry = result.toActivityEntry(device: config.device.name)
                        let db = try DatabaseHelper()
                        try await db.insertActivity(entry)
                        await send(.sampleCompleted(.success(
                            SampleInfo(
                                activityName: result.activity.displayName,
                                samplePath: result.samplePath?.path ?? ""
                            )
                        )))
                    } catch {
                        await send(.sampleCompleted(.failure(error)))
                    }
                }

            case .forceTrackAndSampleWithDelay:
                state.showDelayInput = true
                return .none

            case .sampleWithDelayConfirmed(let seconds):
                state.showDelayInput = false
                guard !state.isSampling else { return .none }
                state.isSampling = true

                // Save delay for next time
                UserDefaults.standard.set(seconds, forKey: "lastSampleDelay")

                return .run { send in
                    do {
                        if seconds > 0 {
                            try await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                        }
                        let config = ZeitConfig.load()
                        let identifier = ActivityIdentifier(
                            visionModel: config.models.vision,
                            textModel: config.models.text.model,
                            textProvider: config.models.text.provider
                        )
                        let result = try await identifier.identifyCurrentActivity(sample: true)
                        let entry = result.toActivityEntry(device: config.device.name)
                        let db = try DatabaseHelper()
                        try await db.insertActivity(entry)
                        await send(.sampleCompleted(.success(
                            SampleInfo(
                                activityName: result.activity.displayName,
                                samplePath: result.samplePath?.path ?? ""
                            )
                        )))
                    } catch {
                        await send(.sampleCompleted(.failure(error)))
                    }
                }

            case .sampleCompleted(.success(let info)):
                state.isSampling = false
                let sampleURL = info.samplePath.isEmpty
                    ? nil
                    : URL(fileURLWithPath: info.samplePath)
                return .merge(
                    .send(.refreshData),
                    .run { _ in
                        if let sampleURL {
                            await notification.showWithAction(
                                "Zeit",
                                "Sample: \(info.activityName)",
                                "Click to open sample folder",
                                sampleURL
                            )
                        } else {
                            await notification.show(
                                "Zeit",
                                "Sample: \(info.activityName)",
                                "Sample saved"
                            )
                        }
                    }
                )

            case .sampleCompleted(.failure(let error)):
                state.isSampling = false
                return .run { _ in
                    await notification.show(
                        "Zeit Error",
                        "Sample Failed",
                        error.localizedDescription
                    )
                }

            case .toggleSampleCollection:
                let wasCollecting = state.sampleCollection.isCollecting
                return .run { send in
                    do {
                        if wasCollecting {
                            try samples.stopCollecting()
                        } else {
                            try samples.startCollecting(SampleCollection.defaultGoal)
                        }
                    } catch {
                        await notification.show("Zeit Error", "Sampling Failed", error.localizedDescription)
                    }
                    let collection = samples.collection()
                    await send(.sampleCollectionUpdated(collection))
                    // A goal already met ends the collection as it starts.
                    if !wasCollecting, case .idle(let count) = collection {
                        await notification.show(
                            "Zeit",
                            "Nothing to Collect",
                            "There are already \(count) samples, which meets the goal of \(SampleCollection.defaultGoal)"
                        )
                    }
                }

            case .sampleCollectionUpdated(let collection):
                state.sampleCollection = collection
                return .none

            case .reviewSamples:
                return .run { _ in
                    do {
                        try await samples.openReview()
                    } catch {
                        await notification.show("Zeit Error", "Review Failed", error.localizedDescription)
                    }
                }
            #endif

            case .toggleLaunchAtLogin:
                let currentlyEnabled = state.launchAtLogin

                return .run { send in
                    do {
                        if currentlyEnabled {
                            try await launchAgent.disableLaunchAtLogin()
                            await notification.show(
                                "Zeit",
                                "Launch at Login",
                                "Disabled - Zeit won't start automatically"
                            )
                        } else {
                            try await launchAgent.enableLaunchAtLogin()
                            await notification.show(
                                "Zeit",
                                "Launch at Login",
                                "Enabled - Zeit will start automatically"
                            )
                        }
                        await send(.launchAtLoginToggled(!currentlyEnabled))
                    } catch {
                        await notification.show(
                            "Zeit Error",
                            "Toggle Failed",
                            error.localizedDescription
                        )
                    }
                }

            case .launchAtLoginToggled(let enabled):
                state.launchAtLogin = enabled
                return .none

            case .quitApp:
                return .run { _ in
                    await launchAgent.quitApp()
                }

            case .details:
                return .none

            case .objectives(.presented(.saved)):
                // Refresh data after objectives are saved
                return .send(.refreshData)

            case .objectives:
                return .none

            case .onboarding(.presented(.completed)):
                state.onboarding = nil
                return .run { _ in
                    do {
                        try await launchAgent.installServices()
                        try await launchAgent.loadTrackerService()
                    } catch {
                        await notification.show(
                            "Zeit",
                            "Service Setup",
                            "Could not start tracker service: \(error.localizedDescription)"
                        )
                    }
                }

            case .onboarding(.dismiss):
                return .none

            case .onboarding:
                return .none

            case .settings(.presented(.closeSettings)):
                state.settings = nil
                return .none

            case .settings(.dismiss):
                return .none

            case .settings:
                return .none
            }
        }
        .ifLet(\.$details, action: \.details) {
            DetailsFeature()
        }
        .ifLet(\.$objectives, action: \.objectives) {
            ObjectivesFeature()
        }
        .ifLet(\.$onboarding, action: \.onboarding) {
            OnboardingFeature()
        }
        .ifLet(\.$settings, action: \.settings) {
            SettingsFeature()
        }
    }

    // MARK: - Helpers

    /// Reads the state the moment tracking is paused or resumed somewhere
    /// else, rather than at the next tick of the timer below.
    private func startPauseObserver() -> Effect<Action> {
        .run { send in
            for await _ in tracking.pauseChanges() {
                await send(.refreshTick)
            }
        }
        .cancellable(id: CancelID.pauseObserver)
    }

    private func startRefreshTimer() -> Effect<Action> {
        .run { send in
            for await _ in clock.timer(interval: .seconds(60)) {
                await send(.refreshTick)
            }
        }
        .cancellable(id: CancelID.timer)
    }

    /// The day the menubar shows, attributed per `tracking.day_start_hour` so
    /// that at 01:00 it shows the day the tracker is still writing to.
    private func todayString() -> String {
        DayAttribution.current.today()
    }
}

// MARK: - NSApplication import for quit

import AppKit
