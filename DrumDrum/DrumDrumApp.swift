import SwiftUI

@main
struct DrumDrumApp: App {
    @StateObject private var machine = DrumMachine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(machine)
        }
    }
}
