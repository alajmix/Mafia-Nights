import SwiftUI

@main
struct MafiaNightsApp: App {
    @StateObject var app = AppState()        // create the shared app state

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)      // inject it for all child views
        }
    }
}
