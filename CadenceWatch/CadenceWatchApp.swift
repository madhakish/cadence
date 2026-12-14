import SwiftUI

@main
struct CadenceWatchApp: App {
    @StateObject private var model = WatchSessionModel()

    @ViewBuilder private var rootView: some View {
        #if DEBUG
        if model.isFixture && ProcessInfo.processInfo.arguments.contains("--watch-fixture-large-text") {
            ContentView().dynamicTypeSize(.xxxLarge)
        } else {
            ContentView()
        }
        #else
        ContentView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            rootView
                .environmentObject(model)
                .environmentObject(model.recorder)
                .environmentObject(model.motion)
                .task { if !model.isFixture { WatchLink.shared.activate(model) } }
        }
    }
}
