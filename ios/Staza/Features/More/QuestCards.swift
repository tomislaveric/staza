import SwiftUI

/// Generic quest row: state stripe, optional overline, title (with optional NEW pill), one-line
/// goal, pills and trailing XP. `completed` rows are dimmed with a success stripe; `showsChevron`
/// marks the row as navigable.
struct TaskRow<Pills: View>: View {
    let completed: Bool
    var isNew = false
    var overline: AnyView? = nil
    let title: Text
    var goal: Text?
    var showsChevron = false
    var xp: Double? = nil
    @ViewBuilder let pills: Pills
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .center, spacing: StazaSpacing.sm) {
            HStack(alignment: .top, spacing: StazaSpacing.sm + StazaSpacing.xs) {
                Capsule()
                    .fill(completed ? StazaColor.success : StazaColor.accent)
                    .frame(width: 3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                    if let overline { overline }
                    HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
                        title
                            .font(StazaFont.headline)
                            .foregroundStyle(completed ? StazaColor.textMuted : StazaColor.textPrimary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                        if isNew {
                            StazaChip("quests.pill.new", tint: StazaColor.accent)
                        }
                        Spacer(minLength: 0)
                    }
                    if let goal {
                        goal
                            .font(StazaFont.subheadline)
                            .foregroundStyle(StazaColor.textMuted)
                            .lineLimit(1)
                    }
                    if Pills.self != EmptyView.self {
                        MoreFlowLayout(spacing: StazaSpacing.xs + StazaSpacing.xxs) { pills }
                            .padding(.top, StazaSpacing.xxs)
                    }
                }
                .opacity(completed ? 0.7 : 1)
                if let xp {
                    Text("home.quest.reward \(StazaFormat.number(xp, locale: locale))")
                        .font(StazaFont.metric)
                        .foregroundStyle(StazaColor.accent)
                        .lineLimit(1)
                        .fixedSize()
                        .opacity(completed ? 0.7 : 1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(StazaColor.textSubtle)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, StazaSpacing.sm + StazaSpacing.xs)
        .accessibilityElement(children: .combine)
    }
}

/// A quest row: title, one-line goal and pills. Shared by Progress and the Quests list.
struct QuestTaskRow: View {
    let quest: AuthoredQuest
    var showsChevron = false
    @Environment(\.locale) private var locale

    var body: some View {
        TaskRow(
            completed: quest.state == .completed,
            isNew: quest.isNew == true,
            overline: AnyView(QuestOverline(quest: quest)),
            title: Text(verbatim: quest.title),
            goal: Text(verbatim: quest.description),
            showsChevron: showsChevron,
            xp: QuestPills.showsReward(quest.xp) ? quest.xp : nil
        ) {
            if quest.state == .completed {
                StazaChip("quests.state.completed", systemImage: "checkmark", tint: StazaColor.success)
            }
            if quest.state == .active, let attempt = quest.bestAttempt {
                ForEach(Array((attempt.criteria ?? []).filter { !$0.met }.enumerated()), id: \.offset) { _, criterion in
                    StazaChip("quests.pill.best \(QuestPills.criterion(criterion, locale: locale))")
                }
            }
            StazaChip(QuestPills.difficulty(quest.difficulty))
        }
    }
}

/// Quests as one card: open and finished quests as rows, locked ones with a lock pill.
struct QuestTaskList: View {
    let quests: [AuthoredQuest]

    var body: some View {
        StazaCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(quests.enumerated()), id: \.element.id) { index, quest in
                    if index > 0 { Divider().overlay(StazaColor.border) }
                    if quest.state == .locked {
                        LockedQuestRow(quest: quest).padding(.vertical, StazaSpacing.xs)
                    } else {
                        QuestTaskRow(quest: quest)
                    }
                }
            }
            .padding(.horizontal, StazaSpacing.md)
        }
    }
}

/// Collapsed card listing quests behind a disclosure label (locked or finished quests).
struct CollapsibleQuestGroup: View {
    let label: Text
    let systemImage: String
    let quests: [AuthoredQuest]

    var body: some View {
        StazaCard(padding: StazaSpacing.sm + StazaSpacing.xs) {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(quests.enumerated()), id: \.element.id) { index, quest in
                        if index > 0 { Divider().overlay(StazaColor.border) }
                        if quest.state == .locked {
                            LockedQuestRow(quest: quest)
                        } else {
                            QuestTaskRow(quest: quest)
                        }
                    }
                }
                .padding(.top, StazaSpacing.xs)
            } label: {
                Label { label } icon: { Image(systemName: systemImage) }
                    .font(StazaFont.subheadline.weight(.medium))
                    .foregroundStyle(StazaColor.textMuted)
            }
            .tint(StazaColor.textMuted)
        }
    }
}

/// One-line locked quest with a pill naming what unlocks it.
struct LockedQuestRow: View {
    let quest: AuthoredQuest

    var body: some View {
        HStack(spacing: StazaSpacing.sm) {
            Text(verbatim: quest.title)
                .font(StazaFont.subheadline)
                .foregroundStyle(StazaColor.textMuted)
                .lineLimit(1)
            Spacer(minLength: StazaSpacing.sm)
            if let node = quest.requiredNode {
                StazaChip(verbatim: node.premium == true ? "\(node.name) · PRO" : node.name, systemImage: "lock.fill", tint: StazaColor.textSubtle)
            } else if let previous = quest.requiredQuestTitle {
                StazaChip("quests.pill.after \(previous)", systemImage: "lock.fill", tint: StazaColor.textSubtle)
            } else {
                StazaChip("quests.state.locked", systemImage: "lock.fill", tint: StazaColor.textSubtle)
            }
        }
        .padding(.vertical, StazaSpacing.xs)
        .accessibilityElement(children: .combine)
    }
}

/// "Chain · Step 1/2" above a quest's title, on Home and in quest lists.
struct QuestOverline: View {
    let quest: AuthoredQuest

    var body: some View {
        (Text(verbatim: quest.chainTitle) + Text(verbatim: " · ") + Text("quests.pill.step \(quest.step) \(quest.totalSteps)"))
            .font(StazaFont.overline)
            .foregroundStyle(quest.state == .completed ? StazaColor.textMuted : StazaColor.accent)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

enum QuestPills {
    /// A reward of 0 XP isn't worth showing.
    static func showsReward(_ xp: Double) -> Bool { xp > 0 }

    static func difficulty(_ difficulty: String) -> LocalizedStringKey {
        switch difficulty {
        case "easy": "quests.difficulty.easy"
        case "medium": "quests.difficulty.medium"
        case "hard": "quests.difficulty.hard"
        case "prestige": "quests.difficulty.prestige"
        default: LocalizedStringKey(difficulty.prefix(1).uppercased() + difficulty.dropFirst())
        }
    }

    /// "12/30 km" for an unmet criterion of the best attempt; falls back to its label when values are absent.
    static func criterion(_ criterion: AuthoredQuest.BestAttempt.Criterion, locale: Locale) -> String {
        guard let current = criterion.current, let required = criterion.required else { return criterion.label }
        let values = "\(value(current, locale: locale))/\(value(required, locale: locale))"
        guard let unit = criterion.unit, !unit.isEmpty else { return values }
        return "\(values) \(unit)"
    }

    private static func value(_ number: Double, locale: Locale) -> String {
        StazaFormat.number(number, locale: locale, fractionDigits: number.rounded() == number ? 0 : 1)
    }
}
