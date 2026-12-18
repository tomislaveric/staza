import SwiftUI

/// Colours of the replay HUD (`app-shell.css` `.replay-hud*`).
private enum HUDStyle {
    static let panel = Color(red: 11 / 255, green: 12 / 255, blue: 15 / 255).opacity(0.86)
    static let track = Color(red: 0x2c / 255, green: 0x30 / 255, blue: 0x39 / 255)
    static let flowTeal = Color(red: 0x9f / 255, green: 0xd3 / 255, blue: 0xe4 / 255)
    static let behind = Color(red: 0xe8 / 255, green: 0x73 / 255, blue: 0x5f / 255)
    static let timelineFill = Color(red: 0x5e / 255, green: 0xc8 / 255, blue: 0xc2 / 255)
    static let timelineTrack = Color(red: 0x4a / 255, green: 0x4f / 255, blue: 0x59 / 255).opacity(0.85)
    static let flowline = Color(red: 0x6b / 255, green: 0x9e / 255, blue: 0xac / 255)
    static let revisit = Color(red: 0xc9 / 255, green: 0xb4 / 255, blue: 0x6a / 255)
    static let stop = Color(red: 0x9a / 255, green: 0xa0 / 255, blue: 0xaa / 255)

    // Fonts sit on text styles so the HUD scales with Dynamic Type; numbers use the condensed
    // metric voice (`StazaFont.metric*`).
    static let xp = Font.title2.weight(.bold).width(.condensed).monospacedDigit()
    static let xpCompact = Font.headline.weight(.bold).width(.condensed).monospacedDigit()
    static let runSpeed = Font.title2.weight(.bold).width(.condensed).monospacedDigit()
    static let runVerdict = Font.title3.weight(.bold).width(.condensed).monospacedDigit()
    /// The uppercase "FLOWLINE" tag keeps the web HUD's mono label look.
    static let tag = Font.system(.caption2, design: .monospaced).weight(.medium)
}

/// "4:12" or "1:04:12".
func replayClock(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded()))
    let hours = total / 3600, minutes = (total % 3600) / 60, rest = total % 60
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}

private struct HUDPanel<Content: View>: View {
    var border: Color = StazaColor.border.opacity(0.6)
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(HUDPanel.panelBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(border, lineWidth: 1))
    }

    static var panelBackground: Color { Color(red: 11 / 255, green: 12 / 255, blue: 15 / 255).opacity(0.86) }
}

private struct ThinBar: View {
    let fraction: Double
    var fill: Color = StazaColor.accent

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(HUDStyle.track)
                Capsule().fill(fill).frame(width: proxy.size.width * ReplayMath.clamp(fraction))
            }
        }
        .frame(height: 3)
    }
}

/// The live HUD on the map: XP with the level bar; while a run is on, a compact XP (no level) and the
/// Flowline panel share one row (`replay-tab.js`). Distance and time of day sit in the dock
/// (`ReplayReadout`).
struct ReplayHUDOverlay: View {
    @Environment(\.locale) private var locale
    let model: ReplayModel

    var body: some View {
        let hud = model.hud
        HStack(alignment: .top, spacing: StazaSpacing.sm) {
            xpPanel(hud, compact: hud.run != nil)
            if let run = hud.run {
                ReplayRunHUD(run: run)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.26), value: hud.run?.id)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func xpPanel(_ hud: ReplayHUDState, compact: Bool) -> some View {
        HUDPanel {
            VStack(alignment: .leading, spacing: 3) {
                Text("replay.xp \(StazaFormat.number(hud.xp, locale: locale))")
                    .font(compact ? HUDStyle.xpCompact : HUDStyle.xp)
                    .foregroundStyle(StazaColor.accent)
                    .lineLimit(1)
                if compact {
                    ThinBar(fraction: hud.levelProgress)
                } else if let level = hud.level {
                    ThinBar(fraction: hud.levelProgress).frame(width: 112)
                    Text("replay.level \(StazaFormat.number(Double(level), locale: locale))")
                        .font(StazaFont.metricTiny)
                        .foregroundStyle(StazaColor.textMuted)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: level)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxHeight: .infinity, alignment: compact ? .center : .top)
        }
    }
}

/// The Flowline panel: full width, two rows. Row 1: name, then live speed, elapsed time and the gap
/// to the best (or the verdict, "New best −0:08", once finished). Row 2: progress and elevation (or
/// the summary, "4:12 · 34.2 km/h avg · +50 XP").
struct ReplayRunHUD: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    let run: ReplayHUDState.Run

