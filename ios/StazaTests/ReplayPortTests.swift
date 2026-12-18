import XCTest
@testable import Staza

// Ports of `public/replay-*.test.js`: same inputs, same expected numbers.

private func point(lat: Double, lon: Double, t: Double, elevation: Double? = nil) -> ReplayTrackPoint {
    ReplayTrackPoint(latitude: lat, longitude: lon, timestampMs: t, elevationM: elevation)
}

private func coordinate(_ lon: Double, _ lat: Double) -> ReplayCoordinate { ReplayCoordinate(latitude: lat, longitude: lon) }

final class ReplayPacingTests: XCTestCase {
    private let startedAt = 0.0
    private let endedAt = 3_600_000.0 // one hour

    func testPlaysLinearlyWithoutEvents() {
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20)
        XCTAssertEqual(pacing.durationSeconds, 20)
        XCTAssertEqual(pacing.timestampAt(0), startedAt)
        XCTAssertEqual(pacing.timestampAt(1), endedAt)
        XCTAssertEqual(pacing.timestampAt(0.5), endedAt / 2, accuracy: 500)
    }

    func testAddsHoldTimeAndSlowsAroundEvent() {
        let eventAt = endedAt / 2
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20, focus: [.init(timestampMs: eventAt, holdSeconds: 2)])
        XCTAssertEqual(pacing.durationSeconds, 22, accuracy: 0.000005)
        let step = 0.01
        let near = pacing.timestampAt(pacing.progressAt(eventAt) + step) - pacing.timestampAt(pacing.progressAt(eventAt))
        let far = pacing.timestampAt(0.05 + step) - pacing.timestampAt(0.05)
        XCTAssertLessThan(near, far / 3)
        XCTAssertEqual(pacing.focusAt(eventAt), 1, accuracy: 0.05)
        XCTAssertLessThan(pacing.focusAt(endedAt * 0.1), 0.05)
    }

    func testCapsTotalLength() {
        let focus = (0..<30).map { ReplayPacing.Focus(timestampMs: (Double($0) + 0.5) * 120_000, holdSeconds: 2) }
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20, focus: focus, maxSeconds: 40)
        XCTAssertEqual(pacing.durationSeconds, 40)
        XCTAssertEqual(pacing.timestampAt(1), endedAt)
    }

    func testStretchGetsItsPlaybackTimeAndShrinksUnderCap() {
        let stretches = [ReplayPacing.Stretch(startMs: 1_800_000, endMs: 1_980_000, playSeconds: 5)]
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20, stretches: stretches)
        XCTAssertEqual(pacing.durationSeconds, 24, accuracy: 0.05)
        let played = (pacing.progressAt(1_980_000) - pacing.progressAt(1_800_000)) * pacing.durationSeconds
        XCTAssertEqual(played, 5, accuracy: 0.05)
        XCTAssertEqual(pacing.focusAt(1_890_000), 0)

        let capped = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20, stretches: stretches, maxSeconds: 22)
        XCTAssertEqual(capped.durationSeconds, 22)
        let cappedPlayed = (capped.progressAt(1_980_000) - capped.progressAt(1_800_000)) * capped.durationSeconds
        XCTAssertEqual(cappedPlayed, 3, accuracy: 0.05)
    }

    func testEasesBackUpAfterStretch() {
        let stretches = [ReplayPacing.Stretch(startMs: 1_800_000, endMs: 1_980_000, playSeconds: 5, easeOutMs: 180_000)]
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20, stretches: stretches)
        let rateAt = { (t: Double) in pacing.activityMsPerSecondAt(pacing.progressAt(t)) }
        let inside = rateAt(1_950_000), base = rateAt(3_000_000)
        let steps = [1_990_000.0, 2_040_000, 2_090_000, 2_140_000].map(rateAt)
        XCTAssertLessThan(steps[0], base * 0.5)
        for i in 1..<steps.count { XCTAssertGreaterThan(steps[i], steps[i - 1]) }
        XCTAssertGreaterThan(steps.last!, inside)
        XCTAssertEqual(rateAt(2_200_000), base, accuracy: 50) // toBeCloseTo(base, -2)
    }

    func testHoldOnShortStretch() {
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20,
                                  stretches: [.init(startMs: 1_800_000, endMs: 1_836_000, holdSeconds: 1)])
        XCTAssertEqual(pacing.durationSeconds, 21, accuracy: 0.05)
        let played = (pacing.progressAt(1_836_000) - pacing.progressAt(1_800_000)) * pacing.durationSeconds
        XCTAssertEqual(played, 1.2, accuracy: 0.05)
    }

    func testFoldsStop() {
        let stop = ReplayPacing.Fold(startMs: 900_000, endMs: 2_700_000, holdSeconds: 1)
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20, stops: [stop])
        XCTAssertEqual(pacing.durationSeconds, 11, accuracy: 0.05)
        let stopSeconds = (pacing.progressAt(stop.endMs) - pacing.progressAt(stop.startMs)) * pacing.durationSeconds
        XCTAssertEqual(stopSeconds, 1, accuracy: 0.05)
        XCTAssertEqual(pacing.timestampAt(1), endedAt)
        XCTAssertEqual(pacing.baseActivityMsPerSecond, endedAt / 20)
    }

    func testNeverStretchesShortStop() {
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 20, stops: [.init(startMs: 0, endMs: 60_000, holdSeconds: 5)])
        XCTAssertEqual(pacing.durationSeconds, 20, accuracy: 0.05)
    }

    func testIsMonotonic() {
        let pacing = ReplayPacing(startedAt: startedAt, endedAt: endedAt, baseSeconds: 15,
                                  focus: [.init(timestampMs: 600_000, holdSeconds: 1.5), .init(timestampMs: 620_000, holdSeconds: 1.5)])
        var previous = -Double.infinity
        for step in 0...1000 {
            let timestamp = pacing.timestampAt(Double(step) / 1000)
            XCTAssertGreaterThanOrEqual(timestamp, previous)
            previous = timestamp
        }
    }

    func testReplayClock() {
        XCTAssertEqual(ReplayClock.durationUnits(3_600), 30)
        XCTAssertEqual(ReplayClock.durationUnits(600), 12)
        XCTAssertEqual(ReplayClock.wallSeconds(3_600), 150, accuracy: 1e-9)
    }
}

