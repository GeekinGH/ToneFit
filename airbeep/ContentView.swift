import SwiftUI

@main
struct ToneFitApp: App {
    init() {
        // Install before any Airlift call so the Rust side can explain what the
        // pairing host is doing — or why it never saw a connection.
        ToneFitRustLog.install()
    }

    var body: some Scene {
        WindowGroup {
            ToneFitRootView()
        }
    }
}