    var body: some View {
        HUDPanel(border: HUDStyle.flowTeal.opacity(0.28)) {
            VStack(alignment: .leading, spacing: 5) {
                // The name is cut off to keep the numbers beside it; only at accessibility text sizes
                // do the numbers drop under the name.
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        title
                        trailing
                    }
                } else {
                    HStack(alignment: .center, spacing: StazaSpacing.sm) {
                        title.layoutPriority(-1)
                        Spacer(minLength: 0)
                        trailing
                    }
                }
                if run.finished {
                    Text(verbatim: summary)
                        .font(StazaFont.metricTiny)
                        .foregroundStyle(StazaColor.textMuted)
                        .lineLimit(1)
                } else {
                    progressRow
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.xs + 2) {
            Text("replay.run.kind")
                .font(HUDStyle.tag)
                .textCase(.uppercase)
                .foregroundStyle(HUDStyle.flowTeal)
                .fixedSize()
            Text(run.name)
                .font(StazaFont.callout.weight(.semibold))
                .foregroundStyle(StazaColor.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            if run.isNew {
                Text("replay.run.new").font(Font.caption2.weight(.semibold)).foregroundStyle(StazaColor.accent).fixedSize()
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        if run.finished {
            Text(verbatim: ReplayFlowlineRuns.verdictLabel(elapsedS: run.runElapsedS, previousBestS: run.previousBestS))
                .font(HUDStyle.runVerdict)
                .foregroundStyle(run.verdictKind == .best ? StazaColor.success : run.verdictKind == .slower ? HUDStyle.behind : StazaColor.textPrimary)
                .fixedSize()
                .transition(.opacity)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: StazaFormat.number(run.speedKmh, locale: locale))
                        .font(HUDStyle.runSpeed)
                        .foregroundStyle(StazaColor.textPrimary)
                        .frame(minWidth: 26, alignment: .trailing)
                    Text("replay.run.kmh").font(StazaFont.metricTiny).foregroundStyle(StazaColor.textMuted)
                }
                Text(verbatim: replayClock(run.elapsedS))
                    .font(StazaFont.metric)
                    .foregroundStyle(StazaColor.textPrimary)
                gapLine
            }
            .fixedSize()
        }
    }

    private var progressRow: some View {
        HStack(spacing: StazaSpacing.sm) {
            ThinBar(fraction: run.fraction).frame(minWidth: 40)
            Text("replay.run.of \(StazaFormat.number(run.distanceMeters / 1000, locale: locale, fractionDigits: 1)) \(StazaFormat.number(run.lengthMeters / 1000, locale: locale, fractionDigits: 1))")
                .font(StazaFont.metricTiny)
                .foregroundStyle(StazaColor.textMuted)
                .fixedSize()
            if let profile = run.profile, !profile.isEmpty { elevation(profile) }
        }
    }

    @ViewBuilder private var gapLine: some View {
        if run.showGap, let gap = run.gapS {
            let rounded = (gap + 0.5).rounded(.down)
            Text("replay.run.vsBest \(ReplayFlowlineRuns.formatGap(gap))")
                .font(StazaFont.metricTiny)
                .foregroundStyle(rounded < 0 ? StazaColor.success : rounded > 0 ? HUDStyle.behind : StazaColor.textMuted)
        } else if let best = run.previousBestS {
            Text("replay.run.best \(replayClock(best))")
                .font(StazaFont.metricTiny)
                .foregroundStyle(StazaColor.textMuted)
        }
    }

    private var summary: String {
        var parts = [replayClock(run.runElapsedS),
                     String(localized: "replay.run.avg \(StazaFormat.number(run.averageSpeedMps * 3.6, locale: locale, fractionDigits: 1))")]
        if let xp = run.xp, xp > 0 { parts.append(String(localized: "replay.xp \(StazaFormat.number(xp, locale: locale))")) }
        return parts.joined(separator: " · ")
    }

