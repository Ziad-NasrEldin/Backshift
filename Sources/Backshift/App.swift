import AppKit
import Combine
import SwiftUI

enum AppWindow: String { case settings, welcome }

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var windows: [AppWindow: NSWindow] = [:]
    private var watching: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggleMenu)
        Preferences.shared.$enabled.combineLatest(Engine.shared.$isTrusted)
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled, trusted in
                self?.statusItem.button?.image = Mark.statusImage(enabled: enabled && trusted)
            }
            .store(in: &watching)

        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: MenuPanel { [weak self] in self?.open($0) })

        Engine.shared.start()

        // `open -a Backshift --args -show settings` opens a window directly.
        switch UserDefaults.standard.string(forKey: "show") {
        #if DEBUG
        case "panel":
            let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = NSHostingView(rootView: MenuPanel { _ in }.background(Color(nsColor: .windowBackgroundColor)))
            window.setContentSize(window.contentView!.fittingSize)
            window.orderFrontRegardless()
            snapshot(window)
        #endif
        case "menu": DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.toggleMenu() }
        case let name?: AppWindow(rawValue: name).map(open)
        case nil: if !Preferences.shared.welcomed { open(.welcome) }
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { open(Preferences.shared.welcomed ? .settings : .welcome) }
        return true
    }

    @objc private func toggleMenu() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func open(_ kind: AppWindow) {
        popover.performClose(nil)
        if windows[kind] == nil {
            let window = NSWindow(
                contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = kind == .settings ? "Backshift Settings" : "Welcome to Backshift"
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.delegate = self
            let view: AnyView = switch kind {
            case .settings:
                AnyView(SettingsView(
                    page: .init(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .general,
                    open: { [weak self] in self?.open($0) }))
            case .welcome:
                AnyView(WelcomeView(
                    step: .init(rawValue: UserDefaults.standard.integer(forKey: "step")) ?? .hello,
                    close: { [weak window] in window?.close() }))
            }
            let host = NSHostingView(rootView: view)
            host.safeAreaRegions = [] // the views leave room for the title bar themselves
            window.contentView = host
            window.setContentSize(kind == .settings ? SettingsView.size : WelcomeView.size)
            window.center()
            windows[kind] = window
        }
        // A menu bar app has no Dock icon, but while a window is open people expect one.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        windows[kind]?.makeKeyAndOrderFront(nil)
        #if DEBUG
        snapshot(windows[kind])
        #endif
    }

    #if DEBUG
    /// `-snapshot out.png` draws the window into a file and quits. For reviewing the design.
    private func snapshot(_ window: NSWindow?) {
        guard let path = UserDefaults.standard.string(forKey: "snapshot"), let view = window?.contentView else { return }
        window?.appearance = NSAppearance(named: UserDefaults.standard.bool(forKey: "dark") ? .darkAqua : .aqua)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
            NSApp.terminate(nil)
        }
    }
    #endif

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== closing }
        if windows.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    /// Without an Edit menu, Copy and Paste don't work in the app's own text fields.
    private static func mainMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        add("Backshift", [("Quit Backshift", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [
            ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
            ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        return bar
    }
}
