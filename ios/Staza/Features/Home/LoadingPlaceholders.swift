import Foundation

// Sample content Home and Progress render, redacted, while their first load runs. Shaped like a
// typical loaded state (same sections, similar line counts) so nothing jumps when data arrives.
// Never shown as real data: the views redact it, disable it and hide it from VoiceOver.

extension PlayerProgress {
    static let placeholder = PlayerProgress(
        totalXp: 1075, level: 5, currentLevelXp: 75, nextLevelXp: 500,
        progressToNextLevel: 0.15, remainingXp: 425, progressPercent: 15
    )
}

extension ActivityHistoryItem {
    static let placeholder = ActivityHistoryItem(
        id: "placeholder", type: "cycling", title: "Morning ride over the mountain pass",
        startedAt: "2026-11-08T10:00:00.000Z", distanceMeters: 64_300, durationSeconds: 9_720,
        xpEarned: 640, collectedCount: 3, flowlineCount: 4, revisitCount: 1, hasVideo: false
    )
}

extension AuthoredQuest {
    /// One active, one locked and one finished quest.
    static let placeholders: [AuthoredQuest] = [
        quest("placeholder:1", title: "Climb the first pass of the chain", state: .active),
        quest("placeholder:2", title: "Reach the summit before noon", state: .locked),
        quest("placeholder:3", title: "Visit the old town square", state: .completed)
    ]

    private static func quest(_ id: String, title: String, state: State) -> AuthoredQuest {
        AuthoredQuest(
            id: id, chainTitle: "Mountain passes", step: 1, totalSteps: 3, title: title,
            description: "Ride over the pass from the south side.", difficulty: "easy", xp: 200,
            state: state, lastFailure: nil, requiredNode: nil, requiredQuestTitle: nil
        )
    }
}

extension PlayerCapabilities {
    static let placeholder = PlayerCapabilities(
        titles: [Entry(id: "placeholder-title", label: "Pathfinder")],
        badges: [Entry(id: "placeholder-badge", label: "Summit")]
    )
}

extension HomeContent {
    static let placeholder: HomeContent = {
        let activity = ActivityHistoryItem.placeholder
        let events = ["Col du Pass", "Old Bridge", "Lookout"].enumerated().map { index, name in
            ActivityDetailEvent(
                id: "placeholder-\(index)", collectible: .init(name: name, type: "place"), value: 50,
                latitude: nil, longitude: nil, activityTimestamp: nil, repeatClaim: nil
            )
        }
        let detail = ActivityDetail(
            id: activity.id, type: activity.type, title: activity.title, startedAt: activity.startedAt,
            distanceMeters: activity.distanceMeters, durationSeconds: activity.durationSeconds,
            xpEarned: activity.xpEarned, collectedCount: activity.collectedCount,
            revisitCount: activity.revisitCount, flowlineCount: activity.flowlineCount,
            events: events, replay: nil
        )
        func node(_ id: String, _ name: String, state: SkillAtlasView_.Node.State) -> SkillAtlasView_.Node {
            SkillAtlasView_.Node(
                id: id, name: name, description: "", sport: "cycling", branch: "root", tier: .level(1),
                cost: 1, premium: false, grant: .init(type: nil, label: "Climber badge"), prerequisites: [],
                layout: .init(col: 0, row: 0), state: state, requirements: []
            )
        }
        return HomeContent(
            progress: .placeholder,
            lifetime: .init(distanceMeters: 137_300, totalCollectibles: 12, totalFlowlines: 11),
            latest: activity,
            latestDetail: detail,
            // No replay or basemap: the card shows a neutral surface in the map's place instead.
            replay: nil,
            basemap: nil,
            instances: [],
            achievements: HomeAchievements(
                skillPoints: 2,
                unlockedSkills: 1,
                totalSkills: 12,
                earned: PlayerCapabilities.placeholder.titles + PlayerCapabilities.placeholder.badges,
                authoredQuests: AuthoredQuest.placeholders,
                nodes: [node("placeholder-1", "First climb", state: .unlocked), node("placeholder-2", "Pass hunter", state: .unlockable)]
            )
        )
    }()
}

extension ProgressDashboard {
    static let placeholder = ProgressDashboard(
        progress: .placeholder,
        lifetime: .init(distanceMeters: 137_300, totalCollectibles: 12, totalFlowlines: 11),
        sportRecords: [
            .init(type: "cycling", activityCount: 2, distanceMeters: 137_300, longestDistanceMeters: 98_000, highestElevationGainM: nil),
            .init(type: "running", activityCount: 4, distanceMeters: 32_000, longestDistanceMeters: 12_000, highestElevationGainM: nil)
        ],
        milestones: .init(places: 3, peaks: 2, mountainPasses: 1, flowlines: 11),
        recentActivities: [.init(activity: .placeholder, xpPercentOfBest: 100)]
    )
}
