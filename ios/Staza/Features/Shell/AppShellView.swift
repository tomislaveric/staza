import SwiftUI

enum AppTab: Hashable, CaseIterable {
    /// `world` is the Explore map. The lit world has the place of Progress, whose screen (`ProgressView_`)
    /// is hidden for now and not deleted.
    case home, world, skillAtlas, litWorld, more

    var title: LocalizedStringKey {
        switch self {
        case .home: "tab.home"
        case .world: "tab.world"
        case .skillAtlas: "tab.skillAtlas"
        case .litWorld: "tab.litWorld"
        case .more: "tab.more"
        }
    }

    var showsAddActivity: Bool { self == .home }

    var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .world: "map.fill"
        case .skillAtlas: "point.3.connected.trianglepath.dotted"
        case .litWorld: "globe.europe.africa.fill"
        case .more: "person.crop.circle.fill"
        }
    }
}

/// System `TabView`; each tab owns a `NavigationStack` with an Add Activity action.
struct AppShellView: View {
    @State private var selection: AppTab = .home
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
                        .toolbar {
                            // Only on Home; maps and the atlas keep their top bar for their own controls.
                            if tab.showsAddActivity {
                                ToolbarItem(placement: .primaryAction) {
                                    Button { isAddingActivity = true } label: {
                                        Label("action.addActivity", systemImage: "plus")
                                            .fontWeight(.semibold)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .buttonBorderShape(.circle)
                                    .tint(StazaColor.accent)
                                    .foregroundStyle(StazaColor.onAccent)
                                    .accessibilityIdentifier("addActivityButton")
                                }
                            }
                        }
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
        .fullScreenCover(item: $importedRide, onDismiss: showWorld) { ImportedRideView(activity: $0) }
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
        selection = .litWorld
        if container.pendingImport != nil { isAddingActivity = true }
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView(onSelectTab: { selection = $0 }, onAddActivity: { isAddingActivity = true })
        case .world: WorldView()
        case .skillAtlas: SkillAtlasView()
        case .litWorld: LitWorldView(onAddActivity: { isAddingActivity = true })
        case .more: MoreView()
        }
    }
}

#Preview { AppShellView().environment(AppContainer()).preferredColorScheme(.dark) }
