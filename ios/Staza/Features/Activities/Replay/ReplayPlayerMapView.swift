import MapLibre
import SwiftUI
import UIKit

/// The replay map (`activity-replay-map.js` `mountReplayMap`): subdued route, travelled trail (body
/// and tail), Flowlines, the Flowline run line, collectibles, and UIKit overlays (rider, moment,
/// stops, run gate) positioned with `convert` right after the camera moves each frame.
struct ReplayPlayerMapView: UIViewRepresentable {
    let styleURL: URL
    let model: ReplayModel
    var palette: MapPalette = .standard
    var reduceMotion = false
    var locale = Locale.current

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, palette: palette, reduceMotion: reduceMotion, locale: locale)
    }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: styleURL)
        map.delegate = context.coordinator
        map.automaticallyAdjustsContentInset = false
        map.isRotateEnabled = true
        map.isPitchEnabled = true
        map.compassView.isHidden = true
        map.logoView.isHidden = false
        context.coordinator.attach(to: map)
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.reduceMotion = reduceMotion
    }

    static func dismantleUIView(_ map: MLNMapView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency MLNMapViewDelegate, ReplayRendering {
        /// Camera tuning (`activity-replay-map.js`).
        enum Tuning {
            static let followPitch = 35.0
            static let focusPitch = 20.0
            static let focusZoom = 1.0
            static let smoothingSeconds = 0.35
            static let leadRoom = 0.3
            static let followMaxZoom = 15.5
            static let fitPadding: CGFloat = 48
            /// Action mode on a Flowline run: lower, more road ahead, quicker to react.
            static let actionPxPerSecond = 250.0
            static let actionPitch = 60.0
            static let actionLeadRoom = 0.4
            static let actionSmoothingSeconds = 0.2
            static let actionMaxZoom = 17.0
            /// A collectible turns gold this long (ms of ride time) after its collection.
            static let feedbackMs = 1_500.0
        }

        private let model: ReplayModel
        private let script: ReplayScript
        private let palette: MapPalette
        var reduceMotion: Bool
        private let locale: Locale
        private weak var map: MLNMapView?
        private let overlay = UIView()
        private let rider = ReplayRiderView()
        private let momentView = ReplayMomentView()
        private let runView = ReplayRunView()
        private let stopsView: ReplayStopsView

        private var body: MLNShapeSource?
        private var tail: MLNShapeSource?
        private var flowlines: MLNShapeSource?
        private var runSource: MLNShapeSource?
        private var items: MLNShapeSource?
        private var trail: ReplayTrail
        private var styleReady = false

        private var followSuspended = false
        private var smoothed: ReplayCameraState?
        private var lastBearing = 0.0
        private var lastFrameAt: CFTimeInterval?
        private var settingCamera = false
        private var zoomCorrection = 0.0
        private var overviewPadding = UIEdgeInsets(top: 48, left: 48, bottom: 48, right: 48)
        private var shownCollectibleKey: String?
        private var shownFlowlineCount = -1
        private var runShown = false
        private var lastProgress = 0.0
        private let bounds: MLNCoordinateBounds?
        private let markers: [(id: String, coordinate: ReplayCoordinate, category: String?)]

        init(model: ReplayModel, palette: MapPalette, reduceMotion: Bool, locale: Locale) {
            self.model = model
            self.script = model.script
            self.palette = palette
            self.reduceMotion = reduceMotion
            self.locale = locale
            self.stopsView = ReplayStopsView(stops: model.script.stops)
            self.trail = ReplayTrail(route: model.script.route)
            // Every collectible of the ride, plus events whose collectible is not in the snapshot.
            var markers: [(id: String, coordinate: ReplayCoordinate, category: String?)] = []
            var known = Set<String>()
            for collectible in model.script.collectibles {
                guard let latitude = collectible.latitude, let longitude = collectible.longitude, known.insert(collectible.id).inserted else { continue }
                markers.append((collectible.id, ReplayCoordinate(latitude: latitude, longitude: longitude), collectible.primaryCategory))
            }
            for event in model.script.events {
                guard let latitude = event.latitude, let longitude = event.longitude, known.insert(event.sourceId).inserted else { continue }
                markers.append((event.sourceId, ReplayCoordinate(latitude: latitude, longitude: longitude), event.collectible?.type))
            }
            self.markers = markers
            let points = model.script.route.map(\.coordinate) + markers.map(\.coordinate)
            if let first = points.first {
                var sw = first, ne = first
                for point in points {
                    sw = ReplayCoordinate(latitude: min(sw.latitude, point.latitude), longitude: min(sw.longitude, point.longitude))
                    ne = ReplayCoordinate(latitude: max(ne.latitude, point.latitude), longitude: max(ne.longitude, point.longitude))
                }
                bounds = MLNCoordinateBounds(sw: sw.clCoordinate, ne: ne.clCoordinate)
            } else {
                bounds = nil
            }
            super.init()
        }

        func attach(to map: MLNMapView) {
            self.map = map
            overlay.isUserInteractionEnabled = false
            overlay.frame = map.bounds
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            // Stops and the rider under the moment and the run gate.
            overlay.addSubview(stopsView)
            overlay.addSubview(rider)
            overlay.addSubview(runView)
            overlay.addSubview(momentView)
            rider.isHidden = true
            map.insertSubview(overlay, at: min(1, map.subviews.count))
        }

        func detach() {
            model.pause()
            if model.renderer === self { model.renderer = nil }
        }

        // MARK: Style

        func mapView(_ map: MLNMapView, didFinishLoading style: MLNStyle) {
            let route = script.route.map(\.coordinate)
            let routeSource = MLNShapeSource(identifier: "replay-route", shape: polyline(route), options: nil)
            style.addSource(routeSource)
            StazaMapLayers.addSubduedRoute(to: style, source: routeSource, id: "replay-route", palette: palette)

            let accent = palette.color(\.activityRoute)
            let bodySource = MLNShapeSource(identifier: "replay-body", shape: nil, options: nil)
            style.addSource(bodySource)
            StazaMapLayers.addRoute(to: style, source: bodySource, id: "replay-body", accent: accent, palette: palette)
            let tailSource = MLNShapeSource(identifier: "replay-tail", shape: nil, options: nil)
            style.addSource(tailSource)
            StazaMapLayers.addRoute(to: style, source: tailSource, id: "replay-tail", accent: accent, palette: palette)

            let flowlineSource = MLNShapeSource(identifier: "replay-flowlines", shape: nil, options: nil)
            style.addSource(flowlineSource)
            StazaMapLayers.addFlowlines(to: style, source: flowlineSource, id: "replay-flowlines", palette: palette)

            let run = MLNShapeSource(identifier: "replay-run", shape: nil, options: nil)
            style.addSource(run)
            addRunLayers(to: style, source: run)

            let itemSource = MLNShapeSource(identifier: "replay-items", shape: nil, options: nil)
            style.addSource(itemSource)
            CollectibleMapIcons.register(on: style)
            let circle = MLNCircleStyleLayer(identifier: "replay-items-circle", source: itemSource)
            circle.predicate = NSPredicate(format: "icon == ''")
            circle.circleRadius = CollectibleMapIcons.circleRadius
            circle.circleColor = NSExpression(format: "TERNARY(collected == YES, %@, %@)", palette.color(\.collectibleVisited), palette.color(\.collectibleUnvisited))
            circle.circleStrokeColor = NSExpression(format: "TERNARY(collected == YES, %@, %@)", palette.color(\.casing), palette.color(\.collectibleUnvisitedRing))
            circle.circleStrokeWidth = CollectibleMapIcons.zoomStops([9: 1, 12: 1.4, 15: 1.8, 17: 2])
            style.addLayer(circle)
            let icons = MLNSymbolStyleLayer(identifier: "replay-items-icon", source: itemSource)
            icons.predicate = NSPredicate(format: "icon != ''")
            icons.iconImageName = NSExpression(forKeyPath: "icon")
            icons.iconScale = CollectibleMapIcons.iconScale
            icons.iconAllowsOverlap = NSExpression(forConstantValue: true)
            icons.iconIgnoresPlacement = NSExpression(forConstantValue: true)
            style.addLayer(icons)

            body = bodySource
            tail = tailSource
            flowlines = flowlineSource
            runSource = run
            items = itemSource
            trail.reset()
            shownCollectibleKey = nil
            shownFlowlineCount = -1
            styleReady = true
            fitOverview(animated: false)
            model.renderer = self
        }

        /// The run being ridden: the whole Flowline dashed ahead, the ridden part solid gold.
        private func addRunLayers(to style: MLNStyle, source: MLNSource) {
            let track = StazaMapLayers.line(id: "replay-run-track", source: source, color: ReplayOverlayColor.flowTeal, opacity: 1,
                                            width: CollectibleMapIcons.zoomStops([10: 2.5, 16: 6]))
            track.predicate = NSPredicate(format: "part == 'track'")
            track.lineDashPattern = NSExpression(forConstantValue: [1.2, 1.4])
            track.lineOpacity = NSExpression(forKeyPath: "opacity")
            style.addLayer(track)
            let casing = StazaMapLayers.line(id: "replay-run-casing", source: source, color: ReplayOverlayColor.ink, opacity: 1,
                                             width: CollectibleMapIcons.zoomStops([10: 6, 16: 12]))
            casing.predicate = NSPredicate(format: "part == 'ridden'")
            casing.lineOpacity = NSExpression(format: "0.6 * opacity")
            style.addLayer(casing)
            let ridden = StazaMapLayers.line(id: "replay-run-ridden", source: source, color: palette.color(\.flowlineCompleted), opacity: 1,
                                             width: CollectibleMapIcons.zoomStops([10: 3.5, 16: 8]))
            ridden.predicate = NSPredicate(format: "part == 'ridden'")
            ridden.lineOpacity = NSExpression(forKeyPath: "opacity")
            style.addLayer(ridden)
        }

        // MARK: Gestures

        func mapView(_ map: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            let gestures: MLNCameraChangeReason = [.gesturePan, .gesturePinch, .gestureRotate, .gestureZoomIn, .gestureZoomOut,
                                                   .gestureOneFingerZoom, .gestureTilt]
            // Moving the map yourself stops following until the next replay.
            if !settingCamera && !reason.intersection(gestures).isEmpty {
                followSuspended = true
                if model.isPlaying && !model.followSuspended { model.followSuspended = true }
            }
        }

        func mapViewRegionIsChanging(_ map: MLNMapView) {
            if !settingCamera { placeOverlays() }
        }

        // MARK: ReplayRendering

        func resetCamera(resumeFollowing: Bool) {
            if resumeFollowing { followSuspended = false }
            smoothed = nil
            lastFrameAt = nil
        }

        func showOverview(bottomInset: CGFloat, animated: Bool) {
            overviewPadding = UIEdgeInsets(top: Tuning.fitPadding, left: Tuning.fitPadding,
                                           bottom: max(Tuning.fitPadding, bottomInset + 16), right: Tuning.fitPadding)
            fitOverview(animated: animated)
        }

        func setDockHeight(_ height: CGFloat) {
            guard let map else { return }
            let margin = CGPoint(x: 8, y: height + 8)
            map.logoViewMargins = margin
            map.attributionButtonMargins = margin
        }

        private func fitOverview(animated: Bool) {
            guard let map, let bounds else { return }
            settingCamera = true
            let camera = flatFit(map, bounds: bounds)
            // The fitted camera centres the route in the padded area only when set with the same padding.
            map.setCamera(camera, withDuration: animated ? 0.36 : 0, animationTimingFunction: nil,
                          edgePadding: overviewPadding, completionHandler: nil)
            settingCamera = false
            placeOverlays()
        }

        /// The camera that fits the route seen flat and facing north. MapLibre fits for the map's
        /// current pitch and heading, so while the follow camera is tilted the fit comes out far too
        /// close (the replay skipped to its end, or the map was moved by hand). Fit on a flat view,
        /// then put the current view back before anything is drawn.
        private func flatFit(_ map: MLNMapView, bounds: MLNCoordinateBounds) -> MLNMapCamera {
            let current = map.camera
            if current.pitch != 0 || current.heading != 0 {
                let flat = MLNMapCamera(lookingAtCenter: current.centerCoordinate, altitude: current.altitude, pitch: 0, heading: 0)
                map.setCamera(flat, animated: false)
            }
            let fit = map.cameraThatFitsCoordinateBounds(bounds, edgePadding: overviewPadding)
            fit.pitch = 0
            fit.heading = 0
            if current.pitch != 0 || current.heading != 0 { map.setCamera(current, animated: false) }
            return fit
        }

        private func overviewCamera(_ map: MLNMapView) -> ReplayCameraState? {
            guard let bounds, map.bounds.width > 0 else { return nil }
            let fit = map.cameraThatFitsCoordinateBounds(bounds, edgePadding: overviewPadding)
            let zoom = MLNZoomLevelForAltitude(fit.altitude, 0, fit.centerCoordinate.latitude, map.bounds.size)
            return ReplayCameraState(center: ReplayCoordinate(latitude: fit.centerCoordinate.latitude, longitude: fit.centerCoordinate.longitude),
                                     zoom: min(15, zoom), bearing: 0, pitch: 0)
        }

        func render(progress: Double, moveCamera: Bool) {
            guard styleReady, let map else { return }
            lastProgress = progress
            let timestamp = script.pacing.timestampAt(progress)
            let runFrame = script.runFrame(progress: progress, timestampMs: timestamp, reduceMotion: reduceMotion)
            if moveCamera && progress < 1 { self.moveCamera(map, progress: progress, timestamp: timestamp, runFrame: runFrame) }

            // The trail: the long body only every few hundred points, the short tail every frame.
            let head = ReplayRoute.smoothedRider(script.route, timestamp)
            let update = trail.update(timestamp, head: head)
            if let bodyPoints = update.body { body?.shape = polyline(bodyPoints) }
            tail?.shape = polyline(update.tail)

            // Collectibles and Flowlines change a few times per ride: only send them when they do.
            let collected = Set(script.events.compactMap { event -> String? in
                guard let at = event.activityTimestamp, timestamp >= at + Tuning.feedbackMs else { return nil }
                return event.sourceId
            })
            let key = markers.map { collected.contains($0.id) ? "1" : "0" }.joined()
            if key != shownCollectibleKey {
                shownCollectibleKey = key
                items?.shape = MLNShapeCollectionFeature(shapes: markers.map { marker in
                    let feature = MLNPointFeature()
                    feature.coordinate = marker.coordinate.clCoordinate
                    let isCollected = collected.contains(marker.id)
                    feature.attributes = ["icon": CollectibleMapIcons.imageName(category: marker.category, found: isCollected) ?? "",
                                          "collected": isCollected]
                    return feature
                })
            }
            let done = script.completions.filter { $0.completedAtTimestampMs <= timestamp && ($0.fartlekGeometry?.coordinates.count ?? 0) >= 2 }
            if done.count != shownFlowlineCount {
                shownFlowlineCount = done.count
                flowlines?.shape = MLNShapeCollectionFeature(shapes: done.map { completion in
                    let coordinates = (completion.fartlekGeometry?.coordinates ?? []).map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
                    let line = MLNPolylineFeature(coordinates: coordinates, count: UInt(coordinates.count))
                    line.attributes = ["completed": true]
                    return line
                })
            }
            // The run line changes every frame while a run is on, and not at all between runs.
            if runFrame != nil || runShown { runSource?.shape = runShape(runFrame) }
            runShown = runFrame != nil

            currentRunFrame = runFrame
            currentHead = head
            currentTimestamp = timestamp
            placeOverlays()
        }

        private var currentRunFrame: ReplayScript.RunFrame?
        private var currentHead: ReplayCoordinate?
        private var currentTimestamp = 0.0

        /// Puts every overlay at its screen point for the current camera.
        private func placeOverlays() {
            guard let map else { return }
            let project = { (coordinate: ReplayCoordinate) in map.convert(coordinate.clCoordinate, toPointTo: self.overlay) }
            let width = overlay.bounds.width
            if let head = currentHead {
                rider.isHidden = false
                rider.center = project(head)
            } else {
                rider.isHidden = true
            }
            let secondsFrom = script.secondsFrom(progress: lastProgress)
            let ended = lastProgress >= 1
            let moment = ended ? nil : ReplayMoments.active(script.moments, secondsFrom: secondsFrom)
            momentView.update(moment, at: moment.map { project($0.moment.coordinate) } ?? .zero, reduceMotion: reduceMotion,
                              containerWidth: width, locale: locale)
            let beat = ended ? nil : ReplayStops.activeBeat(script.stops, timestampMs: currentTimestamp, secondsFrom: secondsFrom)
            stopsView.update(timestampMs: currentTimestamp, beat: beat, project: project, containerWidth: width)
            runView.update(ended ? nil : currentRunFrame, project: project, locale: locale, reduceMotion: reduceMotion)
        }

        // MARK: Camera

        private func moveCamera(_ map: MLNMapView, progress: Double, timestamp: Double, runFrame: ReplayScript.RunFrame?) {
            guard !followSuspended, let overview = overviewCamera(map) else { return }
            let pacing = script.pacing, rate = ReplayClock.playbackRate, route = script.route
            let playSeconds = progress * pacing.durationSeconds / rate
            let blend = ReplayCamera.introOutroBlend(playSeconds: playSeconds, durationSeconds: pacing.durationSeconds / rate)
            // Activity time per wall second right now; capped at the ordinary rate, since inside a
            // folded stop time races and the camera should not react.
            let activityMsPerSecond = min(pacing.activityMsPerSecondAt(progress), pacing.baseActivityMsPerSecond) * rate
            let ahead = ReplayRoute.position(route, timestamp + activityMsPerSecond)
            let behind = ReplayRoute.position(route, timestamp - activityMsPerSecond)
            let span = ReplayMath.distanceMeters(behind, ahead)
            let action = runFrame?.action ?? 0
            var follow = ReplayCamera.follow(route, at: timestamp, .init(
                centerWindowMs: activityMsPerSecond * 0.4,
                headingWindowMs: activityMsPerSecond * 1.5,
                metresPerPlaySecond: max(15, span / 2),
                pxPerSecond: 110 + (Tuning.actionPxPerSecond - 110) * action,
                maxZoom: Tuning.followMaxZoom + (Tuning.actionMaxZoom - Tuning.followMaxZoom) * action,
                headingRange: ReplayStops.ridingRange(script.stops, at: timestamp)
            ))
            // Standing still, or in a stop where GPS jitter fakes a heading: keep facing the same way.
            if span < 30 || ReplayStops.stop(script.stops, at: timestamp) != nil { follow.bearing = lastBearing }
            lastBearing = follow.bearing
            let focus = pacing.focusAt(timestamp)
            var target = follow
            target.zoom = follow.zoom + Tuning.focusZoom * focus
            target.pitch = Tuning.followPitch + Tuning.focusPitch * focus
            // Action mode on a Flowline: chase-cam, heading from the segment instead of GPS.
            if action > 0, let runFrame {
                var chase = target
                chase.bearing = ReplayFlowlineRuns.bearingAlongLine(runFrame.active.run.coordinates, runFrame.stats.fraction) ?? target.bearing
                chase.zoom = follow.zoom
                chase.pitch = Tuning.actionPitch
                let center = target.center
                target = ReplayCamera.mix(target, chase, action)
                target.center = center
                lastBearing = target.bearing
            }
            // Smooth zoom and bearing over a fraction of a second so speed changes never jolt the camera.
            let now = CACurrentMediaTime()
            let dt = lastFrameAt.map { min(1, now - $0) } ?? 1
            lastFrameAt = now
            let smoothing = Tuning.smoothingSeconds + (Tuning.actionSmoothingSeconds - Tuning.smoothingSeconds) * action
            var next = smoothed.map { ReplayCamera.mix($0, target, 1 - exp(-dt / smoothing)) } ?? target
            next.center = target.center
            smoothed = next
            let camera = ReplayCamera.mix(overview, next, blend)
            // Lead room: the rider sits in the lower third while following, so the road ahead shows.
            let leadRoom = (Double(map.bounds.height) * (Tuning.leadRoom + (Tuning.actionLeadRoom - Tuning.leadRoom) * action) * blend).rounded()
            apply(camera, topPadding: CGFloat(leadRoom), to: map)
        }

        private func apply(_ camera: ReplayCameraState, topPadding: CGFloat, to map: MLNMapView) {
            let size = map.bounds.size
            guard size.width > 0, size.height > 0 else { return }
            let pitch = CGFloat(camera.pitch)
            let zoom = camera.zoom - zoomCorrection
            let altitude = MLNAltitudeForZoomLevel(zoom, pitch, camera.center.latitude, size)
            let mapCamera = MLNMapCamera(lookingAtCenter: camera.center.clCoordinate, altitude: altitude, pitch: pitch, heading: ReplayCamera.compassHeading(camera.bearing))
            settingCamera = true
            map.setCamera(mapCamera, withDuration: 0, animationTimingFunction: nil,
                          edgePadding: UIEdgeInsets(top: topPadding, left: 0, bottom: 0, right: 0), completionHandler: nil)
            settingCamera = false
            // MapLibre converts altitude back to zoom with its own viewport; learn any offset so the
            // zoom (and with it the on-screen speed) is what the follow camera asked for.
            let error = map.zoomLevel - camera.zoom
            if abs(error) > 0.005 && map.zoomLevel > map.minimumZoomLevel + 0.01 && map.zoomLevel < map.maximumZoomLevel - 0.01 {
                zoomCorrection = ReplayMath.clamp(zoomCorrection + error, -2, 2)
            }
        }

        // MARK: Shapes

        private func polyline(_ coordinates: [ReplayCoordinate]) -> MLNShape? {
            guard coordinates.count >= 2 else { return nil }
            let points = coordinates.map(\.clCoordinate)
            return MLNPolyline(coordinates: points, count: UInt(points.count))
        }

        private func runShape(_ frame: ReplayScript.RunFrame?) -> MLNShape? {
            guard let frame, frame.presence > 0.001 else { return nil }
            let run = frame.active.run
            var features: [MLNShape] = []
            let line = { (part: String, coordinates: [ReplayCoordinate], opacity: Double) -> MLNPolylineFeature in
                let points = coordinates.map(\.clCoordinate)
                let feature = MLNPolylineFeature(coordinates: points, count: UInt(points.count))
                feature.attributes = ["part": part, "opacity": opacity]
                return feature
            }
            if run.coordinates.count >= 2 { features.append(line("track", run.coordinates, frame.presence * 0.9)) }
            let ridden = ReplayFlowlineRuns.lineUpTo(run.coordinates, frame.stats.fraction)
            if ridden.count >= 2 { features.append(line("ridden", ridden, frame.presence)) }
            return MLNShapeCollectionFeature(shapes: features)
        }
    }
}

extension ReplayCoordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
