import SwiftUI

/// Named to avoid clashing with SwiftUI's `ProgressView`.
struct ProgressView_: View {
    @Environment(AppContainer.self) private var container
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var model: ProgressDashboardModel?

    private let gridColumns = [GridItem(.flexible(), spacing: StazaSpacing.md), GridItem(.flexible(), spacing: StazaSpacing.md)]

    var body: some View {
        Group {
            if let model, !model.showsPlaceholder { content(model) } else { placeholder }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .stazaScreen()
        .navigationDestination(for: ActivityHistoryItem.self) { ActivityDetailView(activity: $0) }
        .task(id: container.dataRevision) {
            if model == nil { model = ProgressDashboardModel(api: container.apiClient) }
            await model?.load()
        }
        .accessibilityIdentifier("progressScreen")
    }

    @ViewBuilder
    private func content(_ model: ProgressDashboardModel) -> some View {
        if let dashboard = model.dashboard {
            ScrollView {
                list(dashboard: dashboard, active: model.activeQuests, locked: model.lockedQuests,
                     finished: model.finishedQuests, capabilities: model.capabilities,
                     showsNewRewards: model.showsNewRewards)
            }
            .refreshable { await model.load() }
        } else {
            ScrollView {
                StazaStateView(systemImage: "exclamationmark.triangle.fill", tint: StazaColor.danger, title: Text("progress.error")) {
                    Button("quests.retry") { Task { await model.load() } }.buttonStyle(.stazaSecondary)
                }
                .padding(.horizontal, StazaSpacing.md)
            }
            .refreshable { await model.load() }
        }
    }

    /// The loaded layout with sample content, shown redacted until the first dashboard arrives.
    private var placeholder: some View {
        let quests = AuthoredQuest.placeholders
        return ScrollView {
            list(dashboard: .placeholder,
                 active: quests.filter { $0.state == .active },
                 locked: quests.filter { $0.state == .locked },
                 finished: quests.filter { $0.state == .completed },
                 capabilities: .placeholder,
                 showsNewRewards: false)
                .stazaLoadingPlaceholder("home.loading")
        }
        .scrollDisabled(true)
    }

    private func list(dashboard: ProgressDashboard, active: [AuthoredQuest], locked: [AuthoredQuest],
                      finished: [AuthoredQuest], capabilities: PlayerCapabilities?, showsNewRewards: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: StazaSpacing.md) {
            if showsNewRewards { rewardsBanner }
            LevelHeroCard(progress: dashboard.progress, showsTotalXp: true)
            if !active.isEmpty || !locked.isEmpty {
                questsSection(active: active, locked: locked)
            }
            if !finished.isEmpty { finishedQuestsSection(finished) }
            lifetimeSection(dashboard)
            if let capabilities, !capabilities.badges.isEmpty || !capabilities.titles.isEmpty {
                badgesTitlesSection(capabilities)
            }
            milestonesSection(dashboard.milestones)
            if !dashboard.sportRecords.isEmpty { recordsSection(dashboard.sportRecords) }
            if !dashboard.recentActivities.isEmpty { recentSection(dashboard.recentActivities) }
            allActivitiesLink
        }
        .padding(.horizontal, StazaSpacing.md)
        .padding(.vertical, StazaSpacing.sm)
    }

