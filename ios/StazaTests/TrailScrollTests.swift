import QuartzCore
import SwiftUI
import XCTest
@testable import Staza

/// Scrolls through 100 invented activities with real map data and counts late frames. Not part of the normal suite, because
/// only a real iPhone gives an answer. To run it, see `features/neon-look/README.md`.
@MainActor
final class TrailScrollTests: XCTestCase {
    /// Rounds through the country around some towns, 5 to 150 km long.
    private struct Rides: HTTPTransport {
        private static let towns: [(Double, Double)] = [(52.52, 13.40), (48.14, 11.58), (50.94, 6.96), (53.55, 9.99), (51.05, 13.74), (47.38, 8.54), (48.21, 16.37)]

        static func route(_ index: Int) -> [(latitude: Double, longitude: Double)] {
            let town = towns[index % towns.count], kilometres = [6.0, 12, 25, 45, 80, 110, 150][(index / 3) % 7]
            let radius = kilometres / 7 / 111.195, count = Int(kilometres * 60), turn = Double(index)
            return (0..<count).map { step in
                let angle = Double(step) / Double(count) * 2 * .pi, wobble = 1 + 0.25 * sin(angle * 3 + turn) + 0.08 * sin(angle * 11 + turn * 2)
                return (town.0 + radius * wobble * sin(angle + turn), town.1 + radius * wobble * cos(angle + turn) / cos(town.0 * .pi / 180))
            }
        }

        private static func encode(_ line: [(latitude: Double, longitude: Double)]) -> String {
            var text = "", last = (0, 0)
            func add(_ difference: Int) {
                var value = difference < 0 ? ~(difference << 1) : difference << 1
                while value >= 0x20 {
                    text.append(Character(UnicodeScalar(UInt8((0x20 | (value & 0x1f)) + 63))))
                    value >>= 5
                }
                text.append(Character(UnicodeScalar(UInt8(value + 63))))
            }
            for place in line {
                let point = (Int((place.latitude * 1e5).rounded()), Int((place.longitude * 1e5).rounded()))
                add(point.0 - last.0)
                add(point.1 - last.1)
                last = point
            }
            return text
        }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let path = request.url!.path, body: Any
            func item(_ index: Int) -> [String: Any] {
                ["id": "\(index)", "type": "cycling", "title": "Ride \(index)", "startedAt": "2026-09-20T08:00:00Z", "distanceMeters": 42_000.0 + Double(index),
                 "durationSeconds": 7_200, "collectedCount": 0, "lightStyle": LightStyle.all[index % 4].id]
            }
            switch path {
            case "/api/activities": body = (0..<100).map(item)
            case "/api/activities/summary": body = ["count": 100, "distanceMeters": 4_200_000, "collected": 0]
            case "/api/world/lit":
                body = ["activities": (0..<100).reversed().map { ["id": "\($0)", "lightStyle": LightStyle.all[$0 % 4].id, "lines": [Self.encode(Self.route($0))], "places": [] as [Any]] }]
            case "/api/world/basemap": body = ["styleUrl": "https://tiles.openfreemap.org/styles/liberty"]
            default:
                let index = Int(path.split(separator: "/").last ?? "") ?? 0
                var detail = item(index)
                detail["replay"] = ["activity": ["route": Self.route(index).enumerated().map { ["latitude": $1.latitude, "longitude": $1.longitude, "timestampMs": Double($0) * 3_000] }]]
                body = detail
            }
            return (try JSONSerialization.data(withJSONObject: body), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    @MainActor private final class Driver: NSObject {
        let view: UIScrollView
        var speed: CGFloat = 0
        private(set) var late: [Double] = [], frames = 0
        private var last: CFTimeInterval?
        private lazy var link = CADisplayLink(target: self, selector: #selector(tick))

        init(_ view: UIScrollView) { self.view = view }
        func start() {
            link.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
        }
        func stop() { link.invalidate() }

        @objc private func tick() {
            defer { last = link.timestamp }
            guard let last else { return }
            let step = link.timestamp - last
            frames += 1
            if step > 1.0 / 60 * 1.5 { late.append(step * 1_000) }
            let end = view.contentSize.height - view.bounds.height
            if view.contentOffset.y <= 0 { speed = abs(speed) } else if view.contentOffset.y >= end { speed = -abs(speed) }
            view.contentOffset.y += speed * step
        }
    }

    /// What the system counts when it decides whether to end an app.
    private static func megabytes() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Int(info.phys_footprint / 1_048_576)
    }

    func testScrollingThroughAHundredActivities() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["TRAIL_SCROLL"] != nil else { throw XCTSkip("Only by hand, on a real iPhone") }
        let container = AppContainer(baseURL: baseURL, transport: Rides(), store: MemoryCredentialStore(makeCredentials()))
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.rootViewController = UIHostingController(rootView: NavigationStack { ActivitiesView().navigationTitle("tab.activities") }
            .environment(container).preferredColorScheme(.dark).tint(StazaColor.accent))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        // Whatever an earlier run or the app itself has kept would hide the work.
        container.trails.forget()
        await container.trails.load()
        try await Task.sleep(for: .seconds(2))
        func find(_ view: UIView) -> UIScrollView? { (view as? UIScrollView).flatMap { $0.contentSize.height > 5_000 ? $0 : nil } ?? view.subviews.lazy.compactMap(find).first }
        let view = try XCTUnwrap(find(window))
        UIApplication.shared.isIdleTimerDisabled = true
        var report = "memory at the start: \(Self.megabytes()) MB\n"
        // Slow enough that pictures are made meanwhile, then a flick, then back over kept ones.
        for (name, speed, seconds) in [("slow", 150.0, 15.0), ("medium", 700, 10), ("fast", 4_000, 10)] {
            let driver = Driver(view)
            driver.speed = speed
            driver.start()
            try await Task.sleep(for: .seconds(seconds))
            driver.stop()
            report += "\(name): \(driver.frames) frames, \(driver.late.count) late, worst \(Int(driver.late.max() ?? 0)) ms, memory \(Self.megabytes()) MB\n"
        }
        print("TRAIL SCROLL\n" + report)
        add(XCTAttachment(string: report))
        // Now a person.
        if let seconds = environment["TRAIL_SCROLL"].flatMap(Double.init) { try await Task.sleep(for: .seconds(seconds)) }
        container.trails.forget()
    }
}
