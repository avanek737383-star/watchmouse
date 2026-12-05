import SwiftUI
import WatchKit

@main
struct WatchMouseRemoteApp: App {
    @StateObject private var udpClient = UDPClient()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(udpClient)
                .onAppear {
                    // Prevent watchOS screen from sleeping mid-swipe
                    WKExtension.shared().isAutorotating = false
                }
        }
    }
}