final class ReplayCameraTests: XCTestCase {
    func testCompassHeadingWrapsIntoZeroToThreeSixty() {
        XCTAssertEqual(ReplayCamera.compassHeading(-90), 270, accuracy: 1e-9)
        XCTAssertEqual(ReplayCamera.compassHeading(-10), 350, accuracy: 1e-9)
        XCTAssertEqual(ReplayCamera.compassHeading(400), 40, accuracy: 1e-9)
        XCTAssertEqual(ReplayCamera.compassHeading(-720), 0, accuracy: 1e-9)
        XCTAssertEqual(ReplayCamera.compassHeading(135), 135, accuracy: 1e-9)
    }

    private let straightNorth = (0...60).map { point(lat: 49 + Double($0) * 0.001, lon: 8, t: Double($0) * 60_000) }

    func testCentresOnRiderAndLooksAlongTravel() {
        let camera = ReplayCamera.follow(straightNorth, at: 30 * 60_000, .init(centerWindowMs: 60_000, headingWindowMs: 300_000, metresPerPlaySecond: 200))
        XCTAssertEqual(camera.center.longitude, 8, accuracy: 5e-7)
        XCTAssertEqual(camera.center.latitude, 49.03, accuracy: 5e-5)
        XCTAssertLessThan(abs(camera.bearing), 1)
    }

    func testHeadingKeptToRidingTime() {
        let jitter = (0..<10).map { i in point(lat: 49.03, lon: 8 + (i % 2 == 1 ? 0.0003 : -0.0003), t: Double(31 + i) * 60_000) }
        let route = Array(straightNorth.prefix(31)) + jitter
        let free = ReplayCamera.follow(route, at: 29 * 60_000, .init(centerWindowMs: 60_000, headingWindowMs: 600_000, metresPerPlaySecond: 200))
        let clamped = ReplayCamera.follow(route, at: 29 * 60_000, .init(centerWindowMs: 60_000, headingWindowMs: 600_000, metresPerPlaySecond: 200,
                                                                        headingRange: -Double.infinity...(30 * 60_000)))
        XCTAssertGreaterThan(abs(free.bearing), 1)
        XCTAssertLessThan(abs(clamped.bearing), 1)
    }

    func testZoomsOutWhenCoveringMoreGround() {
        let slow = ReplayCamera.follow(straightNorth, at: 30 * 60_000, .init(centerWindowMs: 60_000, headingWindowMs: 300_000, metresPerPlaySecond: 100))
        let fast = ReplayCamera.follow(straightNorth, at: 30 * 60_000, .init(centerWindowMs: 60_000, headingWindowMs: 300_000, metresPerPlaySecond: 3_000))
        XCTAssertLessThan(fast.zoom, slow.zoom)
        XCTAssertGreaterThanOrEqual(fast.zoom, 10)
        XCTAssertLessThanOrEqual(slow.zoom, 15.5)
    }

    func testMixBlendsAndTurnsShortWay() {
        let camera = ReplayCamera.mix(
            ReplayCameraState(center: coordinate(0, 0), zoom: 10, bearing: 350, pitch: 0),
            ReplayCameraState(center: coordinate(2, 4), zoom: 14, bearing: 10, pitch: 50),
            0.5
        )
        XCTAssertEqual(camera.center, coordinate(1, 2))
        XCTAssertEqual(camera.zoom, 12)
        XCTAssertEqual(camera.pitch, 25)
        let normalized = (camera.bearing.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        XCTAssertEqual(min(normalized, 360 - normalized), 0, accuracy: 5e-7)
    }

    func testIntroOutroBlend() {
        XCTAssertEqual(ReplayCamera.introOutroBlend(playSeconds: 0, durationSeconds: 30), 0)
        XCTAssertEqual(ReplayCamera.introOutroBlend(playSeconds: 15, durationSeconds: 30), 1)
        XCTAssertEqual(ReplayCamera.introOutroBlend(playSeconds: 30, durationSeconds: 30), 0)
        XCTAssertGreaterThan(ReplayCamera.introOutroBlend(playSeconds: 1, durationSeconds: 30), 0)
        XCTAssertLessThan(ReplayCamera.introOutroBlend(playSeconds: 1, durationSeconds: 30), 1)
    }
}

final class ReplayMomentTests: XCTestCase {
    private let collectibles = [ReplayCollectible(id: "pigeonnier", name: "Col du Pigeonnier", primaryCategory: "mountain_pass",
                                                  elevationMeters: 432.4, latitude: 49.0, longitude: 7.9)]
    private let events = [
        ReplayEvent(sourceId: "pigeonnier", activityTimestamp: 10_000, value: 100, latitude: 49.01, longitude: 7.91,
                    collectible: .init(name: "Pigeonnier", type: "landmark")),
        ReplayEvent(sourceId: "unknown", activityTimestamp: 20_000, value: 0, latitude: 48, longitude: 8,
                    collectible: .init(name: "Old Coin", type: "coin"), repeatClaim: true),
        ReplayEvent(sourceId: "broken", activityTimestamp: .nan, value: 10, latitude: 48, longitude: 8)
    ]
    private var moments: [CollectibleMoment] { ReplayMoments.moments(events: events, collectibles: collectibles) }
    private func at(_ now: Double) -> (Double) -> Double { { (now - $0) / 1000 } }

    func testJoinsEventsAndPrefersCollectiblePosition() {
        let pass = moments[0], revisit = moments[1]
        XCTAssertEqual(pass.timestampMs, 10_000)
        XCTAssertEqual(pass.coordinate, coordinate(7.9, 49.0))
        XCTAssertEqual(pass.name, "Col du Pigeonnier")
        XCTAssertEqual(pass.category, "mountain_pass")
        XCTAssertEqual(pass.elevationMeters, 432.4)
        XCTAssertEqual(pass.xp, 100)
        XCTAssertFalse(pass.isRepeat)
        XCTAssertEqual(revisit.coordinate, coordinate(8, 48))
        XCTAssertEqual(revisit.name, "Old Coin")
        XCTAssertEqual(revisit.category, "coin")
        XCTAssertTrue(revisit.isRepeat)
    }