    private func elevation(_ profile: [ReplayFlowlineRuns.ProfileSample]) -> some View {
        HStack(spacing: StazaSpacing.sm) {
            Canvas { context, size in
                let points = ReplayFlowlineRuns.profilePoints(profile)
                var path = Path()
                for (index, point) in points.enumerated() {
                    let p = CGPoint(x: point.x * size.width, y: size.height - point.y * size.height)
                    if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                context.stroke(path, with: .color(HUDStyle.flowTeal), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                let x = run.fraction * size.width
                var cursor = Path()
                cursor.move(to: CGPoint(x: x, y: 0))
                cursor.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(cursor, with: .color(StazaColor.accent), lineWidth: 1.5)
            }
            .frame(width: 72, height: 18)
            Group {
                if let elevation = run.elevationM {
                    Text(verbatim: "\(StazaFormat.number(elevation.rounded(), locale: locale)) m")
                }
                if let gain = run.gainM {
                    Text(verbatim: "+\(StazaFormat.number(gain.rounded(), locale: locale)) m")
                }
            }
            .font(StazaFont.metricTiny)
            .foregroundStyle(StazaColor.textMuted)
            .fixedSize()
        }
    }
}

/// The timeline: fill and markers by activity time; tap or drag to seek (`replay-tab.js` `mountTimeline`).
struct ReplayTimelineBar: View {
    let model: ReplayModel

    var body: some View {
        let fraction = model.hud.fraction
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(HUDStyle.timelineTrack).frame(height: 3).offset(y: 7.5)
                Capsule().fill(HUDStyle.timelineFill).frame(width: width * fraction, height: 3).offset(y: 7.5)
                ForEach(model.script.marks) { mark in markView(mark, width: width) }
            }
            .frame(height: 18)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                model.seek(activityFraction: value.location.x / max(1, width))
            })
        }
        .frame(height: 18)
        .accessibilityElement()
        .accessibilityLabel(Text("activityDetail.replay.scrubber"))
        .accessibilityValue(Text("replay.timeline.value \(Int((fraction * 100).rounded()))"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.seek(activityFraction: fraction + 0.02)
            case .decrement: model.seek(activityFraction: fraction - 0.02)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("replayScrubber")
    }

    @ViewBuilder
    private func markView(_ mark: ReplayTimelineMark, width: CGFloat) -> some View {
        switch mark.kind {
        case .flowline:
            // Flowlines span their run; a minimum width keeps short ones visible.
            let barWidth = max(8, ((mark.endAt ?? mark.at) - mark.at) * width)
            RoundedRectangle(cornerRadius: 2).fill(HUDStyle.flowline)
                .frame(width: barWidth, height: 6)
                .offset(x: mark.at * width, y: 6)
        default:
            let size: CGFloat = mark.kind == .collectible ? 12 : mark.kind == .revisit ? 10 : 9
            let color = mark.kind == .collectible ? StazaColor.accent : mark.kind == .revisit ? HUDStyle.revisit : HUDStyle.stop
            Circle().fill(color)
                .overlay(Circle().strokeBorder(StazaColor.map, lineWidth: 2))
                .frame(width: size, height: size)
                .offset(x: mark.at * width - size / 2, y: (18 - size) / 2)
        }
    }
}

/// The replay's result, docked at the bottom of the map once it ends (`ReplayResultBar`).
struct ReplayResultBar: View {
    @Environment(\.locale) private var locale
    let model: ReplayModel
    let detail: ActivityDetail
    let hasCollection: Bool
    var onSeeCollection: () -> Void = {}
    @ScaledMetric(relativeTo: .title2) private var xpSize: CGFloat = 24

