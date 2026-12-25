import SwiftUI

enum AppTab: Hashable, CaseIterable {
    case world, activities, profile

    var title: LocalizedStringKey {
        switch self {
        case .world: "tab.world"
        case .activities: "tab.activities"
        case .profile: "tab.profile"
        }
    }

    var systemImage: String {
        switch self {
        case .world: "globe.europe.africa.fill"
        case .activities: "point.topleft.down.to.point.bottomright.curvepath"
        case .profile: "person.crop.circle.fill"
        }
    }
}

/// System `TabView`; each tab owns a `NavigationStack`.
struct AppShellView: View {
    @State private var selection: AppTab = .world
    @Environment(AppContainer.self) private var container
    @Environment(\.scenePhase) private var scenePhase
    /// Set while the sheet for adding is open.
    @State private var adding: AddActivityView.Start?
    /// True until the sheet is gone; only then can the overlay appear.
    @State private var isAddSheetUp = false

    /// Always the same identity, so the cover stays when one route follows another.
    private struct Shown: Identifiable {
        let id = "overlay"
        let route: ActivityOverlay.Route
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                NavigationStack {
                    content(for: tab)
                        .navigationTitle(tab.title)
                        .toolbarBackground(StazaColor.canvas, for: .navigationBar)
                }
                .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                .tag(tab)
            }
        }
        .tint(StazaColor.accent)
        .sheet(item: $adding, onDismiss: { isAddSheetUp = false }) { start in
            AddActivityView(start: start)
                .onAppear { isAddSheetUp = true }
                .presentationBackground(StazaColor.canvas)
                .presentationCornerRadius(StazaRadius.panel)
        }
        .onChange(of: container.overlay.current) { _, route in
            if route != nil { adding = nil }
        }
        .fullScreenCover(item: shown) { ActivityOverlayView(route: $0.route, onShowWorld: showWorld) }
        .task(id: container.dataRevision) { _ = await container.newActivities.load() }
        .task(id: container.dataRevision) { await container.trails.load() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // What arrived while the app was away is missing on every screen, not only on the card.
            Task { if await container.newActivities.load() { container.playerDataChanged() } }
        }
    }

    private var shown: Binding<Shown?> {
        Binding {
            adding != nil || isAddSheetUp ? nil : container.overlay.current.map(Shown.init)
        } set: {
            if $0 == nil { closeOverlay() }
        }
    }

    private func closeOverlay() {
        container.overlay.close()
        container.playerDataChanged()
    }

    private func showWorld(_ activityId: String) {
        container.litWorldFocus = WorldFocus(activity: activityId)
        selection = .world
        closeOverlay()
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .world: LitWorldView(onAddActivity: { adding = $0 })
        case .activities:
            ActivitiesView(onAddActivity: { adding = .choice })
        case .profile: ProfileView(onAddActivity: { adding = .choice })
        }
    }
}

#Preview { AppShellView().environment(AppContainer()).preferredColorScheme(.dark) }