    func testSkipsEventsWithoutValidTimestamp() { XCTAssertEqual(moments.count, 2) }

    func testDescriptionPrefersLocaleThenEnglishThenGerman() {
        let descriptions = ["en": "mountain pass in the Vosges", "de": "Pass in den Vogesen"]
        XCTAssertEqual(ReplayMoments.description(descriptions, locale: "de"), "Pass in den Vogesen")
        XCTAssertEqual(ReplayMoments.description(descriptions, locale: "en"), "mountain pass in the Vosges")
        XCTAssertEqual(ReplayMoments.description(["de": " Residenz "], locale: "en"), "Residenz")
        XCTAssertNil(ReplayMoments.description(nil, locale: "en"))
        XCTAssertNil(ReplayMoments.description(["en": "  "], locale: "en"))
        var withCard = collectibles
        withCard[0].wikidataDescriptions = ["en": "pass", "de": "Pass"]
        XCTAssertEqual(ReplayMoments.moments(events: events, collectibles: withCard, locale: "de")[0].description, "Pass")
        XCTAssertNil(moments[0].description)
    }

    func testLabel() {
        XCTAssertEqual(ReplayMoments.label("Col du Pigeonnier", elevationMeters: 432.4), "Col du Pigeonnier · 432 m")
        XCTAssertEqual(ReplayMoments.label("Castle", elevationMeters: nil), "Castle")
    }

    func testPhases() {
        XCTAssertEqual(ReplayMoments.active(moments, secondsFrom: at(8_000))?.phase, .anticipation)
        XCTAssertEqual(ReplayMoments.active(moments, secondsFrom: at(8_000))?.seconds, -2)
        XCTAssertEqual(ReplayMoments.active(moments, secondsFrom: at(10_500))?.phase, .collect)
        XCTAssertEqual(ReplayMoments.active(moments, secondsFrom: at(10_500))?.seconds, 0.5)
        XCTAssertEqual(ReplayMoments.active(moments, secondsFrom: at(10_000 + (ReplayMoments.collectSeconds + 0.5) * 1000))?.phase, .settle)
    }

    func testOutsideEveryWindow() {
        XCTAssertNil(ReplayMoments.active(moments, secondsFrom: at(10_000 - (ReplayMoments.anticipationSeconds + 0.1) * 1000)))
        XCTAssertNil(ReplayMoments.active(moments, secondsFrom: at(10_000 + (ReplayMoments.collectSeconds + ReplayMoments.settleSeconds + 0.1) * 1000)))
    }

    func testNearestWinsWhenOverlapping() {
        let base = moments
        let shifted = CollectibleMoment(id: base[1].id, timestampMs: 12_000, coordinate: base[1].coordinate, name: base[1].name, category: base[1].category,
                                        elevationMeters: nil, description: nil, xp: 0, isRepeat: true)
        let close = [base[0], shifted]
        XCTAssertEqual(ReplayMoments.active(close, secondsFrom: at(11_500))?.moment.timestampMs, 12_000)
        XCTAssertEqual(ReplayMoments.active(close, secondsFrom: at(10_400))?.moment.timestampMs, 10_000)
    }

    func testDescriptionOnlyDuringCollect() {
        XCTAssertEqual(ReplayMoments.visuals(seconds: -0.3).descriptionOpacity, 0)
        XCTAssertEqual(ReplayMoments.visuals(seconds: 0.05).descriptionOpacity, 0)
        XCTAssertGreaterThan(ReplayMoments.visuals(seconds: 1.0).descriptionOpacity, 0.9)
        XCTAssertEqual(ReplayMoments.visuals(seconds: ReplayMoments.collectSeconds + ReplayMoments.settleSeconds).descriptionOpacity, 0)
    }

    func testGrowsWhileApproaching() {
        let early = ReplayMoments.visuals(seconds: -2.5), late = ReplayMoments.visuals(seconds: -0.2)
        XCTAssertFalse(early.collected)
        XCTAssertGreaterThan(late.iconScale, early.iconScale)
        XCTAssertEqual(late.xpOpacity, 0)
    }

    func testCollectsThenSettles() {
        let collect = ReplayMoments.visuals(seconds: 0.6)
        XCTAssertTrue(collect.collected)
        XCTAssertGreaterThan(collect.iconScale, 1.9)
        XCTAssertGreaterThan(collect.labelOpacity, 0.9)
        XCTAssertGreaterThan(collect.xpOpacity, 0.9)
        XCTAssertGreaterThan(collect.xpRise, 0.5)
        let settled = ReplayMoments.visuals(seconds: ReplayMoments.collectSeconds + ReplayMoments.settleSeconds)
        XCTAssertEqual(settled.iconScale, 1, accuracy: 0.005)
        XCTAssertEqual(settled.labelOpacity, 0)
        XCTAssertEqual(settled.presence, 0)
    }

    func testBurstsRingOnce() {
        let start = ReplayMoments.visuals(seconds: 0.05), end = ReplayMoments.visuals(seconds: 0.95)
        XCTAssertGreaterThan(end.ringScale, start.ringScale)
        XCTAssertEqual(end.ringOpacity, 0)
    }

    func testReducedMotion() {
        let a = ReplayMoments.visuals(seconds: -1.0, reduceMotion: true), b = ReplayMoments.visuals(seconds: -0.5, reduceMotion: true)
        XCTAssertEqual(a.ringScale, b.ringScale)
        XCTAssertEqual(ReplayMoments.visuals(seconds: 0.3, reduceMotion: true).iconScale, 2.1, accuracy: 0.005)
    }
}

final class ReplayStopTests: XCTestCase {
    /// ~0.0009° latitude ≈ 100 m. One point per 10 s.
    private func ride(_ segments: [(points: Int, moving: Bool)]) -> [ReplayTrackPoint] {
        var route: [ReplayTrackPoint] = []
        var t = 0.0, latitude = 48.0
        for segment in segments {
            for k in 0..<segment.points {
                route.append(point(lat: latitude, lon: 8, t: t))
                t += 10_000
                if segment.moving { latitude += 0.0009 } else { latitude += (k % 2 == 1 ? 1 : -1) * 0.00005 }
            }
        }
        return route
    }

