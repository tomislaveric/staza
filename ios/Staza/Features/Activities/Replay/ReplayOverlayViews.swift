import UIKit

/// Colours of the replay overlays (`app-shell.css` `.replay-*`).
enum ReplayOverlayColor {
    static let ink = UIColor(hex: "#0b0c0f")!
    static let gold = UIColor(hex: "#e8b80a")!
    static let teal = UIColor(hex: "#7fbad0")!
    /// Flowline track and gate.
    static let flowTeal = UIColor(hex: "#9fd3e4")!
    static let revisit = UIColor(hex: "#c9b46a")!
    static let muted = UIColor(hex: "#9aa0aa")!
    static let text = UIColor(hex: "#ede9e2")!
    static let panel = UIColor(hex: "#0b0c0f")!.withAlphaComponent(0.88)
    static let border = UIColor(hex: "#3c3f48")!
}

/// A rounded dark label box ("Col du Pigeonnier · 432 m", "Break · 38 min").
final class ReplayLabelBox: UIView {
    /// The condensed metric voice (`StazaFont.metricSmall`) for the number after the title, scaled
    /// with Dynamic Type but capped at the title's 16 pt so the map label stays one line.
    static let metricFont: UIFont = {
        let base = UIFont.systemFont(ofSize: 12, weight: .medium, width: .condensed)
        let descriptor = base.fontDescriptor.addingAttributes([
            .featureSettings: [[UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                                UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector]],
        ])
        return UIFontMetrics(forTextStyle: .caption1)
            .scaledFont(for: UIFont(descriptor: descriptor, size: 12), maximumPointSize: 16)
    }()

    let title = UILabel()
    let meta = UILabel()
    let detail = UILabel()
    private let stack = UIStackView()
    private let row = UIStackView()

    init(borderColor: UIColor = ReplayOverlayColor.border) {
        super.init(frame: .zero)
        backgroundColor = ReplayOverlayColor.panel
        layer.cornerRadius = 6
        layer.borderWidth = 1
        layer.borderColor = borderColor.cgColor
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.textColor = ReplayOverlayColor.text
        meta.font = ReplayLabelBox.metricFont
        meta.adjustsFontForContentSizeCategory = true
        meta.textColor = ReplayOverlayColor.muted
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = ReplayOverlayColor.text.withAlphaComponent(0.82)
        detail.numberOfLines = 2
        detail.preferredMaxLayoutWidth = 220
        row.axis = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 0
        row.addArrangedSubview(title)
        row.addArrangedSubview(meta)
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.addArrangedSubview(row)
        stack.addArrangedSubview(detail)
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            detail.widthAnchor.constraint(lessThanOrEqualToConstant: 220)
        ])
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Lays out at its natural size.
    func fit() {
        let size = systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        bounds = CGRect(origin: .zero, size: size)
    }
}

/// The rider: a white dot with a gold ring on a soft halo (`.replay-rider`).
final class ReplayRiderView: UIView {
    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
        isUserInteractionEnabled = false
        let halo = CALayer()
        halo.frame = bounds
        halo.cornerRadius = 15
        halo.backgroundColor = ReplayOverlayColor.gold.withAlphaComponent(0.18).cgColor
        layer.addSublayer(halo)
        let dot = CALayer()
        dot.frame = CGRect(x: 9, y: 9, width: 12, height: 12)
        dot.cornerRadius = 6
        dot.backgroundColor = UIColor(hex: "#f5f7fa")!.cgColor
        dot.borderColor = ReplayOverlayColor.gold.cgColor
        dot.borderWidth = 2
        dot.shadowColor = UIColor.black.cgColor
        dot.shadowOpacity = 0.45
        dot.shadowRadius = 2
        dot.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(dot)
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// A disc with an SF Symbol, used for the moment medallion and the stop markers.
final class ReplayMedallion: UIView {
    let icon = UIImageView()

