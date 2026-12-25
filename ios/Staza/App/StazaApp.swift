import SwiftUI

@main
struct StazaApp: App {
    @State private var container = AppContainer()

    // Before any map exists: MapLibre reads its network setup only once.
    init() { LitWorldTiles.register() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(container)
                .environment(container.authState)
                .tint(StazaColor.accent)
                .preferredColorScheme(.dark)
                .task { await container.bootstrap() }
                .onOpenURL { container.receive(fileURL: $0) }
        }
    }
}