    func testFindsStopAndClassifies() {
        let stops = ReplayStops.detect(ride([(20, true), (240, false), (20, true)]))
        XCTAssertEqual(stops.count, 1)
        XCTAssertGreaterThanOrEqual(stops[0].durationMs, 39 * 60_000)
        XCTAssertEqual(stops[0].kind, .break)
    }

    func testFindsStopAcrossGap() {
        let route = [
            point(lat: 48, lon: 8, t: 0),
            point(lat: 48.0009, lon: 8, t: 10_000),
            point(lat: 48.00091, lon: 8, t: 10_000 + 17 * 60_000),
            point(lat: 48.0018, lon: 8, t: 20_000 + 17 * 60_000)
        ]
        let stops = ReplayStops.detect(route)
        XCTAssertEqual(stops.count, 1)
        XCTAssertEqual(stops.first?.startMs, 10_000)
        XCTAssertEqual(stops.first?.kind, .break)
    }

    func testIgnoresShortHolds() {
        XCTAssertEqual(ReplayStops.detect(ride([(50, true), (6, false), (50, true)])), [])
    }

    func testKindsAndLookup() {
        XCTAssertEqual(ReplayStops.kind(durationMs: 3 * 60_000), .short)
        XCTAssertEqual(ReplayStops.kind(durationMs: 6 * 60_000), .pause)
        XCTAssertEqual(ReplayStops.kind(durationMs: 12 * 60_000), .break)
        let stop = ReplayStop(startMs: 100, endMs: 200, durationMs: 100, coordinate: coordinate(0, 0), kind: .short)
        XCTAssertEqual(ReplayStops.stop([stop], at: 150), stop)
        XCTAssertNil(ReplayStops.stop([stop], at: 250))
    }

    func testDurationLabel() {
        XCTAssertEqual(ReplayStops.durationLabel(37.9 * 60_000), "38 min")
        XCTAssertEqual(ReplayStops.durationLabel(65 * 60_000), "1 h 05 min")
    }

    // `replay-stop-overlay.test.js`
    private let beatStops = [
        ReplayStop(startMs: 1_000, endMs: 2_000, durationMs: 1_000, coordinate: coordinate(0, 0), kind: .short),
        ReplayStop(startMs: 10_000, endMs: 50_000, durationMs: 40_000, coordinate: coordinate(0, 0), kind: .break)
    ]
    private func secondsFrom(_ now: Double) -> (Double) -> Double { { (now - $0) / 20_000 } }

    func testBeatFillsLikeClock() {
        let beat = ReplayStops.activeBeat(beatStops, timestampMs: 30_000, secondsFrom: secondsFrom(30_000))
        XCTAssertEqual(beat?.stop, beatStops[1])
        XCTAssertEqual(beat?.fill, 0.5)
        XCTAssertEqual(beat?.presence, 1)
    }

    func testBeatFadesInAndOut() {
        XCTAssertGreaterThan(ReplayStops.activeBeat(beatStops, timestampMs: 6_000, secondsFrom: secondsFrom(6_000))?.presence ?? 0, 0)
        let late = 50_000 + 20_000 * 0.7
        XCTAssertLessThan(ReplayStops.activeBeat(beatStops, timestampMs: late, secondsFrom: secondsFrom(late))?.presence ?? 1, 0.2)
        XCTAssertNil(ReplayStops.activeBeat(beatStops, timestampMs: 80_000, secondsFrom: secondsFrom(80_000)))
    }

    func testBeatSkipsShortStops() {
        XCTAssertNil(ReplayStops.activeBeat(beatStops, timestampMs: 1_500, secondsFrom: secondsFrom(1_500)))
    }
}

final class ReplayTrailTests: XCTestCase {
    private let route = (0..<1_000).map { point(lat: 48, lon: Double($0) * 0.001, t: Double($0) * 1_000) }

    func testIndexAtOrBefore() {
        XCTAssertEqual(ReplayRoute.indexAtOrBefore(route, -1), -1)
        XCTAssertEqual(ReplayRoute.indexAtOrBefore(route, 0), 0)
        XCTAssertEqual(ReplayRoute.indexAtOrBefore(route, 4_500), 4)
        XCTAssertEqual(ReplayRoute.indexAtOrBefore(route, 5_000), 5)
        XCTAssertEqual(ReplayRoute.indexAtOrBefore(route, 9e9), 999)
    }

    func testSmoothedRiderStaysOnRouteAndEvensOutJerk() {
        XCTAssertEqual(ReplayRoute.smoothedRider(route, 10_500)!.longitude, 0.0105, accuracy: 5e-7)
        var jerky = route
        jerky[10] = point(lat: 48.0005, lon: route[10].longitude, t: route[10].timestampMs)
        XCTAssertLessThan(ReplayRoute.smoothedRider(jerky, 10_000)!.latitude - 48, 0.0005 * 0.6)
    }

    func testSmoothedRiderStaysWithinEnds() {
        XCTAssertGreaterThanOrEqual(ReplayRoute.smoothedRider(route, 0)!.longitude, 0)
        XCTAssertEqual(ReplayRoute.smoothedRider(route, 999_000)!.longitude, 0.999, accuracy: 5e-4)
    }

    func testTrailSendsBodyRarelyAndTailEveryFrame() {
        var trail = ReplayTrail(route: route, chunkPoints: 100)
        let first = trail.update(50_500, head: coordinate(0.0505, 48))
        XCTAssertEqual(first.body?.count, 51)
        XCTAssertEqual(first.tail, [coordinate(0.05, 48), coordinate(0.0505, 48)])

        let next = trail.update(120_500, head: coordinate(0.1205, 48))
        XCTAssertNil(next.body)
        XCTAssertEqual(next.tail.first, coordinate(0.05, 48))
        XCTAssertEqual(next.tail.last, coordinate(0.1205, 48))

        let later = trail.update(200_500, head: coordinate(0.2005, 48))
        XCTAssertEqual(later.body?.last, later.tail.first)
    }

