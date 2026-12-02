import Foundation
import os

private let logger = Logger(subsystem: "com.zeit", category: "ActivitySummarization")

/// A run of consecutive activities of the same type.
struct ActivityRun: Equatable, Sendable {
    let activity: Activity
    let startTime: Date
    let endTime: Date
    let durationMinutes: Int
    let reasonings: [String]
}

/// Container for the full condensed activity data.
struct CondensedActivitySummary: Equatable, Sendable {
    let runs: [ActivityRun]
    let percentageBreakdown: [ActivityStat]
    let totalActiveMinutes: Int
    let originalEntryCount: Int
    let condensedEntryCount: Int
}

/// Group consecutive entries of the same activity into runs.
///
/// Idle ticks observed no activity, so they take no part in a run. They do not
/// break one either: a run spans the idle ticks that fall inside it, and its
/// duration counts only the entries that were classified.
///
/// - Parameter entries: List of `ActivityEntry`, expected to be chronologically ordered.
/// - Returns: List of `ActivityRun`, one per consecutive sequence of same activity type.
func groupConsecutiveActivities(from entries: [ActivityEntry]) -> [ActivityRun] {
    var runs: [ActivityRun] = []
    var runActivity: Activity?
    var runEntries: [ActivityEntry] = []

    for entry in entries {
        guard let activity = entry.activity else { continue }

        if activity == runActivity {
            runEntries.append(entry)
            continue
        }

        if let runActivity {
            runs.append(createRun(activity: runActivity, entries: runEntries))
        }
        runActivity = activity
        runEntries = [entry]
    }

    if let runActivity {
        runs.append(createRun(activity: runActivity, entries: runEntries))
    }

    return runs
}

/// Build a complete condensed summary from raw activity entries.
///
/// Groups consecutive activities of the same type and computes percentage breakdown.
///
/// - Parameter entries: List of `ActivityEntry`.
/// - Returns: `CondensedActivitySummary` with grouped activities and percentages.
func buildCondensedSummary(
    from entries: [ActivityEntry],
    activityTypes: [ActivityType] = ActivityCatalog.starterSet
) -> CondensedActivitySummary {
    let classifiedCount = entries.compactMap(\.activity).count
    let runs = groupConsecutiveActivities(from: entries)
    logger.info("Grouped \(classifiedCount) activities into \(runs.count) runs")

    let percentageBreakdown = computeActivityBreakdown(
        from: entries, activityTypes: activityTypes
    )

    return CondensedActivitySummary(
        runs: runs,
        percentageBreakdown: percentageBreakdown,
        totalActiveMinutes: classifiedCount,
        originalEntryCount: classifiedCount,
        condensedEntryCount: runs.count
    )
}

// MARK: - Private

private let isoFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    return formatter
}()

/// Create an `ActivityRun` from a list of consecutive entries of the same type.
private func createRun(activity: Activity, entries: [ActivityEntry]) -> ActivityRun {
    let startTime = isoFormatter.date(from: entries[0].timestamp) ?? Date()
    let endTime = isoFormatter.date(from: entries[entries.count - 1].timestamp) ?? Date()
    let reasonings = entries.compactMap(\.reasoning)

    return ActivityRun(
        activity: activity,
        startTime: startTime,
        endTime: endTime,
        durationMinutes: entries.count,
        reasonings: reasonings
    )
}