    var body: some View {
        let outcome = model.script.outcome
        let earned = outcome?.xp.total ?? detail.xpEarned
        let state = outcome.map { ReplayHUD.levelState($0, gainedXp: $0.xp.total) }
        let skillPoints = outcome?.progression.skillPointsEarned ?? 0
        let quests = outcome?.questsCompleted ?? 0
        HStack(alignment: .top, spacing: StazaSpacing.sm) {
            VStack(alignment: .leading, spacing: StazaSpacing.xs + 2) {
                HStack(alignment: .center, spacing: StazaSpacing.md) {
                    Text("replay.xp \(StazaFormat.number(earned, locale: locale))")
                        .font(.system(size: xpSize, weight: .bold).width(.condensed).monospacedDigit())
                        .foregroundStyle(StazaColor.accent)
                        .lineLimit(1)
                        .fixedSize()
                    if let outcome, let state {
                        VStack(alignment: .leading, spacing: 4) {
                            Group {
                                if outcome.progression.levelsGained > 0 {
                                    Text("replay.levelUp \(StazaFormat.number(Double(outcome.progression.previousLevel), locale: locale)) \(StazaFormat.number(Double(state.level), locale: locale))")
                                } else {
                                    Text("replay.level \(StazaFormat.number(Double(state.level), locale: locale))")
                                }
                            }
                            .font(StazaFont.footnote.weight(.semibold))
                            .foregroundStyle(StazaColor.textPrimary)
                            ThinBar(fraction: state.progressToNextLevel).frame(maxWidth: 140)
                        }
                    }
                }
                if skillPoints > 0 || quests > 0 {
                    HStack(spacing: StazaSpacing.xs) {
                        if skillPoints > 0 { chip(Text("replay.result.skillPoints \(skillPoints)"), tint: StazaColor.accent) }
                        if quests > 0 { chip(Text("replay.result.quests \(quests)"), tint: StazaColor.success) }
                    }
                }
                let facts = factsLine(outcome: outcome)
                if !facts.isEmpty {
                    Text(verbatim: facts)
                        .font(StazaFont.caption)
                        .foregroundStyle(StazaColor.textMuted)
                        .lineLimit(2)
                }
                if hasCollection {
                    Button(action: onSeeCollection) {
                        Label("replay.result.seeCollection", systemImage: "arrow.down")
                            .labelStyle(TrailingIconLabelStyle())
                            .font(StazaFont.caption.weight(.semibold))
                            .foregroundStyle(StazaColor.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("replaySeeCollection")
                }
            }
            Spacer(minLength: 0)
            Button {
                model.resultDismissed = true
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(StazaColor.textMuted)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("replay.result.close"))
        }
        .padding(StazaSpacing.sm + StazaSpacing.xs)
        .stazaGlass(cornerRadius: StazaRadius.card)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("replay.result.label"))
        .accessibilityIdentifier("replayResult")
    }

    private func chip(_ text: Text, tint: Color) -> some View {
        text
            .font(StazaFont.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, StazaSpacing.sm)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }

    /// "2 collectibles · 1 revisited · 11 Flowlines · 137 km".
    private func factsLine(outcome: ReplayOutcome?) -> String {
        let collected = outcome?.collectibles?.newCount ?? detail.collectedCount
        let revisits = outcome?.collectibles?.revisitCount ?? detail.revisitCount ?? 0
        let flowlines = outcome?.flowlines?.completedCount ?? model.script.completions.count
        var parts: [String] = []
        if collected > 0 { parts.append(String(localized: "replay.facts.collectibles \(collected)")) }
        if revisits > 0 { parts.append(String(localized: "replay.facts.revisited \(revisits)")) }
        if flowlines > 0 { parts.append(String(localized: "replay.facts.flowlines \(flowlines)")) }
        if let meters = detail.distanceMeters, meters > 0 { parts.append(StazaFormat.distance(meters: meters, locale: locale)) }
        return parts.joined(separator: " · ")
    }
}

/// "On this ride", under the replay map: collectibles first (tap to jump the replay to that moment),
/// then the completed Flowlines, compact, the first three with "Show all".
struct RideCollectionSection: View {
    static let flowlinesShown = 3
    @Environment(\.locale) private var locale
    let model: ReplayModel
    var onJump: () -> Void = {}
    @State private var showAll = false