    func testTrailRebuildsAfterJumpBack() {
        var trail = ReplayTrail(route: route)
        _ = trail.update(500_000, head: coordinate(0.5, 48))
        XCTAssertEqual(trail.update(20_000, head: coordinate(0.02, 48)).body?.count, 21)
        XCTAssertEqual(trail.update(-5, head: nil), ReplayTrail.Update(body: [], tail: []))
    }
}

final class ReplayHUDTests: XCTestCase {
    /// 0.0009° latitude ≈ 100 m per minute.
    private let route = (0...10).map { point(lat: 48 + Double($0) * 0.0009, lon: 8, t: Double($0) * 60_000) }

    func testRouteDistance() {
        let distanceAt = ReplayRouteDistance(route: route, totalMeters: 1_000)
        XCTAssertEqual(distanceAt(-1), 0)
        XCTAssertEqual(distanceAt(5 * 60_000), 500, accuracy: 0.5)
        XCTAssertEqual(distanceAt(5.5 * 60_000), 550, accuracy: 0.5)
        XCTAssertEqual(distanceAt(99 * 60_000), 1_000, accuracy: 5e-7)
    }

    func testTimelineMarks() {
        let stop = { (kind: ReplayStop.Kind, start: Double) in
            ReplayStop(startMs: start, endMs: start, durationMs: 0, coordinate: coordinate(0, 0), kind: kind)
        }
        let marks = ReplayHUD.timelineMarks(
            startedAt: 0, endedAt: 1_000,
            events: [
                ReplayEvent(sourceId: "a", activityTimestamp: 250, collectible: .init(name: "Col")),
                ReplayEvent(sourceId: "b", activityTimestamp: 500, repeatClaim: true)
            ],
            completions: [ReplayFlowline(fartlekName: "K 20", completedAtTimestampMs: 750, elapsedTimeS: 0.1)],
            stops: [stop(.break, 100), stop(.short, 200), stop(.pause, 900)]
        )
        XCTAssertEqual(marks.map(\.kind), [.break, .stop, .flowline, .collectible, .revisit])
        XCTAssertEqual(marks.map(\.at), [0.1, 0.9, 0.65, 0.25, 0.5])
        XCTAssertEqual(marks.map(\.label), ["Break", "Stop", "K 20", "Col", "b"])
        XCTAssertEqual(marks[2].endAt, 0.75)
    }

    func testDistanceLabel() {
        XCTAssertEqual(ReplayHUD.distanceLabel(64_230), "64.2 km")
        XCTAssertEqual(ReplayHUD.distanceLabel(107_400), "107 km")
    }

    func testLevelState() {
        let outcome = ReplayOutcome(
            xp: .init(total: 300),
            progression: .init(previousLevel: 1, previousTotalXp: 50, levelsGained: 2, skillPointsEarned: 1,
                               levels: [.init(level: 1, totalXpRequired: 0, skillPointsAwarded: 0),
                                        .init(level: 2, totalXpRequired: 100, skillPointsAwarded: 1),
                                        .init(level: 3, totalXpRequired: 300, skillPointsAwarded: 0),
                                        .init(level: 4, totalXpRequired: 600, skillPointsAwarded: 1)])
        )
        XCTAssertEqual(ReplayHUD.levelState(outcome, gainedXp: 0), ReplayLevelState(level: 1, progressToNextLevel: 0.5, totalXp: 50))
        XCTAssertEqual(ReplayHUD.levelState(outcome, gainedXp: 150).level, 2)
        XCTAssertEqual(ReplayHUD.levelState(outcome, gainedXp: 300), ReplayLevelState(level: 3, progressToNextLevel: 50.0 / 300, totalXp: 350))
        XCTAssertEqual(ReplayHUD.skillPointsEarned(outcome, upToLevel: 3), 1)
    }

    // `replay-tab.test.js` replayRewardItems / replayRewardStateAt
    private let legacyEvents = [
        ReplayEvent(sourceId: "peak", activityTimestamp: 3_000, value: 40, collectible: .init(name: "Peak", type: "landmark")),
        ReplayEvent(sourceId: "coin", activityTimestamp: 1_000, value: 20, collectible: .init(name: "Park Coin", type: "coin"))
    ]
    private func result(_ completions: [ReplayFlowline], totalPoints: Double? = nil, baseXp: Double? = nil, distanceXp: Double? = nil,
                        rewards: [ReplayDistanceReward]? = nil) -> ActivityDetail.Replay.Result {
        var result = ActivityDetail.Replay.Result(nearMisses: nil, fartlekCompletions: completions)
        result.totalPoints = totalPoints
        result.baseXp = baseXp
        result.distanceXp = distanceXp
        result.distanceXpRewards = rewards
        return result
    }

