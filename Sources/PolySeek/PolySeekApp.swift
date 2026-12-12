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
        .handlesExternalEvents(matching: [])     // polyseek://-links må ikke åbne et nyt vindue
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
    weak var model: AppModel? {
        didSet { flushLinks() }
    }
    /// links, der kommer før vinduet og modellen er klar (fx når appen startes af et link)
    private var pendingLinks: [PolySeekLink] = []
    /// hovedvinduet – huskes, så det kan hentes frem, også når det er skjult med ⌘W
    private var mainWindow: NSWindow?

    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            Self.lockWindows()
            self.minimizeInsteadOfClose()
        }
        // ⌘W skjuler vinduet (alt kører videre) – ⌘M minimerer – kun ⌘Q afslutter
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == .command, event.charactersIgnoringModifiers?.lowercased() == "w" else { return event }
            guard let w = NSApp.keyWindow else { return event }
            if w.sheetParent != nil || w.attachedSheet != nil { return event }   // lad settings-arket være i fred
            // skjul hele appen (som ⌘H) – macOS henter den altid frem igen ved klik i dock'en
            NSApp.hide(nil)
            return nil
        }
    }

    /// den røde knap skjuler også vinduet, så søgning og hentninger bevares
    private func minimizeInsteadOfClose() {
        for w in NSApp.windows where w.canBecomeMain {
            mainWindow = w
            if let b = w.standardWindowButton(.closeButton) {
                b.target = self
                b.action = #selector(minimizeWindow(_:))
            }
        }
    }

    @objc private func minimizeWindow(_ sender: NSButton) {
        NSApp.hide(nil)
    }

    /// klik på ikonet i dock'en henter vinduet frem igen
    /// polyseek://search og polyseek://add fra discogs-udvidelsen
    func application(_ application: NSApplication, open urls: [URL]) {
        let links = urls.compactMap(PolySeekLink.init)
        guard !links.isEmpty else { return }
        pendingLinks += links
        flushLinks()
    }

    private func flushLinks() {
        guard let model = model, !pendingLinks.isEmpty else { return }
        let links = pendingLinks
        pendingLinks = []
        var searched = false
        for link in links {
            model.handle(link)
            if link.action == .search { searched = true }
        }
        if searched {
            showMainWindow()
        } else {
            // "+ list": læg på listen og giv fokus tilbage til browseren
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { NSApp.hide(nil) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false            // vi har selv vist vinduet – swiftui skal ikke lave et nyt
    }

    private func showMainWindow() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        guard let w = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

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
