import SwiftUI
import Testing

@testable import ZeitApp

/// The sections the details panel renders, derived from the group enum.
@Suite
struct ActivityStatSectionTests {
    private func stat(
        _ id: String, _ group: ActivityGroup?, percentage: Double = 10
    ) -> ActivityStat {
        ActivityStat(
            activity: Activity(rawValue: id),
            count: Int(percentage),
            percentage: percentage,
            group: group
        )
    }

    @Test
    func sections_followTheOrderOfTheGroupEnumWithUnclassifiedLast() {
        let stats = [
            stat("retired_type", nil),
            stat("social_media", .personal),
            stat("project_coding", .personalProjects),
            stat("work_coding", .work),
        ]

        let sections = groupSections(in: stats)

        #expect(sections.map(\.group) == ActivityGroup.allCases + [nil])
        #expect(sections.map(\.title) == ["Work", "Personal Projects", "Personal", "Unclassified"])
    }

    @Test
    func sections_dropEveryGroupWithoutStats() {
        let sections = groupSections(in: [stat("work_coding", .work)])

        #expect(sections.map(\.group) == [.work])
        #expect(sections.map(\.stats) == [[stat("work_coding", .work)]])
    }

    /// An id missing from the type table gets its own section, never folded into
    /// a group it was not labelled with.
    @Test
    func sections_showUnclassifiedOnlyWhenAnIDIsMissing() {
        let classified = [stat("work_coding", .work), stat("social_media", .personal)]
        #expect(!groupSections(in: classified).contains { $0.group == nil })

        let withOrphan = classified + [stat("retired_type", nil)]
        let unclassified = groupSections(in: withOrphan).first { $0.group == nil }
        #expect(unclassified?.stats.map(\.id) == ["retired_type"])
        #expect(unclassified?.title == "Unclassified")
    }

    /// Idle is not a group, and in particular is not Unclassified. It cannot
    /// reach a section at all now that it is not an activity, so the check runs
    /// from the entries a day holds rather than from hand-built stats.
    @Test
    func sections_leaveIdleOut() {
        let entries = [
            ActivityEntry(timestamp: "2026-01-01T10:00:00Z", activity: .workCoding),
            ActivityEntry(timestamp: "2026-01-01T10:01:00Z", observation: .idle(seconds: 600)),
        ]

        let sections = groupSections(
            in: computeActivityBreakdown(
                from: entries,
                activityTypes: [
                    ActivityType(
                        id: "work_coding", name: "Work Coding",
                        description: "d", group: .work
                    )
                ]
            )
        )

        #expect(sections.map(\.group) == [.work])
        #expect(sections.flatMap(\.stats).map(\.activity) == [.workCoding])
    }

    @Test
    func sectionIDs_areStableAndDistinct() {
        let ids = (ActivityGroup.allCases.map { Optional($0) } + [nil]).map {
            ActivityStatSection(group: $0, stats: []).id
        }

        #expect(Set(ids).count == ids.count)
        #expect(ids.last == "unclassified")
    }
}

/// Each group is drawn in its own colour, with grey for Unclassified.
@Suite
struct ActivityGroupStyleTests {
    @Test
    func everyGroupHasItsOwnColourAndIcon() {
        let colors = ActivityGroup.allCases.map(\.color)
        let icons = ActivityGroup.allCases.map(\.iconName)

        #expect(Set(colors).count == ActivityGroup.allCases.count)
        #expect(Set(icons).count == ActivityGroup.allCases.count)
    }

    @Test
    func unclassifiedIsGreyAndUnlikeEveryGroup() {
        let absent: ActivityGroup? = nil

        #expect(absent.sectionColor == Color.gray)
        #expect(absent.sectionTitle == ActivityGroup.unclassifiedLabel)
        #expect(!ActivityGroup.allCases.map(\.color).contains(absent.sectionColor))
    }

    @Test(arguments: ActivityGroup.allCases)
    func aPresentGroupStylesAsItself(group: ActivityGroup) {
        let optional: ActivityGroup? = group

        #expect(optional.sectionColor == group.color)
        #expect(optional.sectionIconName == group.iconName)
        #expect(optional.sectionTitle == group.displayName)
    }
}

/// The order groups are listed in, wherever a view lists them.
@Suite
struct ActivityGroupOrderTests {
    @Test
    func primaryLeadsAndTheRestKeepDeclarationOrder() {
        #expect(
            ActivityGroup.allCases(primaryFirst: .personalProjects)
                == [.personalProjects, .work, .personal]
        )
        #expect(
            ActivityGroup.allCases(primaryFirst: .personal)
                == [.personal, .work, .personalProjects]
        )
    }

    @Test
    func aPrimaryThatAlreadyLeadsChangesNothing() {
        #expect(ActivityGroup.allCases(primaryFirst: .work) == ActivityGroup.allCases)
    }

    @Test
    func everyGroupIsListedExactlyOnce() {
        for primary in ActivityGroup.allCases {
            let ordered = ActivityGroup.allCases(primaryFirst: primary)
            #expect(ordered.count == ActivityGroup.allCases.count)
            #expect(Set(ordered) == Set(ActivityGroup.allCases))
        }
    }
}