    func testRewardItemsUsePersistedXpForFlowlines() {
        let items = ReplayHUD.rewardItems(startedAt: nil, endedAt: nil,
                                          result: result([ReplayFlowline(fartlekName: "Harbour Straight", completedAtTimestampMs: 2_000)], totalPoints: 110),
                                          outcome: nil, events: legacyEvents, persistedXp: 110)
        XCTAssertEqual(items.map(\.kind), [.collectible, .flowline, .collectible])
        XCTAssertEqual(items.map(\.xpGain), [20, 50, 40])
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 999), 0)
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 1_000), 20)
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 2_000), 70)
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 3_000), 110)
    }

    func testRewardItemsAddDistanceMilestones() {
        let events = [
            ReplayEvent(sourceId: "coin", activityTimestamp: 1_000, value: 20),
            ReplayEvent(sourceId: "peak", activityTimestamp: 3_000, value: 40)
        ]
        let items = ReplayHUD.rewardItems(
            startedAt: nil, endedAt: nil,
            result: result([ReplayFlowline(fartlekName: "Flowline", completedAtTimestampMs: 2_000)], totalPoints: 140, distanceXp: 30,
                           rewards: [.init(distanceMeters: 10_000, xpEarned: 10, activityTimestampMs: 1_500),
                                     .init(distanceMeters: 20_000, xpEarned: 20, activityTimestampMs: 2_500)]),
            outcome: nil, events: events, persistedXp: 140)
        XCTAssertEqual(items.map(\.kind), [.collectible, .distance, .flowline, .distance, .collectible])
        XCTAssertEqual(items.map(\.xpGain), [20, 10, 50, 20, 40])
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 1_500), 30)
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 2_500), 100)
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 3_000), 140)
    }

    func testRewardItemsReconcileToOutcomeTotal() {
        let outcome = ReplayOutcome(xp: .init(total: 178, quests: 25, flowlines: 30),
                                    progression: .init(previousLevel: 1, previousTotalXp: 0, levelsGained: 0, levels: []))
        let events = [ReplayEvent(sourceId: "coin", activityTimestamp: 1_000, value: 20)]
        let full = result([ReplayFlowline(fartlekName: "F", completedAtTimestampMs: 2_000)], baseXp: 50, distanceXp: 53,
                          rewards: [.init(distanceMeters: 7_500, xpEarned: 53, activityTimestampMs: 4_000)])
        let items = ReplayHUD.rewardItems(startedAt: 0, endedAt: 5_000, result: full, outcome: outcome, events: events, persistedXp: 178)
        XCTAssertEqual(items.map(\.kind), [.base, .collectible, .flowline, .distance, .quest])
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 5_000), 178)

        let noFlowline = result([], baseXp: 50, distanceXp: 53, rewards: [.init(distanceMeters: 7_500, xpEarned: 53, activityTimestampMs: 4_000)])
        XCTAssertEqual(ReplayHUD.cumulativeXp(ReplayHUD.rewardItems(startedAt: 0, endedAt: 5_000, result: noFlowline, outcome: outcome,
                                                                    events: events, persistedXp: 148), at: 5_000), 148)
    }

    func testRewardItemsStableOrderAtSameTimestamp() {
        let items = ReplayHUD.rewardItems(startedAt: nil, endedAt: nil, result: result([ReplayFlowline(fartlekName: "Line", completedAtTimestampMs: 1_000)]),
                                          outcome: nil, events: [ReplayEvent(sourceId: "coin", activityTimestamp: 1_000, value: 10)], persistedXp: 60)
        XCTAssertEqual(items.map(\.kind), [.collectible, .flowline])
        XCTAssertEqual(ReplayHUD.cumulativeXp(items, at: 1_000), 60)
    }

    func testMomentSeekProgress() {
        XCTAssertEqual(ReplayHUD.momentSeekProgress(0.5, playbackSeconds: 100), 0.465, accuracy: 1e-9)
        XCTAssertEqual(ReplayHUD.momentSeekProgress(0.01, playbackSeconds: 100), 0)
        XCTAssertEqual(ReplayHUD.momentSeekProgress(.nan, playbackSeconds: 100), 0)
    }
}

final class ReplayFlowlineTests: XCTestCase {
    /// Due north at 0.0009° latitude (~100 m) per minute, climbing 10 m per minute.
    private let route = (0...10).map { point(lat: 48 + Double($0) * 0.0009, lon: 8, t: Double($0) * 60_000, elevation: 300 + Double($0) * 10) }

    private func completion(id: String = "k20", elapsed: Double = 240, direction: String = "a_to_b", best: Double? = nil, hidden: Bool? = nil) -> ReplayFlowline {
        ReplayFlowline(fartlekName: "K 20", completedAtTimestampMs: 5 * 60_000,
                       fartlekGeometry: .init(coordinates: [[8, 48.0009], [8, 48.0045]]), hiddenFound: hidden, fartlekId: id,
                       elapsedTimeS: elapsed, averageSpeedMps: 400.0 / 240, traversalDirection: direction,
                       fartlekLengthMSnapshot: 400, previousBestElapsedTimeS: best)
    }

    func testRunsFromCompletions() {
        let run = ReplayFlowlineRuns.runs([completion(best: 250, hidden: true)])[0]
        XCTAssertEqual(run.id, "k20:0")
        XCTAssertEqual(run.name, "K 20")
        XCTAssertEqual(run.startMs, 60_000)
        XCTAssertEqual(run.endMs, 300_000)
        XCTAssertEqual(run.lengthMeters, 400)
        XCTAssertEqual(run.previousBestS, 250)
        XCTAssertTrue(run.hiddenFound)
        XCTAssertEqual(run.playSeconds, 4)
    }

    func testOrientsGeometryAndSkipsUntimed() {
        let runs = ReplayFlowlineRuns.runs([completion(direction: "b_to_a"), completion(id: "bad", elapsed: 0)])
        XCTAssertEqual(runs.count, 1)
        XCTAssertEqual(runs[0].coordinates[0], coordinate(8, 48.0045))
    }

    func testStartWindow() {
        let run = ReplayFlowlineRuns.runs([completion()])[0]
        let window = ReplayFlowlineRuns.startWindow(run)
        XCTAssertEqual(window.startMs, 58_000)
        XCTAssertEqual(window.endMs, 79_200, accuracy: 1e-6)
        let short = ReplayFlowlineRuns.runs([completion(elapsed: 60)])[0]
        XCTAssertEqual(ReplayFlowlineRuns.startWindow(short).endMs - short.startMs, 10_000)
    }

    func testEaseOutAndPlaySeconds() {
        XCTAssertEqual(ReplayFlowlineRuns.easeOutMs(elapsedS: 60), 90_000)
        XCTAssertEqual(ReplayFlowlineRuns.easeOutMs(elapsedS: 150), 150_000)
        XCTAssertEqual(ReplayFlowlineRuns.easeOutMs(elapsedS: 900), 240_000)
        XCTAssertEqual(ReplayFlowlineRuns.playSeconds(lengthMeters: 500), 4)
        XCTAssertEqual(ReplayFlowlineRuns.playSeconds(lengthMeters: 3_000), 6.5, accuracy: 0.005)
        XCTAssertEqual(ReplayFlowlineRuns.playSeconds(lengthMeters: 20_000), 8)
    }

    private func at(_ timestampMs: Double) -> ReplayFlowlineRuns.Active? {
        ReplayFlowlineRuns.active(ReplayFlowlineRuns.runs([completion()]), timestampMs: timestampMs, secondsFrom: { (timestampMs - $0) / 10_000 })
    }

    func testActivePhases() {
        XCTAssertNil(at(60_000 - (ReplayFlowlineRuns.approachSeconds + 0.1) * 10_000))
        XCTAssertEqual(at(55_000)?.phase, .approach)
        XCTAssertEqual(at(120_000)?.phase, .run)
        XCTAssertEqual(at(310_000)?.phase, .result)
        XCTAssertNil(at(300_000 + (ReplayFlowlineRuns.resultSeconds + 0.1) * 10_000))
    }

