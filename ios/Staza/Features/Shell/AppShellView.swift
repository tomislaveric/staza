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
    @State private var isAddingActivity = false
    @State private var importedRide: ActivityHistoryItem?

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
        .sheet(isPresented: $isAddingActivity, onDismiss: showImportedRide) {
            AddActivityView()
                .presentationBackground(StazaColor.canvas)
                .presentationCornerRadius(StazaRadius.panel)
        }
        // Upload, video, world: the import closes its sheet, the ride lights up, then the map shows it.
        .onChange(of: container.importedRide) { _, ride in
            if ride != nil { isAddingActivity = false }
        }
        .fullScreenCover(item: $importedRide, onDismiss: showWorld) { ActivityRideView(activity: $0) {} }
        .onChange(of: container.pendingImport, initial: true) { _, pending in
            // During a light ride a shared file waits until the ride is closed.
            if pending != nil, importedRide == nil, container.importedRide == nil { isAddingActivity = true }
        }
    }

    private func showImportedRide() {
        guard let ride = container.importedRide else { return }
        container.importedRide = nil
        container.litWorldFocus = ride.id
        importedRide = ride
    }

    private func showWorld() {
        selection = .world
        if container.pendingImport != nil { isAddingActivity = true }
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .world: LitWorldView(onAddActivity: { isAddingActivity = true })
        case .activities:
            ActivitiesView(onAddActivity: { isAddingActivity = true }) { activity in
                container.litWorldFocus = activity.id
                selection = .world
            }
        case .profile: ProfileView()
        }
    }
}

#Preview { AppShellView().environment(AppContainer()).preferredColorScheme(.dark) }
