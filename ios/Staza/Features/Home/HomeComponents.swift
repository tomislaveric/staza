import SwiftUI

/// Game-style level hero shared by Home and Progress. It sits directly on the canvas, without a
/// card, so it reads as the top of the screen: level number, XP and the trail to the next level.
struct LevelHeroCard: View {
    let progress: PlayerProgress
    var showsTotalXp = false
    @Environment(\.locale) private var locale

    private var fraction: Double { min(max(progress.progressPercent, 0), 100) / 100 }

    var body: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.md) {
            // Number and XP side by side; at large text sizes, where they no longer fit in one
            // row, the XP column drops below the number and may wrap.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: StazaSpacing.md) {
                    levelColumn
                    Spacer(minLength: StazaSpacing.sm)
                    xpColumn(alignment: .trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.bottom, StazaSpacing.sm)
                }
                VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                    levelColumn
                    xpColumn(alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            TrailProgress(value: fraction)
                .accessibilityLabel(Text("home.progress.accessibility"))
            if showsTotalXp {
                Text("progress.totalXp \(StazaFormat.number(progress.totalXp, locale: locale))")
                    .font(StazaFont.caption)
                    .foregroundStyle(StazaColor.textMuted)
            }
        }
        .padding(.vertical, StazaSpacing.sm)
        .accessibilityElement(children: .combine)
    }

    private var levelColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            OverlineText("home.levelLabel")
                .accessibilityLabel(Text("home.level \(StazaFormat.number(Double(progress.level), locale: locale))"))
            HeroNumber(text: StazaFormat.number(Double(progress.level), locale: locale))
                .fixedSize()
                .accessibilityHidden(true)
        }
    }

    private func xpColumn(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: StazaSpacing.xxs) {
            Text("home.xp \(StazaFormat.number(progress.currentLevelXp, locale: locale)) \(StazaFormat.number(progress.nextLevelXp, locale: locale))")
                .font(StazaFont.metricMedium)
                .foregroundStyle(StazaColor.textPrimary)
            Text("home.remaining \(StazaFormat.number(progress.remainingXp, locale: locale)) \(StazaFormat.number(Double(progress.level + 1), locale: locale))")
                .font(StazaFont.caption)
                .foregroundStyle(StazaColor.textMuted)
        }
        .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
    }
}

/// Slim level row for Home: "Level 6" and the XP on one line, the trail below. Progress keeps
/// the big `LevelHeroCard`.
struct LevelStrip: View {
    let progress: PlayerProgress
    @Environment(\.locale) private var locale

    private var fraction: Double { min(max(progress.progressPercent, 0), 100) / 100 }

    var body: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            // Level and XP share a row; at large text sizes the XP drops below the level.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
                    level
                    Spacer(minLength: StazaSpacing.sm)
                    xp
                }
                VStack(alignment: .leading, spacing: StazaSpacing.xxs) {
                    level
                    xp
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            TrailProgress(value: fraction)
                .accessibilityLabel(Text("home.progress.accessibility"))
        }
        .padding(.vertical, StazaSpacing.xs)
        .accessibilityElement(children: .combine)
    }

    private var level: some View {
        Text("home.level \(StazaFormat.number(Double(progress.level), locale: locale))")
            .font(StazaFont.title)
            .foregroundStyle(StazaColor.textPrimary)
            .fixedSize()
    }

    private var xp: some View {
        Text("home.xp \(StazaFormat.number(progress.currentLevelXp, locale: locale)) \(StazaFormat.number(progress.nextLevelXp, locale: locale))")
            .font(StazaFont.metric)
            .foregroundStyle(StazaColor.textMuted)
            .fixedSize()
    }
}

/// One featured next step (web `HomeUpNext`): the easiest active quest, else an active
/// exploration, else planning one.
struct UpNextSection: View {
    enum Target: Equatable, Sendable { case quests, world }