    init(size: CGFloat, symbolSize: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        isUserInteractionEnabled = false
        backgroundColor = ReplayOverlayColor.ink
        layer.cornerRadius = size / 2
        layer.borderWidth = 1.5
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
        icon.frame = bounds.insetBy(dx: (size - symbolSize - 4) / 2, dy: (size - symbolSize - 4) / 2)
        addSubview(icon)
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(symbol: String, color: UIColor) {
        icon.image = UIImage(systemName: symbol)
        icon.tintColor = color
        layer.borderColor = color.cgColor
    }
}

/// The collectible moment (`replay-moment-overlay.js`): ring, medallion, label with the place card
/// line, and the rising "+100 XP".
final class ReplayMomentView: UIView {
    private let ring = CALayer()
    private let medallion = ReplayMedallion(size: 28, symbolSize: 14)
    private let label = ReplayLabelBox()
    private let xp = UILabel()
    private var shownId: String?
    private var shownCollected: Bool?
    private var accent = ReplayOverlayColor.teal
    private var labelOffset: CGFloat = 0
    private var isRevisit = false

    override init(frame: CGRect) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        ring.bounds = CGRect(x: 0, y: 0, width: 28, height: 28)
        ring.cornerRadius = 14
        ring.borderWidth = 2
        ring.shadowOpacity = 1
        ring.shadowRadius = 6
        ring.shadowOffset = .zero
        layer.addSublayer(ring)
        medallion.layer.shadowColor = UIColor.black.cgColor
        medallion.layer.shadowOpacity = 0.55
        medallion.layer.shadowRadius = 5
        medallion.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(medallion)
        addSubview(label)
        xp.font = .systemFont(ofSize: 22, weight: .bold)
        xp.layer.shadowColor = UIColor.black.cgColor
        xp.layer.shadowOpacity = 0.8
        xp.layer.shadowRadius = 3
        xp.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(xp)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    /// `point` is the collectible on screen, in the superview's coordinates.
    func update(_ active: ReplayMoments.Active?, at point: CGPoint, reduceMotion: Bool, containerWidth: CGFloat, locale: Locale) {
        guard let active else {
            isHidden = true
            shownId = nil
            return
        }
        let moment = active.moment
        let visuals = ReplayMoments.visuals(seconds: active.seconds, reduceMotion: reduceMotion)
        if shownId != moment.id {
            shownId = moment.id
            shownCollected = nil
            isRevisit = moment.isRepeat
            label.title.text = moment.name
            let full = ReplayMoments.label(moment.name, elevationMeters: moment.elevationMeters) { StazaFormat.number($0, locale: locale) }
            label.meta.text = full == moment.name ? "" : String(full.dropFirst(moment.name.count))
            label.detail.text = moment.description
            xp.text = moment.isRepeat
                ? String(localized: "replay.moment.revisited").uppercased()
                : String(localized: "replay.xp \(StazaFormat.number(moment.xp, locale: locale))")
            xp.font = moment.isRepeat ? .systemFont(ofSize: 15, weight: .bold) : .systemFont(ofSize: 22, weight: .bold)
        }
        if shownCollected != visuals.collected {
            shownCollected = visuals.collected
            accent = !visuals.collected ? ReplayOverlayColor.teal : isRevisit ? ReplayOverlayColor.revisit : ReplayOverlayColor.gold
            medallion.set(symbol: WorldCategory.systemImage(moment.category), color: accent)
            ring.borderColor = accent.cgColor
            ring.shadowColor = accent.cgColor
            xp.textColor = accent
        }
        let showDescription = moment.description != nil && visuals.descriptionOpacity > 0.001
        label.detail.isHidden = !showDescription
        label.detail.alpha = visuals.descriptionOpacity
        label.fit()

        isHidden = visuals.presence <= 0.001
        alpha = visuals.presence
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        center = point
        bounds = .zero
        medallion.center = .zero
        medallion.transform = CGAffineTransform(scaleX: visuals.iconScale, y: visuals.iconScale)
        ring.position = .zero
        ring.transform = CATransform3DMakeScale(visuals.iconScale * visuals.ringScale, visuals.iconScale * visuals.ringScale, 1)
        ring.opacity = Float(visuals.ringOpacity)
        CATransaction.commit()
        label.alpha = visuals.labelOpacity
        labelOffset = 14 * visuals.iconScale + 8
        // The label goes right, else left, else below the medallion: never off the map.
        let width = label.bounds.width, height = label.bounds.height, margin: CGFloat = 8
        if point.x + labelOffset + width <= containerWidth - margin {
            label.frame.origin = CGPoint(x: labelOffset, y: -height / 2)
        } else if point.x - labelOffset - width >= margin {
            label.frame.origin = CGPoint(x: -labelOffset - width, y: -height / 2)
        } else {
            let left = max(margin - point.x, min(-width / 2, containerWidth - margin - point.x - width))
            label.frame.origin = CGPoint(x: left, y: labelOffset - 4)
        }
        xp.sizeToFit()
        xp.alpha = visuals.xpOpacity
        xp.center = CGPoint(x: 0, y: -(14 * visuals.iconScale + 6 + 34 * visuals.xpRise) - xp.bounds.height / 2)
    }
}

/// Stops on the map (`replay-stop-overlay.js`): the beat while stopped (medallion, a ring that
/// fills like a clock, "Break · 38 min"), and a small marker that stays afterwards.
final class ReplayStopsView: UIView {
    private var markers: [(stop: ReplayStop, view: ReplayMedallion)] = []
    private let beat = UIView()
    private let clockTrack = CAShapeLayer()
    private let clock = CAShapeLayer()
    private let medallion = ReplayMedallion(size: 38, symbolSize: 18)
    private let label = ReplayLabelBox()
    private var shownStop: ReplayStop?