    private var rewardsBanner: some View {
        StazaCard(tint: StazaColor.accent) {
            HStack(spacing: StazaSpacing.md) {
                IconBadge(systemImage: "sparkles", tint: StazaColor.accent)
                Text("progress.newRewards")
                    .font(StazaFont.headline)
                    .foregroundStyle(StazaColor.accent)
                Spacer(minLength: 0)
            }
        }
        .background(StazaColor.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("newRewardsBanner")
    }

    private func lifetimeSection(_ dashboard: ProgressDashboard) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            SectionHeader("progress.lifetime")
            StazaCard {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: StazaSpacing.md) {
                    StatTile(label: "progress.stat.totalXp", value: StazaFormat.number(dashboard.progress.totalXp, locale: locale), tint: StazaColor.accent)
                    StatTile(label: "progress.stat.distance", value: StazaFormat.distance(meters: dashboard.lifetime.distanceMeters, locale: locale))
                    StatTile(label: "progress.stat.collectibles", value: StazaFormat.number(Double(dashboard.lifetime.totalCollectibles), locale: locale))
                    StatTile(label: "progress.stat.flowlines", value: StazaFormat.number(Double(dashboard.lifetime.totalFlowlines), locale: locale))
                }
            }
        }
    }

    private func milestonesSection(_ milestones: ProgressDashboard.Milestones) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            SectionHeader("progress.milestones.header")
            HStack(spacing: StazaSpacing.sm) {
                milestoneTile("progress.milestone.places", systemImage: "mappin.and.ellipse", count: milestones.places, tint: StazaColor.rarityRare)
                milestoneTile("progress.milestone.peaks", systemImage: "mountain.2.fill", count: milestones.peaks, tint: StazaColor.rarityEpic)
                milestoneTile("progress.milestone.passes", systemImage: "road.lanes", count: milestones.mountainPasses, tint: StazaColor.rarityLegendary)
            }
        }
    }

    private func milestoneTile(_ label: LocalizedStringKey, systemImage: String, count: Int, tint: Color) -> some View {
        StazaCard(padding: StazaSpacing.sm + StazaSpacing.xs) {
            VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                IconBadge(systemImage: systemImage, tint: tint, size: 28)
                StatTile(label: label, value: StazaFormat.number(Double(count), locale: locale))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func recordsSection(_ records: [ProgressDashboard.SportRecord]) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            SectionHeader("progress.records")
            ForEach(records) { record in
                StazaCard {
                    HStack(alignment: .top, spacing: StazaSpacing.md) {
                        IconBadge(systemImage: Self.sportSymbol(record.type))
                        VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                            Self.sportName(record.type)
                                .font(StazaFont.headline)
                                .foregroundStyle(StazaColor.textPrimary)
                            Text("progress.recordDetail \(record.activityCount) \(StazaFormat.distance(meters: record.longestDistanceMeters, locale: locale))")
                                .font(StazaFont.subheadline)
                                .foregroundStyle(StazaColor.textMuted)
                            MetricLine(items: recordMetrics(record))
                        }
                        Spacer(minLength: 0)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func recordMetrics(_ record: ProgressDashboard.SportRecord) -> [String] {
        var items = [StazaFormat.distance(meters: record.distanceMeters, locale: locale)]
        if let gain = record.highestElevationGainM, gain > 0 {
            items.append("\(StazaFormat.number(gain, locale: locale)) m ↑")
        }
        return items
    }

    private func recentSection(_ recent: [ProgressDashboard.RecentActivity]) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            SectionHeader("progress.recent")
            ForEach(recent) { item in
                NavigationLink(value: item.activity) {
                    StazaCard {
                        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                            HStack(alignment: .center, spacing: StazaSpacing.md) {
                                IconBadge(systemImage: Self.sportSymbol(item.activity.type))
                                VStack(alignment: .leading, spacing: StazaSpacing.xxs) {
                                    if let date = item.activity.startedDate {
                                        OverlineText(verbatim: StazaFormat.date(date, locale: locale))
                                    }
                                    Text(verbatim: item.activity.title)
                                        .font(StazaFont.headline)
                                        .foregroundStyle(StazaColor.textPrimary)
                                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                                    // At accessibility sizes the XP moves under the title so the
                                    // title keeps the row's width.
                                    if dynamicTypeSize.isAccessibilitySize { recentXp(item.activity) }
                                }
                                Spacer(minLength: StazaSpacing.sm)
                                if !dynamicTypeSize.isAccessibilitySize { recentXp(item.activity) }
                                Image(systemName: "chevron.right")
                                    .font(StazaFont.footnote.weight(.semibold))
                                    .foregroundStyle(StazaColor.textSubtle)
                                    .accessibilityHidden(true)
                            }
                            let metrics = activityMetrics(item.activity)
                            if !metrics.isEmpty { MetricLine(items: metrics) }
                            StazaProgressBar(value: item.xpPercentOfBest / 100, height: 4)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func recentXp(_ activity: ActivityHistoryItem) -> some View {
        Text("activities.row.xp \(StazaFormat.number(activity.xpEarned, locale: locale))")
            .font(StazaFont.metric.weight(.semibold))
            .foregroundStyle(StazaColor.accent)
    }

    private func activityMetrics(_ activity: ActivityHistoryItem) -> [String] {
        var items: [String] = []
        if let meters = activity.distanceMeters { items.append(StazaFormat.distance(meters: meters, locale: locale)) }
        if let seconds = activity.durationSeconds, seconds > 0 {
            let formatter = DateComponentsFormatter()
            formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
            formatter.unitsStyle = .abbreviated
            var calendar = Calendar.current
            calendar.locale = locale
            formatter.calendar = calendar
            if let text = formatter.string(from: seconds) { items.append(text) }
        }
        return items
    }

    private func questsSection(active: [AuthoredQuest], locked: [AuthoredQuest]) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            SectionHeader("progress.quests")
            if !active.isEmpty { QuestTaskList(quests: active) }
            if !locked.isEmpty {
                CollapsibleQuestGroup(label: Text("progress.quests.locked \(locked.count)"),
                                      systemImage: "lock.fill", quests: locked)
                    .accessibilityIdentifier("lockedQuestsGroup")
            }
        }
    }

    private func finishedQuestsSection(_ finished: [AuthoredQuest]) -> some View {
        CollapsibleQuestGroup(label: Text("progress.quests.finished \(finished.count)"),
                              systemImage: "checkmark.square.fill", quests: finished)
            .accessibilityIdentifier("finishedQuestsGroup")
    }

    private func badgesTitlesSection(_ capabilities: PlayerCapabilities) -> some View {
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            SectionHeader("progress.badgesTitles")
            MoreFlowLayout {
                ForEach(capabilities.badges) { badge in
                    StazaChip(verbatim: badge.label, systemImage: "rosette", tint: StazaColor.accent)
                        .accessibilityLabel(Text("progress.badge \(badge.label)"))
                }
                ForEach(capabilities.titles) { title in
                    StazaChip(verbatim: title.label, systemImage: "textformat", tint: StazaColor.textMuted)
                        .accessibilityLabel(Text("progress.title \(title.label)"))
                }
            }
        }
    }

    private var allActivitiesLink: some View {
        NavigationLink { ActivitiesView().navigationTitle("progress.allActivities") } label: {
            StazaCard {
                HStack(spacing: StazaSpacing.md) {
                    IconBadge(systemImage: "list.bullet.rectangle.fill")
                    Text("progress.allActivities")
                        .font(StazaFont.headline)
                        .foregroundStyle(StazaColor.textPrimary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(StazaFont.footnote.weight(.semibold))
                        .foregroundStyle(StazaColor.textSubtle)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, StazaSpacing.sm)
        .accessibilityIdentifier("allActivitiesLink")
    }

    private static func sportName(_ type: String) -> Text {
        switch type.lowercased() {
        case "cycling": Text("addActivity.sport.cycling")
        case "running": Text("addActivity.sport.running")
        case "hiking": Text("addActivity.sport.hiking")
        default: Text(verbatim: type.capitalized)
        }
    }

    private static func sportSymbol(_ type: String) -> String {
        switch type.lowercased() {
        case let t where t.contains("run"): "figure.run"
        case let t where t.contains("hik") || t.contains("walk"): "figure.hiking"
        case let t where t.contains("ski"): "figure.skiing.downhill"
        default: "bicycle"
        }
    }
}

#Preview {
    NavigationStack { ProgressView_() }
        .environment(AppContainer())
        .preferredColorScheme(.dark)
}