    func testActionBlendAndPresence() {
        XCTAssertEqual(ReplayFlowlineRuns.actionBlend(at(50_000)), 0)
        XCTAssertEqual(ReplayFlowlineRuns.actionBlend(at(120_000)), 1)
        XCTAssertEqual(ReplayFlowlineRuns.actionBlend(at(120_000), reduceMotion: true), 0)
        XCTAssertEqual(ReplayFlowlineRuns.presence(at(120_000)), 1)
        XCTAssertEqual(ReplayFlowlineRuns.actionBlend(nil), 0)
    }

    private var stats: ReplayFlowlineRuns.RunStats {
        let run = ReplayFlowlineRuns.runs([completion(best: 200)])[0]
        let distance = ReplayRouteDistance(route: route, totalMeters: 1_000)
        return ReplayFlowlineRuns.RunStats(route: route, run: run, distanceAt: { distance($0) })
    }

    func testStatsDistanceSpeedElapsed() {
        let middle = stats.statsAt(180_000)
        XCTAssertEqual(middle.elapsedS, 120)
        XCTAssertEqual(middle.distanceMeters, 200, accuracy: 0.5)
        XCTAssertEqual(middle.fraction, 0.5, accuracy: 0.005)
        XCTAssertEqual(middle.speedMps, 100.0 / 60, accuracy: 0.05)
    }

    func testStatsElevation() {
        let stats = stats
        XCTAssertEqual(stats.statsAt(180_000).elevationM ?? 0, 330, accuracy: 5e-6)
        XCTAssertEqual(stats.statsAt(180_000).gainM ?? 0, 20, accuracy: 5e-6)
        XCTAssertEqual(stats.profile?.last?.fraction, 1)
        XCTAssertEqual(stats.profile?.last?.gainM, 40)
    }

    func testStatsGapAndGhost() {
        let stats = stats
        let middle = stats.statsAt(180_000)
        XCTAssertEqual(middle.gapS ?? 0, 120 - 200 * 0.5, accuracy: 0.5)
        XCTAssertEqual(middle.ghostFraction ?? 0, 0.6, accuracy: 0.005)
        let done = stats.statsAt(400_000)
        XCTAssertTrue(done.finished)
        XCTAssertEqual(done.elapsedS, 240)
        XCTAssertEqual(done.distanceMeters, 400)
        XCTAssertEqual(done.gapS, 40)
        XCTAssertEqual(done.ghostFraction, 1)
    }

    func testStatsWithoutElevationOrHistory() {
        let flat = route.map { point(lat: $0.latitude, lon: $0.longitude, t: $0.timestampMs) }
        let run = ReplayFlowlineRuns.runs([completion()])[0]
        let distance = ReplayRouteDistance(route: flat, totalMeters: 1_000)
        let plain = ReplayFlowlineRuns.RunStats(route: flat, run: run, distanceAt: { distance($0) })
        XCTAssertNil(plain.profile)
        let stats = plain.statsAt(180_000)
        XCTAssertNil(stats.elevationM)
        XCTAssertNil(stats.gainM)
        XCTAssertNil(stats.gapS)
        XCTAssertNil(stats.ghostFraction)
    }

    func testElevationGainIgnoresWobble() {
        XCTAssertEqual(ReplayFlowlineRuns.elevationGain([100, 102, 101, 103, 100, 110, 108, 115]).last, 17)
    }

    func testLineHelpers() {
        let line = [coordinate(8, 48), coordinate(8, 48.001), coordinate(8.001, 48.001)]
        XCTAssertEqual(ReplayFlowlineRuns.pointAlongLine(line, 0), coordinate(8, 48))
        XCTAssertEqual(ReplayFlowlineRuns.pointAlongLine(line, 1), coordinate(8.001, 48.001))
        let half = ReplayFlowlineRuns.lineUpTo(line, 0.25)
        XCTAssertEqual(half.count, 2)
        XCTAssertGreaterThan(half[1].latitude, 48)
        XCTAssertEqual(ReplayFlowlineRuns.lineUpTo(line, 0), [])
        XCTAssertEqual(ReplayFlowlineRuns.bearingAlongLine(line, 0, aheadMeters: 50) ?? -1, 0, accuracy: 0.5)
        XCTAssertEqual(ReplayFlowlineRuns.bearingAlongLine(line, 1, aheadMeters: 50) ?? -1, 90, accuracy: 0.5)
    }

    func testWording() {
        XCTAssertEqual(ReplayFlowlineRuns.formatGap(-8.2), "−0:08")
        XCTAssertEqual(ReplayFlowlineRuns.formatGap(65), "+1:05")
        XCTAssertEqual(ReplayFlowlineRuns.formatGap(0.2), "±0:00")
        XCTAssertEqual(ReplayFlowlineRuns.verdict(elapsedS: 240, previousBestS: nil).kind, .first)
        XCTAssertEqual(ReplayFlowlineRuns.verdict(elapsedS: 240, previousBestS: 248).kind, .best)
        XCTAssertEqual(ReplayFlowlineRuns.formatGap(240 - 248), "−0:08")
        XCTAssertEqual(ReplayFlowlineRuns.verdict(elapsedS: 240, previousBestS: 235).kind, .slower)
        XCTAssertEqual(ReplayFlowlineRuns.formatGap(240 - 235), "+0:05")
    }
}

final class ReplayPayloadTests: XCTestCase {
    private func decode(_ replay: String) throws -> ActivityDetail {
        let json = #"{"id":"a1","type":"ride","title":"Ride","startedAt":"2026-01-02T08:00:00.000Z","distanceMeters":2000,"xpEarned":150,"collectedCount":1,"flowlineCount":1,"events":[],"replay":"# + replay + "}"
        return try JSONDecoder().decode(ActivityDetail.self, from: Data(json.utf8))
    }

    private let activity = #""activity":{"startedAt":0,"endedAt":600000,"route":[{"latitude":48,"longitude":8,"timestampMs":0,"elevationM":300.5},{"latitude":48.01,"longitude":8,"timestampMs":600000}]}"#

