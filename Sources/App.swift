import AppKit
import SwiftUI

@main
struct PadLabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var state = AppState.shared

    var body: some Scene {
        Window("PadLab", id: "main") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 1020, minHeight: 700)
        }
        .windowResizability(.contentMinSize)

        MenuBarExtra("PadLab", systemImage: "keyboard.badge.ellipsis") {
            MenuContent().environmentObject(state)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.clearKeyMappings()
        AppState.shared.lighting.stopAnimations()
    }
}

struct MenuContent: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open PadLab") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        ForEach(DeviceKind.allCases) { kind in
            Text("\(kind.name): \(state.connected.contains(kind) ? "connected" : "not connected")")
        }
        Divider()
        Button("Reapply keys and lighting") { state.reapplyAll() }
        Button("Quit PadLab") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
