import SwiftUI

@main
struct DataLeashApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(model)
        } label: {
            MenuBarLabel()
                .environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Window("DataLeash", id: "main") {
            MainView()
                .environmentObject(model)
                .frame(minWidth: 860, minHeight: 580)
        }
        .defaultSize(width: 980, height: 660)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in AppModel.shared.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.saveNow() }
        Thread.sleep(forTimeInterval: 0.3)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in AppModel.shared.openMainWindow() }
        return true
    }
}

/// Icona e consumo mostrati nella barra dei menu.
struct MenuBarLabel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var didSetup = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            if model.settings.menuBarMetric == .speed {
                Text("↓\(Bytes.rateShort(model.rateIn)) ↑\(Bytes.rateShort(model.rateOut))")
                    .monospacedDigit()
            } else if let value = model.menuBarValue() {
                Text(Bytes.short(value))
                    .monospacedDigit()
            }
        }
        .onAppear(perform: setup)
    }

    private var symbol: String {
        if model.limitBlocking { return "hand.raised.circle.fill" }
        if model.health != .ok { return "exclamationmark.circle" }
        return model.isActive ? "shield.lefthalf.filled" : "shield"
    }

    private func setup() {
        guard !didSetup else { return }
        didSetup = true
        model.openWindowAction = { openWindow(id: "main") }
        model.start()
        if !model.settings.onboardingDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
}