    func testDecodesFullPayload() throws {
        let detail = try decode(#"{"#
            + activity
            + #","activityResult":{"duration":600,"distance":2000,"totalPoints":150,"baseXp":20,"distanceXp":10,"distanceXpRewards":[{"distanceMeters":1000,"xpEarned":10,"activityTimestampMs":300000}],"#
            + #""events":[{"id":"x","sourceId":"pass","type":"collectible_collected","collectible":{"name":"Col","type":"landmark"},"value":100,"latitude":48.005,"longitude":8,"activityTimestamp":200000,"repeat":false}],"#
            + #""collectibles":[{"id":"pass","name":"Col du Pigeonnier","type":"landmark","primaryCategory":"mountain_pass","elevationMeters":432,"latitude":48.005,"longitude":8.001,"radiusMeters":50,"value":100,"wikidataDescriptions":{"de":"Pass"}}],"#
            + #""nearMisses":[],"fartlekCompletions":[{"fartlekId":"k20","fartlekName":"K 20","fartlekGeometry":{"type":"LineString","coordinates":[[8,48.002],[8,48.004]]},"completedAtTimestampMs":400000,"elapsedTimeS":60,"averageSpeedMps":6.5,"traversalDirection":"b_to_a","fartlekLengthMSnapshot":390,"fartlekGeometryVersionSnapshot":1,"xp":20,"previousBestElapsedTimeS":64}]},"#
            + #""outcome":{"version":1,"xp":{"base":20,"collectibles":100,"flowlines":20,"distance":10,"quests":0,"total":150},"progression":{"previousTotalXp":90,"newTotalXp":240,"previousLevel":1,"newLevel":2,"levelsGained":1,"skillPointsEarned":1,"unspentSkillPoints":1,"levels":[{"level":1,"totalXpRequired":0,"skillPointsAwarded":0},{"level":2,"totalXpRequired":100,"skillPointsAwarded":1},{"level":3,"totalXpRequired":300,"skillPointsAwarded":0}]},"unlockableNodes":[],"collectibles":{"newCount":1,"revisitCount":0},"flowlines":{"completedCount":1,"newCount":0},"quests":[{"questId":"q","result":"completed","xp":0}]}}"#)
        let replay = try XCTUnwrap(detail.replay)
        XCTAssertEqual(replay.activity?.startedAt, 0)
        XCTAssertEqual(replay.activity?.endedAt, 600_000)
        XCTAssertEqual(replay.activity?.route.first?.elevationM, 300.5)
        XCTAssertNil(replay.activity?.route.last?.elevationM)
        let result = try XCTUnwrap(replay.activityResult)
        XCTAssertEqual(result.duration, 600)
        XCTAssertEqual(result.events?.first?.sourceId, "pass")
        XCTAssertEqual(result.collectibles?.first?.wikidataDescriptions?["de"], "Pass")
        XCTAssertEqual(result.distanceXpRewards?.count, 1)
        let completion = try XCTUnwrap(result.fartlekCompletions?.first)
        XCTAssertEqual(completion.previousBestElapsedTimeS, 64)
        XCTAssertEqual(completion.traversalDirection, "b_to_a")
        XCTAssertEqual(completion.elapsedTimeS, 60)
        XCTAssertEqual(replay.outcome?.xp.total, 150)
        XCTAssertEqual(replay.outcome?.progression.levels.count, 3)
        XCTAssertEqual(replay.outcome?.questsCompleted, 1)

        let script = try XCTUnwrap(ReplayScript(detail: detail, locale: "de"))
        XCTAssertEqual(script.moments.first?.description, "Pass")
        XCTAssertEqual(script.moments.first?.coordinate, coordinate(8.001, 48.005))
        XCTAssertEqual(script.runs.first?.previousBestS, 64)
        XCTAssertEqual(script.runs.first?.coordinates.first, coordinate(8, 48.004))
        XCTAssertEqual(ReplayHUD.cumulativeXp(script.rewards, at: 600_000), 150)
        XCTAssertGreaterThan(script.playbackSeconds, ReplayClock.wallSeconds(600))
    }

    func testDecodesWithoutOptionalFields() throws {
        let detail = try decode(#"{"#
            + activity
            + #","activityResult":{"nearMisses":[],"fartlekCompletions":[{"fartlekName":"Legacy","completedAtTimestampMs":400000}]},"outcome":{"broken":true}}"#)
        let replay = try XCTUnwrap(detail.replay)
        XCTAssertNil(replay.outcome)
        XCTAssertNil(replay.activityResult?.events)
        XCTAssertNil(replay.activityResult?.fartlekCompletions?.first?.previousBestElapsedTimeS)
        let script = try XCTUnwrap(ReplayScript(detail: detail))
        XCTAssertTrue(script.runs.isEmpty, "a completion without a time is not a run")
        XCTAssertEqual(script.marks.map(\.kind), [.flowline])
    }

    func testDropsMalformedEntries() throws {
        let detail = try decode(#"{"#
            + activity
            + #","activityResult":{"events":[{"sourceId":"ok","activityTimestamp":1},{"nope":1},7]}}"#)
        XCTAssertEqual(detail.replay?.activityResult?.events?.map(\.sourceId), ["ok"])
    }
}

final class ReplayButtonTests: XCTestCase {
    private func state(ready: Bool = true, playing: Bool = true, ended: Bool = false, speed: Int = 1,
                       followSuspended: Bool = false) -> ReplayButton {
        ReplayButton.state(ready: ready, playing: playing, ended: ended, speed: speed, followSuspended: followSuspended)
    }

    func testOffersPlayBeforeTheReplayRuns() {
        XCTAssertEqual(state(ready: false, playing: false), .play)
        XCTAssertEqual(state(playing: false, followSuspended: true), .play)
    }

    func testShowsTheNextSpeedThenSkip() {
        XCTAssertEqual(state(speed: 1), .speed(next: 2))
        XCTAssertEqual(state(speed: 2), .speed(next: 4))
        XCTAssertEqual(state(speed: 4), .skip)
    }

    func testOffersRestartAtTheEndEvenAfterTheMapWasMoved() {
        XCTAssertEqual(state(playing: false, ended: true, followSuspended: true), .restart)
    }

    func testOffersCenterWhilePlayingWithTheMapMoved() {
        XCTAssertEqual(state(speed: 4, followSuspended: true), .center)
    }
}
