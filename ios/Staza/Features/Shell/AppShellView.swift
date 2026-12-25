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
        case .activities: "list.bullet.rectangle.fill"
        case .profile: "person.crop.circle.fill"
        }
    }
}

/// System `TabView`; each tab owns a `NavigationStack`.
struct AppShellView: View {
    @State private var selection: AppTab = .world
    @Environment(AppContainer.self) private var container
    @Environment(\.scenePhase) private var scenePhase
    @State private var isAddingActivity = false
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
        .sheet(isPresented: $isAddingActivity, onDismiss: { isAddSheetUp = false }) {
            AddActivityView()
                .onAppear { isAddSheetUp = true }
                .presentationBackground(StazaColor.canvas)
                .presentationCornerRadius(StazaRadius.panel)
        }
        .onChange(of: container.overlay.current) { _, route in
            if route != nil { isAddingActivity = false }
        }
        .fullScreenCover(item: shown) { ActivityOverlayView(route: $0.route, onShowWorld: showWorld) }
        .task(id: container.dataRevision) { _ = await container.newActivities.load() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // What arrived while the app was away is missing on every screen, not only on the card.
            Task { if await container.newActivities.load() { container.playerDataChanged() } }
        }
    }

    private var shown: Binding<Shown?> {
        Binding {
            isAddingActivity || isAddSheetUp ? nil : container.overlay.current.map(Shown.init)
        } set: {
            if $0 == nil { closeOverlay() }
        }
    }

    private func closeOverlay() {
        container.overlay.close()
        container.playerDataChanged()
    }

    private func showWorld(_ activityId: String) {
        container.litWorldFocus = activityId
        selection = .world
        closeOverlay()
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .world: LitWorldView(onAddActivity: { isAddingActivity = true })
        case .activities:
            ActivitiesView(onAddActivity: { isAddingActivity = true })
        case .profile: ProfileView()
        }
    }
}

#Preview { AppShellView().environment(AppContainer()).preferredColorScheme(.dark) }
