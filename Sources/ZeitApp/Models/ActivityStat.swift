import Foundation

/// Statistics for a single activity type
struct ActivityStat: Equatable, Identifiable, Sendable {
    let activity: Activity
    let count: Int
    let percentage: Double
    /// The group of the activity type behind this stat, or `nil` when the type is
    /// no longer configured.
    let group: ActivityGroup?

    var id: String { activity.rawValue }

    /// Label used wherever this stat is shown outside of a group section.
    var groupLabel: String {
        group?.displayName ?? ActivityGroup.unclassifiedLabel
    }
}

/// Compute activity breakdown from a list of entries.
///
/// Percentages are shares of the classified entries: an idle tick observed no
/// activity, so it is not part of any denominator here. How much of a day went
/// idle is a separate question, which `idleShare(in:)` answers from the entries
/// themselves.
///
/// The group of each stat comes from the matching entry in `activityTypes`. An id
/// that is not in the type table has no group and reports as Unclassified — it is
/// never folded into a group it was not labelled with.
func computeActivityBreakdown(
    from activities: [ActivityEntry],
    activityTypes: [ActivityType] = ActivityCatalog.starterSet
) -> [ActivityStat] {
    let classified = activities.compactMap(\.activity)

    guard !classified.isEmpty else { return [] }

    let groupsByID = Dictionary(
        activityTypes.map { ($0.id, $0.group) },
        uniquingKeysWith: { first, _ in first }
    )

    var counts: [Activity: Int] = [:]
    for activity in classified {
        counts[activity, default: 0] += 1
    }

    let total = Double(classified.count)

    // Convert to stats and sort by percentage descending
    return counts
        .map { activity, count in
            ActivityStat(
                activity: activity,
                count: count,
                percentage: (Double(count) / total) * 100.0,
                group: groupsByID[activity.rawValue]
            )
        }
        .sorted { $0.percentage > $1.percentage }
}

/// Sum the percentages of the stats belonging to `group`.
func share(of group: ActivityGroup, in stats: [ActivityStat]) -> Double {
    stats
        .filter { $0.group == group }
        .reduce(0.0) { $0 + $1.percentage }
}

/// Sum the percentages of the stats whose type is no longer configured.
func unclassifiedShare(in stats: [ActivityStat]) -> Double {
    stats
        .filter { $0.group == nil }
        .reduce(0.0) { $0 + $1.percentage }
}

/// Share of `entries` that found the machine idle.
///
/// Measured over every entry, not over the classified ones, because the
/// question it answers is how much of the tracked time nobody was at the
/// machine. It is therefore not comparable with the group shares, which are
/// shares of the time that was classified.
func idleShare(in entries: [ActivityEntry]) -> Double {
    guard !entries.isEmpty else { return 0 }
    return (Double(entries.filter(\.isIdle).count) / Double(entries.count)) * 100.0
}

// MARK: - Sections

/// One section of a breakdown: the stats of a single group, or the Unclassified
/// stats when `group` is nil.
struct ActivityStatSection: Equatable, Identifiable, Sendable {
    let group: ActivityGroup?
    let stats: [ActivityStat]

    var id: String { group?.rawValue ?? "unclassified" }

    /// Section heading.
    var title: String { group.sectionTitle }
}

/// Split a breakdown into the sections a view renders: one per group, in the
/// order the group enum declares, followed by Unclassified.
///
/// Empty sections are dropped, so a machine with no personal project time shows
/// no such heading and Unclassified appears only once an entry's type id has gone
/// missing.
func groupSections(in stats: [ActivityStat]) -> [ActivityStatSection] {
    let groups: [ActivityGroup?] = ActivityGroup.allCases + [nil]

    return groups.compactMap { group in
        let sectionStats = stats.filter { $0.group == group }
        guard !sectionStats.isEmpty else { return nil }
        return ActivityStatSection(group: group, stats: sectionStats)
    }
}