    var body: some View {
        let moments = model.script.moments
        let completions = model.script.completions
        let now = model.hud.timestampMs
        let ended = model.isEnded
        VStack(alignment: .leading, spacing: StazaSpacing.sm) {
            if moments.isEmpty && completions.isEmpty {
                Text("replay.ride.empty")
                    .font(StazaFont.footnote)
                    .foregroundStyle(StazaColor.textMuted)
            } else {
                Text("replay.ride.title")
                    .font(StazaFont.section)
                    .foregroundStyle(StazaColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(moments) { moment in
                    collectibleRow(moment, reached: ended || now >= moment.timestampMs)
                }
                if !completions.isEmpty { flowlines(completions, now: now, ended: ended) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("rideCollection")
    }

    private func collectibleRow(_ moment: CollectibleMoment, reached: Bool) -> some View {
        Button {
            model.playMoment(at: moment.timestampMs)
            onJump()
        } label: {
            StazaCard(padding: StazaSpacing.sm + StazaSpacing.xs) {
                HStack(alignment: .top, spacing: StazaSpacing.md) {
                    IconBadge(systemImage: WorldCategory.systemImage(moment.category),
                              tint: moment.isRepeat ? StazaColor.textMuted : StazaColor.accent, size: 36)
                    VStack(alignment: .leading, spacing: StazaSpacing.xxs) {
                        Text(moment.name)
                            .font(StazaFont.headline)
                            .foregroundStyle(StazaColor.textPrimary)
                            .lineLimit(2)
                        HStack(spacing: 0) {
                            Text(LocalizedStringKey(WorldCategory.labelKey(moment.category)))
                            if let elevation = moment.elevationMeters {
                                Text(verbatim: " · \(StazaFormat.number(elevation.rounded(), locale: locale)) m")
                            }
                        }
                        .font(StazaFont.caption)
                        .foregroundStyle(StazaColor.textMuted)
                        if let description = moment.description {
                            Text(description)
                                .font(StazaFont.caption)
                                .foregroundStyle(StazaColor.textSubtle)
                                .lineLimit(3)
                        }
                    }
                    Spacer(minLength: StazaSpacing.sm)
                    VStack(alignment: .trailing, spacing: StazaSpacing.xxs) {
                        if moment.isRepeat {
                            Text("replay.moment.revisited").font(StazaFont.caption).foregroundStyle(StazaColor.textMuted)
                        } else {
                            XPValue(xp: moment.xp, font: StazaFont.metric.weight(.semibold))
                            if reached {
                                Text("replay.ride.collected").font(StazaFont.caption).foregroundStyle(StazaColor.textMuted)
                            }
                        }
                    }
                }
            }
            .opacity(reached ? 1 : 0.55)
            .animation(.easeOut(duration: 0.3), value: reached)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("replay.ride.jumpHint"))
        .accessibilityIdentifier("rideCollectible")
    }

    @ViewBuilder
    private func flowlines(_ completions: [ReplayFlowline], now: Double, ended: Bool) -> some View {
        HStack(spacing: StazaSpacing.sm) {
            Text("replay.ride.flowlines").font(StazaFont.headline).foregroundStyle(StazaColor.textPrimary)
            Text(verbatim: StazaFormat.number(Double(completions.count), locale: locale))
                .font(StazaFont.metricSmall).foregroundStyle(StazaColor.textMuted)
        }
        .padding(.top, StazaSpacing.sm)
        let shown = showAll ? completions : Array(completions.prefix(Self.flowlinesShown))
        VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, completion in
                flowlineRow(completion, completed: ended || now >= completion.completedAtTimestampMs)
            }
        }
        if completions.count > Self.flowlinesShown {
            Button {
                withAnimation(.snappy) { showAll.toggle() }
            } label: {
                Group {
                    if showAll { Text("replay.ride.showFewer") } else { Text("replay.ride.showAll \(completions.count)") }
                }
                .font(StazaFont.footnote.weight(.semibold))
                .foregroundStyle(StazaColor.accent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("rideFlowlinesMore")
        }
    }

    private func flowlineRow(_ completion: ReplayFlowline, completed: Bool) -> some View {
        let stats = [
            completion.fartlekLengthMSnapshot.map { StazaFormat.distance(meters: $0, locale: locale) },
            completion.elapsedTimeS.map { replayClock($0) },
            completion.averageSpeedMps.map { "\(StazaFormat.number($0 * 3.6, locale: locale, fractionDigits: 1)) km/h" }
        ].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: StazaSpacing.sm) {
            RoundedRectangle(cornerRadius: 2)
                .fill(completed ? StazaColor.accent : HUDStyle.flowline)
                .frame(width: 14, height: 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: StazaSpacing.xs) {
                    Text(completion.fartlekName)
                        .font(StazaFont.subheadline.weight(.semibold))
                        .foregroundStyle(StazaColor.textPrimary)
                        .lineLimit(1)
                    if completion.hiddenFound == true {
                        Text("replay.run.new").font(StazaFont.caption.weight(.semibold)).foregroundStyle(StazaColor.accent)
                    }
                }
                if !stats.isEmpty {
                    Text(verbatim: stats).font(StazaFont.metricSmall).foregroundStyle(StazaColor.textMuted)
                }
            }
            Spacer(minLength: StazaSpacing.sm)
            if let elapsed = completion.elapsedTimeS, let best = completion.previousBestElapsedTimeS {
                let verdict = ReplayFlowlineRuns.verdict(elapsedS: elapsed, previousBestS: best)
                Text(verbatim: ReplayFlowlineRuns.verdictLabel(elapsedS: elapsed, previousBestS: best))
                    .font(StazaFont.caption.weight(.semibold))
                    .foregroundStyle(verdict.kind == .best ? StazaColor.success : StazaColor.textMuted)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, StazaSpacing.sm)
        .opacity(completed ? 1 : 0.55)
        .overlay(alignment: .bottom) { Rectangle().fill(StazaColor.border).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}