    let highlights: HomeHighlights
    let perform: (Target) -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        SectionHeader("home.upNext.header")
        if let quest = highlights.quest {
            Button { perform(.quests) } label: { questCard(quest) }
                .buttonStyle(.stazaCardPress)
                .accessibilityIdentifier("homeUpNext.quest.\(quest.id)")
            if highlights.activeQuestCount > 1 {
                Button { perform(.quests) } label: {
                    Label { Text("home.upNext.moreQuests \(highlights.activeQuestCount - 1)") } icon: { Image(systemName: "chevron.right") }
                        .labelStyle(TrailingIconLabelStyle())
                        .font(StazaFont.footnote.weight(.medium))
                        .foregroundStyle(StazaColor.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("homeUpNext.moreQuests")
            }
            if let exploration = highlights.exploration {
                Button { perform(.world) } label: { explorationRow(exploration) }
                    .buttonStyle(.stazaCardPress)
                    .accessibilityIdentifier("homeUpNext.exploration.\(exploration.id)")
            }
        } else if let exploration = highlights.exploration {
            Button { perform(.world) } label: {
                featured(
                    tint: StazaColor.markerRing,
                    overline: Text("home.upNext.exploration"),
                    title: Text(verbatim: exploration.title),
                    goal: Text(verbatim: exploration.description),
                    xp: QuestPills.showsReward(exploration.rewardXp) ? exploration.rewardXp : nil
                ) { EmptyView() }
            }
            .buttonStyle(.stazaCardPress)
            .accessibilityIdentifier("homeUpNext.exploration.\(exploration.id)")
        } else {
            Button { perform(.world) } label: {
                featured(
                    tint: StazaColor.markerRing,
                    overline: Text("home.upNext.plan.overline"),
                    title: Text("home.upNext.plan.title"),
                    goal: Text("home.upNext.plan.goal"),
                    xp: nil
                ) { EmptyView() }
            }
            .buttonStyle(.stazaCardPress)
            .accessibilityIdentifier("homeUpNext.plan")
        }
    }

    private func questCard(_ quest: AuthoredQuest) -> some View {
        featured(
            tint: StazaColor.accent,
            overline: Text(verbatim: quest.chainTitle) + Text(verbatim: " · ") + Text("quests.pill.step \(quest.step) \(quest.totalSteps)"),
            title: Text(verbatim: quest.title),
            goal: Text(verbatim: quest.description),
            xp: quest.xp
        ) {
            if quest.isNew == true {
                StazaChip("quests.pill.new", tint: StazaColor.accent)
            }
            if let attempt = quest.bestAttempt {
                ForEach(Array((attempt.criteria ?? []).filter { !$0.met }.enumerated()), id: \.offset) { _, criterion in
                    StazaChip("quests.pill.best \(QuestPills.criterion(criterion, locale: locale))")
                }
            }
            StazaChip(QuestPills.difficulty(quest.difficulty))
        }
    }

    /// The one emphasised card on Home: raised surface, panel radius and a tinted edge mark it
    /// as the next thing to do, without a gradient wash.
    private func featured<Pills: View>(tint: Color, overline: Text, title: Text, goal: Text, xp: Double?, @ViewBuilder pills: () -> Pills) -> some View {
        let shape = RoundedRectangle(cornerRadius: StazaRadius.panel, style: .continuous)
        return VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            overline
                .font(StazaFont.overline)
                .foregroundStyle(tint)
                .lineLimit(1)
            title
                .font(StazaFont.title)
                .foregroundStyle(StazaColor.textPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            goal
                .font(StazaFont.subheadline)
                .foregroundStyle(StazaColor.textMuted)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: StazaSpacing.sm) {
                MoreFlowLayout(spacing: StazaSpacing.xs + StazaSpacing.xxs) { pills() }
                Spacer(minLength: 0)
                if let xp {
                    Text("home.quest.reward \(StazaFormat.number(xp, locale: locale))")
                        .font(StazaFont.metricMedium)
                        .foregroundStyle(StazaColor.accent)
                        .lineLimit(1)
                        .fixedSize()
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(StazaColor.textSubtle)
                    .accessibilityHidden(true)
            }
            .padding(.top, StazaSpacing.xs)
        }
        .padding(StazaSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StazaColor.surfaceRaised, in: shape)
        .overlay(alignment: .leading) {
            Capsule().fill(tint).frame(width: 4).padding(.vertical, StazaSpacing.lg)
        }
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }

    private func explorationRow(_ exploration: QuestInstance) -> some View {
        StazaCard(padding: StazaSpacing.sm + StazaSpacing.xs) {
            HStack(spacing: StazaSpacing.sm) {
                Capsule()
                    .fill(StazaColor.markerRing)
                    .frame(width: 3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: StazaSpacing.xxs) {
                    Text("home.upNext.exploration")
                        .font(StazaFont.overline)
                        .foregroundStyle(StazaColor.markerRing)
                    Text(verbatim: exploration.title)
                        .font(StazaFont.subheadline.weight(.semibold))
                        .foregroundStyle(StazaColor.textPrimary)
                        .lineLimit(1)
                }
                Spacer(minLength: StazaSpacing.sm)
                if QuestPills.showsReward(exploration.rewardXp) {
                    Text("home.quest.reward \(StazaFormat.number(exploration.rewardXp, locale: locale))")
                        .font(StazaFont.metric)
                        .foregroundStyle(StazaColor.accent)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(StazaColor.textSubtle)
                    .accessibilityHidden(true)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Skill Atlas nodes the player can unlock now and nodes that are close (web `HomeSkillHighlights`).
struct SkillHighlightsSection: View {
    let highlights: HomeHighlights
    let onOpenSkillAtlas: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        SectionHeader("home.skillHighlights.header") {
            if highlights.skillPoints > 0 {
                StazaChip("home.skills.points \(StazaFormat.number(Double(highlights.skillPoints), locale: locale))", tint: StazaColor.accent)
            }
        }
        if !highlights.ready.isEmpty {
            group("home.skillHighlights.ready") {
                ForEach(highlights.ready) { node in
                    Button(action: onOpenSkillAtlas) { readyCard(node) }
                        .buttonStyle(.stazaCardPress)
                        .accessibilityIdentifier("homeSkill.ready.\(node.id)")
                }
            }
        } else if highlights.skillPoints > 0 {
            Button(action: onOpenSkillAtlas) {
                Label { Text("home.skillHighlights.spend \(highlights.skillPoints)") } icon: { Image(systemName: "chevron.right") }
                    .labelStyle(TrailingIconLabelStyle())
                    .font(StazaFont.footnote.weight(.medium))
                    .foregroundStyle(StazaColor.textMuted)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("homeSkill.spend")
        }
        if !highlights.almost.isEmpty {
            group("home.skillHighlights.almost") {
                ForEach(highlights.almost) { item in
                    Button(action: onOpenSkillAtlas) { almostCard(item) }
                        .buttonStyle(.stazaCardPress)
                        .accessibilityIdentifier("homeSkill.almost.\(item.id)")
                }
            }
        }
    }

    private func group<Cards: View>(_ title: LocalizedStringKey, @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            OverlineText(title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: StazaSpacing.sm) { cards() }
                    .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private func readyCard(_ node: HomeHighlights.Node) -> some View {
        card(node, tint: StazaColor.accent) {
            Text(verbatim: node.grant.label)
                .font(StazaFont.caption)
                .foregroundStyle(StazaColor.textMuted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text("home.skillHighlights.unlock \(node.cost)")
                .font(StazaFont.caption.weight(.bold))
                .foregroundStyle(StazaColor.onAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(StazaColor.accent, in: Capsule())
        }
    }

    private func almostCard(_ item: HomeHighlights.AlmostNode) -> some View {
        card(item.node, tint: nil) {
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
                if let requirement = item.blockingRequirement {
                    Text(verbatim: requirement.label)
                        .foregroundStyle(StazaColor.textMuted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(verbatim: "\(value(requirement.current))/\(value(requirement.target))")
                        .font(StazaFont.metricSmall)
                        .foregroundStyle(StazaColor.textPrimary)
                } else {
                    Text("home.skillHighlights.needsPoints \(max(item.node.cost - highlights.skillPoints, 1))")
                        .foregroundStyle(StazaColor.textMuted)
                }
            }
            .font(StazaFont.caption)
            StazaProgressBar(value: item.progress, tint: StazaColor.textMuted, height: 4)
        }
    }

    private func card<Content: View>(_ node: HomeHighlights.Node, tint: Color?, @ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: StazaSpacing.xs + StazaSpacing.xxs) {
            Label { Self.sportLabel(node.sport) } icon: { Image(systemName: SkillAtlasNodeGlyph.sportIcon(node.sport)) }
                .font(StazaFont.overline)
                .foregroundStyle(StazaColor.textMuted)
            Text(verbatim: node.name)
                .font(StazaFont.headline)
                .foregroundStyle(StazaColor.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            content()
        }
        .padding(StazaSpacing.md)
        .frame(width: 200, alignment: .leading)
        .frame(minHeight: 132, alignment: .topLeading)
        .background(StazaColor.surface, in: shape)
        .overlay(shape.strokeBorder(tint?.opacity(0.45) ?? StazaColor.border, lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }

    private func value(_ number: Double) -> String {
        StazaFormat.number(number, locale: locale, fractionDigits: number.rounded() == number ? 0 : 1)
    }

    static func sportLabel(_ sport: String) -> Text {
        switch sport {
        case "running": Text("addActivity.sport.running")
        case "hiking": Text("addActivity.sport.hiking")
        default: Text("addActivity.sport.cycling")
        }
    }
}

/// Title followed by its icon, for inline "more" links.
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: StazaSpacing.xs) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

/// Subtle press feedback for full-card buttons.
struct StazaCardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == StazaCardPressStyle {
    static var stazaCardPress: StazaCardPressStyle { StazaCardPressStyle() }
}

/// Shown instead of Up next until the first activity exists (web `HomeOnboarding`).
struct OnboardingCard: View {
    let onAddActivity: () -> Void

    var body: some View {
        StazaCard(tint: StazaColor.accent, padding: StazaSpacing.lg) {
            VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                OverlineText("home.onboarding.overline")
                Text("home.onboarding.title")
                    .font(StazaFont.title)
                    .foregroundStyle(StazaColor.textPrimary)
                Text("home.onboarding.body")
                    .font(StazaFont.subheadline)
                    .foregroundStyle(StazaColor.textMuted)
                VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                    step(1, "home.onboarding.step1")
                    step(2, "home.onboarding.step2")
                    step(3, "home.onboarding.step3")
                }
                Button("home.onboarding.cta", systemImage: "plus", action: onAddActivity)
                    .buttonStyle(.stazaPrimary)
                    .padding(.top, StazaSpacing.xs)
                    .accessibilityIdentifier("homeOnboardingButton")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("homeOnboarding")
    }

    private func step(_ number: Int, _ key: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
            Text(verbatim: "\(number).").font(StazaFont.metric).foregroundStyle(StazaColor.accent)
            Text(key).font(StazaFont.subheadline).foregroundStyle(StazaColor.textPrimary)
        }
    }
}

/// Skills and Achievements tiles (web `HomeAchievements`). Lifetime totals live on Progress.
struct HomeAchievementsSection: View {
    let achievements: HomeAchievements?
    let onOpenSkillAtlas: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        SectionHeader("home.achievements.header")
        if let achievements {
            HStack(alignment: .top, spacing: StazaSpacing.sm) {
                Button(action: onOpenSkillAtlas) { skillsTile(achievements) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeSkillsTile")
                achievementsTile(achievements)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func skillsTile(_ achievements: HomeAchievements) -> some View {
        StazaCard {
            VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                OverlineText("home.skills")
                HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.xs) {
                    Text(verbatim: StazaFormat.number(Double(achievements.unlockedSkills), locale: locale))
                        .font(StazaFont.metricLarge)
                        .foregroundStyle(StazaColor.textPrimary)
                    Text(verbatim: "/ \(StazaFormat.number(Double(achievements.totalSkills), locale: locale))")
                        .font(StazaFont.metric)
                        .foregroundStyle(StazaColor.textSubtle)
                }
                StazaProgressBar(value: achievements.totalSkills > 0 ? Double(achievements.unlockedSkills) / Double(achievements.totalSkills) : 0, tint: StazaColor.textPrimary)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxHeight: .infinity)
    }

    private func achievementsTile(_ achievements: HomeAchievements) -> some View {
        StazaCard {
            VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                OverlineText("home.achievements")
                Text(verbatim: StazaFormat.number(Double(achievements.earned.count), locale: locale))
                    .font(StazaFont.metricLarge)
                    .foregroundStyle(StazaColor.textPrimary)
                Spacer(minLength: 0)
                Group {
                    if achievements.earned.isEmpty {
                        Text("home.achievements.empty")
                    } else {
                        Text(verbatim: achievements.earned.prefix(2).map(\.label).joined(separator: " · "))
                    }
                }
                .font(StazaFont.caption)
                .foregroundStyle(StazaColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("homeAchievementsTile")
    }
}

/// Latest activity with a static route still and collected items (web `HomeRecentActivity`).
struct RecentActivityCard: View {
    let activity: ActivityHistoryItem
    let detail: ActivityDetail?
    let replay: ReplayTimeline?
    let basemap: Basemap?
    @Environment(\.locale) private var locale
    @Environment(\.redactionReasons) private var redactionReasons

    private var events: [ActivityDetailEvent] { detail?.events ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(StazaSpacing.md)
            if let replay, let basemap, let url = URL(string: basemap.styleUrl) {
                ReplayMapView(styleURL: url, timeline: replay, currentMs: replay.endMs, revealed: replay.reveals, isInteractive: false, palette: basemap.mapPalette)
                    .frame(height: 240)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else if redactionReasons.contains(.placeholder) {
                // Loading placeholder: hold the map's place without loading a map.
                StazaColor.map
                    .frame(height: 240)
                    .accessibilityHidden(true)
            }
            detailLine
                .font(StazaFont.metric)
                .foregroundStyle(StazaColor.textMuted)
                .padding(StazaSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(StazaColor.canvas.opacity(0.5))
            if detail != nil {
                collected.padding(StazaSpacing.md)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StazaColor.surface, in: shape)
        .overlay(shape.strokeBorder(StazaColor.border, lineWidth: 1))
        .clipShape(shape)
        .contentShape(shape)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous) }

    private var header: some View {
        HStack(alignment: .top, spacing: StazaSpacing.sm) {
            VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                if let date = activity.startedDate {
                    OverlineText(verbatim: ActivityStyle.overlineDate(date, locale: locale))
                }
                if !activity.title.isEmpty {
                    Text(verbatim: activity.title)
                        .font(StazaFont.headline)
                        .foregroundStyle(StazaColor.textPrimary)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: StazaSpacing.sm)
            XPValue(xp: activity.xpEarned, font: StazaFont.metricMedium)
        }
    }

    private var detailLine: Text {
        let revisits = detail?.revisitCount ?? activity.revisitCount ?? 0
        let hasVideo = detail?.hasVideo ?? activity.hasVideo ?? false
        var parts: [Text] = []
        if let meters = activity.distanceMeters { parts.append(Text(verbatim: StazaFormat.distance(meters: meters, locale: locale))) }
        parts.append(Self.sportLabel(activity.type))
        if let seconds = activity.durationSeconds { parts.append(Text(verbatim: ActivityStyle.duration(seconds: seconds, locale: locale))) }
        parts.append(Text("home.recent.detail.collected \(StazaFormat.number(Double(activity.collectedCount), locale: locale))"))
        if revisits > 0 { parts.append(Text("home.recent.detail.revisited \(StazaFormat.number(Double(revisits), locale: locale))")) }
        if activity.flowlineCount == 1 {
            parts.append(Text("home.recent.detail.flowline.one"))
        } else if activity.flowlineCount > 1 {
            parts.append(Text("home.recent.detail.flowlines \(StazaFormat.number(Double(activity.flowlineCount), locale: locale))"))
        }
        if hasVideo { parts.append(Text("home.recent.detail.pov")) }
        return parts.dropFirst().reduce(parts[0]) { $0 + Text(verbatim: " · ").foregroundStyle(StazaColor.textSubtle) + $1 }
    }

    @ViewBuilder
    private var collected: some View {
        if events.isEmpty {
            Text("home.recent.noFinds")
                .font(StazaFont.subheadline)
                .foregroundStyle(StazaColor.textMuted)
        } else {
            VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                OverlineText("home.recent.collected")
                MoreFlowLayout {
                    ForEach(events.prefix(4)) { event in
                        StazaChip(verbatim: event.collectible.name, tint: StazaColor.textPrimary)
                    }
                }
            }
        }
    }

    static func sportLabel(_ type: String) -> Text {
        switch type {
        case "cycling": Text("home.sport.cycling")
        case "running": Text("home.sport.running")
        case "hiking": Text("home.sport.hiking")
        case "walking": Text("home.sport.walking")
        default: Text("home.sport.unknown")
        }
    }
}
