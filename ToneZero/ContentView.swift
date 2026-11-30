import SwiftUI

@main
struct ToneZeroApp: App {
    init() {
        // Install before any Airlift call so the Rust side can explain what the
        // pairing host is doing — or why it never saw a connection.
        ToneZeroRustLog.install()
    }

    var body: some Scene {
        WindowGroup {
            ToneZeroRootView()
        }
    }
}
