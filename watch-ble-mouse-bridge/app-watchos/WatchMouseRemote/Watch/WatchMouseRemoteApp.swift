import SwiftUI
import WatchKit

@main
struct WatchMouseRemoteApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var mouseClient = HTTPMouseClient()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(mouseClient)
                .onAppear {
                    mouseClient.setForegroundActive(scenePhase == .active)
                    // Keep orientation stable; this does not disable watchOS display sleep.
                    WKExtension.shared().isAutorotating = false
                }
                .onChange(of: scenePhase) { phase in
                    mouseClient.setForegroundActive(phase == .active)
                }
        }
    }
}
