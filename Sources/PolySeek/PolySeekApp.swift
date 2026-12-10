import SwiftUI
import AppKit

@main
struct PolySeekApp: App {
    /// samme vinduesstørrelse som polyplay
    static let size = CGSize(width: 960, height: 800)

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("poly seek") {
            ContentView()
                .environmentObject(model)
                .frame(width: Self.size.width, height: Self.size.height)
                .preferredColorScheme(.light)
                .onAppear { appDelegate.model = model }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button("settings …") { model.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { Self.lockWindows() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        // stop motoren, så den ikke bliver kørende i baggrunden
        model?.shutdown()
    }

    /// fast vinduesstørrelse som i polyplay (virker også på macOS 12)
    static func lockWindows() {
        for w in NSApp.windows where w.isVisible && w.canBecomeMain {
            w.styleMask.remove(.resizable)
            w.setContentSize(NSSize(width: PolySeekApp.size.width, height: PolySeekApp.size.height))
            w.collectionBehavior.insert(.fullScreenNone)
        }
    }
}
