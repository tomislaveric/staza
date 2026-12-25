import SwiftUI

@main
struct StazaApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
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
                .task {
                    appDelegate.connect(container)
                    await container.bootstrap()
                }
                .onOpenURL { container.receive(fileURL: $0) }
        }
    }
}