    init(stops: [ReplayStop]) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for stop in stops where stop.kind != .short {
            let marker = ReplayMedallion(size: 22, symbolSize: 11)
            marker.layer.borderWidth = 1
            marker.set(symbol: Self.symbol(stop.kind), color: ReplayOverlayColor.muted)
            marker.layer.borderColor = UIColor(hex: "#4a4f59")!.cgColor
            marker.isHidden = true
            addSubview(marker)
            markers.append((stop, marker))
        }
        let path = UIBezierPath(arcCenter: .zero, radius: 23, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        for (shape, alpha) in [(clockTrack, 0.18), (clock, 1.0)] {
            shape.path = path
            shape.fillColor = nil
            shape.lineWidth = 4
            shape.strokeColor = UIColor(hex: "#c8ccd3")!.withAlphaComponent(alpha).cgColor
            beat.layer.addSublayer(shape)
        }
        medallion.set(symbol: "cup.and.saucer.fill", color: ReplayOverlayColor.muted)
        medallion.icon.tintColor = ReplayOverlayColor.text
        beat.addSubview(medallion)
        medallion.center = .zero
        beat.addSubview(label)
        beat.isHidden = true
        addSubview(beat)
    }

    required init?(coder: NSCoder) { fatalError() }

    static func symbol(_ kind: ReplayStop.Kind) -> String { kind == .break ? "cup.and.saucer.fill" : "pause.fill" }

    func update(timestampMs: Double, beat state: ReplayStops.Beat?, project: (ReplayCoordinate) -> CGPoint, containerWidth: CGFloat) {
        for (stop, view) in markers {
            let visible = timestampMs > stop.endMs && stop != state?.stop
            view.isHidden = !visible
            if visible { view.center = project(stop.coordinate) }
        }
        guard let state, state.presence > 0.001 else {
            beat.isHidden = true
            shownStop = nil
            return
        }
        if shownStop != state.stop {
            shownStop = state.stop
            medallion.icon.image = UIImage(systemName: Self.symbol(state.stop.kind))
            label.title.text = state.stop.kind == .break ? String(localized: "replay.stop.break") : String(localized: "replay.stop.stop")
            label.meta.text = " · \(ReplayStops.durationLabel(state.stop.durationMs))"
            label.detail.isHidden = true
            label.fit()
        }
        let point = project(state.stop.coordinate)
        beat.isHidden = false
        beat.alpha = state.presence
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        beat.center = point
        clock.strokeEnd = state.fill
        CATransaction.commit()
        let width = label.bounds.width, offset: CGFloat = 30, margin: CGFloat = 8
        label.frame.origin = point.x + offset + width <= containerWidth - margin
            ? CGPoint(x: offset, y: -label.bounds.height / 2)
            : CGPoint(x: -offset - width, y: -label.bounds.height / 2)
    }
}

/// The Flowline run on the map (`replay-flowline-overlay.js`): start gate with name and length
/// ("GO" as the rider crosses it), a chequered finish bar, and the ghost of the previous best.
final class ReplayRunView: UIView {
    private let gate = UIView()
    private let gateBar = UIView()
    private let gateLabel = ReplayLabelBox(borderColor: ReplayOverlayColor.flowTeal.withAlphaComponent(0.35))
    private let finish = UIView()
    private let finishBar = UIView()
    private let ghost = UIView()
    private var shownId: String?
    private var shownGo: Bool?
    private var shownPassed: Bool?
    private var wasDone = false

