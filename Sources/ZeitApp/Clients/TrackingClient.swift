import Dependencies
import DependenciesMacros
import Foundation

// MARK: - Client Interface

@DependencyClient
struct TrackingClient: Sendable {
    /// Check if tracking is currently active (stop flag doesn't exist)
    var isTrackingActive: @Sendable () -> Bool = { false }

    /// Check if the current moment is inside the configured tracking schedule
    var isWithinSchedule: @Sendable () -> Bool = { false }

    /// Get a message describing the schedule status
    var getScheduleMessage: @Sendable () -> String = { "" }

    /// Start tracking (remove stop flag)
    var startTracking: @Sendable () async throws -> Void

    /// Stop tracking (create stop flag)
    var stopTracking: @Sendable () async throws -> Void

    /// Get the current tracking state
    var getTrackingState: @Sendable () -> TrackingState = { .pausedManual }

    /// The configured seconds between entries, which is what the age of the
    /// newest entry has to be read against.
    var cadenceSeconds: @Sendable () -> Int = {
        ZeitConfig.TrackingConfig.minimumIntervalSeconds
    }

    /// Emits whenever tracking is paused or resumed, whoever did it: this app,
    /// `zeit service stop` in a shell, a StreamDock key.
    ///
    /// Reading on a timer is soon enough for the schedule and the battery,
    /// which turn with the clock. A pause is something the user has just done
    /// somewhere else, and a menubar that goes on saying "Tracking active" for
    /// the rest of the minute reads as the pause having failed.
    var pauseChanges: @Sendable () -> AsyncStream<Void> = { .never }
}

// MARK: - Dependency Registration

extension DependencyValues {
    var trackingClient: TrackingClient {
        get { self[TrackingClient.self] }
        set { self[TrackingClient.self] = newValue }
    }
}

// MARK: - Live Implementation

extension TrackingClient: DependencyKey {
    static let liveValue: TrackingClient = {
        let helper = TrackingHelper()
        let stopFlag = StopFlagObserver(directory: ZeitConfig.dataDir) {
            !helper.isTrackingActive()
        }

        return TrackingClient(
            isTrackingActive: {
                helper.isTrackingActive()
            },
            isWithinSchedule: {
                helper.isWithinSchedule()
            },
            getScheduleMessage: {
                helper.getScheduleMessage()
            },
            startTracking: {
                try helper.startTracking()
            },
            stopTracking: {
                try helper.stopTracking()
            },
            getTrackingState: {
                helper.getTrackingState()
            },
            cadenceSeconds: {
                ZeitConfig.load().tracking.intervalSeconds
            },
            pauseChanges: {
                stopFlag.stream
            }
        )
    }()
}

// MARK: - Stop Flag Observer

/// Reports the stop flag being written or removed, whatever wrote or removed
/// it.
///
/// The directory is watched rather than the flag: the flag is not there while
/// tracking runs, and there is nothing to open a watch on then. Everything
/// else Zeit keeps in that directory — the database and the files SQLite
/// writes beside it — stirs the directory too, so an event is only a reason to
/// look, and what this reports is the pause itself turning over.
final class StopFlagObserver: @unchecked Sendable {
    let stream: AsyncStream<Void>

    private let source: DispatchSourceFileSystemObject?
    private var wasPaused: Bool

    init(directory: URL, isPaused: @escaping @Sendable () -> Bool) {
        var continuation: AsyncStream<Void>.Continuation?
        self.stream = AsyncStream { continuation = $0 }
        self.wasPaused = isPaused()

        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else {
            self.source = nil
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write],
            queue: .global(qos: .utility)
        )
        // Held before the handler is set, so that the handler has an observer
        // to belong to.
        self.source = source
        // The handler runs one at a time on that queue, which is what lets it
        // hold the last answer between events.
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let paused = isPaused()
            guard paused != self.wasPaused else { return }
            self.wasPaused = paused
            continuation?.yield()
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    deinit {
        source?.cancel()
    }
}

// MARK: - Helper

private struct TrackingHelper: Sendable {
    private static var stopFlagPath: URL {
        ZeitConfig.dataDir.appendingPathComponent(".zeit_stop")
    }

    func isTrackingActive() -> Bool {
        !FileManager.default.fileExists(atPath: Self.stopFlagPath.path)
    }

    func isWithinSchedule() -> Bool {
        loadSchedule().contains(Date())
    }

    func getScheduleMessage() -> String {
        loadSchedule().statusMessage(at: Date())
    }

    func startTracking() throws {
        let path = Self.stopFlagPath
        if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
    }

    func stopTracking() throws {
        let path = Self.stopFlagPath
        FileManager.default.createFile(atPath: path.path, contents: nil)
    }

    /// The gate the tracker itself runs, minus the cadence.
    ///
    /// The menubar used to re-derive this from the schedule and the stop flag,
    /// which left out the battery and reported an afternoon of held ticks as
    /// "Tracking active".
    func getTrackingState() -> TrackingState {
        let config = ZeitConfig.load()
        let now = Date()

        let decision = TrackingTick.decideWithoutCadence(
            now: now,
            schedule: config.schedule,
            tracking: config.tracking,
            isTrackingActive: isTrackingActive(),
            isOnBattery: PowerSource.isOnBattery()
        )

        return .from(decision) { config.schedule.statusMessage(at: now) }
    }

    // MARK: - Config Loading

    private func loadSchedule() -> ZeitConfig.ScheduleConfig {
        ZeitConfig.load().schedule
    }
}