    override init(frame: CGRect) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        gateBar.bounds = CGRect(x: 0, y: 0, width: 28, height: 4)
        gateBar.layer.cornerRadius = 2
        gateBar.layer.shadowRadius = 5
        gateBar.layer.shadowOpacity = 0.6
        gateBar.layer.shadowOffset = .zero
        gate.addSubview(gateBar)
        gate.addSubview(gateLabel)
        addSubview(gate)

        finishBar.bounds = CGRect(x: 0, y: 0, width: 28, height: 4)
        finishBar.layer.cornerRadius = 2
        finishBar.clipsToBounds = true
        for i in 0..<4 {
            let square = UIView(frame: CGRect(x: CGFloat(i) * 8, y: 0, width: 4, height: 4))
            square.backgroundColor = ReplayOverlayColor.text
            finishBar.addSubview(square)
            let dark = UIView(frame: CGRect(x: CGFloat(i) * 8 + 4, y: 0, width: 4, height: 4))
            dark.backgroundColor = ReplayOverlayColor.ink
            finishBar.addSubview(dark)
        }
        finish.addSubview(finishBar)
        addSubview(finish)

        ghost.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        ghost.layer.cornerRadius = 6
        ghost.layer.borderWidth = 2
        ghost.layer.borderColor = ReplayOverlayColor.text.withAlphaComponent(0.75).cgColor
        addSubview(ghost)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ frame: ReplayScript.RunFrame?, project: (ReplayCoordinate) -> CGPoint, locale: Locale, reduceMotion: Bool) {
        guard let frame, frame.presence > 0.001, let start = frame.active.run.coordinates.first,
              let end = frame.active.run.coordinates.last else {
            isHidden = true
            shownId = nil
            shownPassed = nil
            return
        }
        let run = frame.active.run, active = frame.active, stats = frame.stats
        isHidden = false
        alpha = frame.presence
        let go = active.phase == .run && active.sinceStart < 0.9
        if shownId != run.id || shownGo != go {
            shownId = run.id
            shownGo = go
            gateLabel.title.text = go ? String(localized: "replay.run.go") : run.name
            gateLabel.title.font = go ? .systemFont(ofSize: 20, weight: .bold) : .systemFont(ofSize: 16, weight: .semibold)
            gateLabel.title.textColor = go ? ReplayOverlayColor.gold : ReplayOverlayColor.text
            gateLabel.meta.text = go ? "" : "  \(StazaFormat.number(run.lengthMeters / 1000, locale: locale, fractionDigits: 1)) km"
            gateLabel.layer.borderColor = (go ? ReplayOverlayColor.gold : ReplayOverlayColor.flowTeal.withAlphaComponent(0.35)).cgColor
            gateLabel.detail.isHidden = true
            gateLabel.fit()
            let barColor = go ? ReplayOverlayColor.gold : ReplayOverlayColor.flowTeal
            gateBar.backgroundColor = barColor
            gateBar.layer.shadowColor = barColor.cgColor
        }
        let passed = active.phase != .approach && !go
        if shownPassed != passed {
            shownPassed = passed
            UIView.animate(withDuration: reduceMotion ? 0 : 0.3) {
                self.gateLabel.alpha = passed ? 0 : 1
                self.gateBar.alpha = passed ? 0 : 1
            }
        }
        gate.center = project(start)
        gateBar.center = .zero
        gateLabel.center = CGPoint(x: 0, y: -12 - gateLabel.bounds.height / 2)

        finish.center = project(end)
        finishBar.center = .zero
        let done = active.phase == .result
        let near = active.phase == .run && stats.fraction > 0.75
        finishBar.alpha = near || done ? 1 : 0.55
        if done && !wasDone && !reduceMotion {
            // The finish flashes once.
            finishBar.transform = CGAffineTransform(scaleX: 1.8, y: 1.8)
            UIView.animate(withDuration: 0.7, delay: 0, options: [.curveEaseOut]) { self.finishBar.transform = .identity }
        }
        wasDone = done

        if let ghostFraction = stats.ghostFraction, active.phase != .approach,
           let position = ReplayFlowlineRuns.pointAlongLine(run.coordinates, ghostFraction) {
            ghost.isHidden = false
            ghost.center = project(position)
        } else {
            ghost.isHidden = true
        }
    }
}
