import AppKit
import SwiftUI
import Combine

final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    private var downPoint: NSPoint?
    private var downOrigin: NSPoint = .zero
    private var dragging = false

    /// Manual dragging: SwiftUI content swallows mouse events, so move the window here.
    /// Clicks without movement still reach SwiftUI (expand/collapse).
    override func sendEvent(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown:
            downPoint = NSEvent.mouseLocation; downOrigin = frame.origin; dragging = false
        case .leftMouseDragged:
            if let p = downPoint {
                let m = NSEvent.mouseLocation
                if !dragging && hypot(m.x - p.x, m.y - p.y) > 3 { dragging = true }
                if dragging { setFrameOrigin(NSPoint(x: downOrigin.x + m.x - p.x, y: downOrigin.y + m.y - p.y)); return }
            }
        case .leftMouseUp:
            downPoint = nil
            if dragging { dragging = false; saveFrame(usingName: "AIUsageWidgetPanel"); return }
        default: break
        }
        super.sendEvent(e)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    let license = LicenseManager()
    let claudeState = ProviderState(.claude, staleAfter: 30 * 60)   // updates only while Claude Code runs
    let codexState = ProviderState(.codex, staleAfter: 12 * 60)     // polled every 5 min
    lazy var claudeSource = ClaudeSource(state: claudeState)
    lazy var codexSource = CodexSource(state: codexState)
    var panel: WidgetPanel!
    var statusItem: NSStatusItem!
    var settingsWindow: NSWindow?
    var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ n: Notification) {
        settings.applyTheme()
        settings.applyLoginItem()
        if ClaudeBridge.isInstalled { ClaudeBridge.deployBinary() }  // keep bridge binary current
        buildPanel()
        buildStatusItem()
        claudeSource.start()
        codexSource.start()

        settings.$alwaysOnTop.sink { [weak self] v in self?.panel.level = v ? .floating : .normal }.store(in: &bag)
        settings.$widgetVisible.sink { [weak self] v in
            guard let self else { return }
            if v { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
            statusItem.menu?.item(withTag: 1)?.title = v ? "Hide Widget" : "Show Widget"
        }.store(in: &bag)
        settings.$previewMode.sink { [weak self] v in self?.statusItem.menu?.item(withTag: 2)?.state = v ? .on : .off }.store(in: &bag)
    }

    /// Re-opening the app (Finder/Dock/`open`) brings the widget back even if the menu-bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.widgetVisible = true; panel.orderFrontRegardless(); return false
    }

    func applicationWillTerminate(_ n: Notification) { codexSource.stop() }

    func buildPanel() {
        let root = WidgetRoot(claude: claudeState, codex: codexState, onHide: { [weak self] in self?.settings.widgetVisible = false },
                              onOpenSettings: { [weak self] in self?.openSettings() })
            .environmentObject(settings).environmentObject(license)
            .contextMenu {
                Button("Settings…") { [weak self] in self?.openSettings() }
                Button("Refresh Now") { [weak self] in self?.refresh() }
                Button("Hide Widget") { [weak self] in self?.settings.widgetVisible = false }
            }
        let host = NSHostingController(rootView: root)
        host.sizingOptions = [.preferredContentSize]
        panel = WidgetPanel(contentRect: NSRect(x: 200, y: 600, width: 260, height: 140),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentViewController = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setFrameAutosaveName("AIUsageWidgetPanel")   // persists position across restarts
        panel.level = settings.alwaysOnTop ? .floating : .normal
    }

    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "AIUsageWidgetStatusItem"
        statusItem.isVisible = true
        if let b = statusItem.button {
            let img = Bundle.main.image(forResource: "MenuIcon") ?? NSImage(systemSymbolName: "gauge.with.dots.needle.67percent", accessibilityDescription: nil)
            img?.isTemplate = true
            img?.size = NSSize(width: 18, height: 18)
            img?.accessibilityDescription = "Meterly"
            b.image = img
        }
        let m = NSMenu()
        let toggle = NSMenuItem(title: "Hide Widget", action: #selector(toggleWidget), keyEquivalent: "")
        toggle.tag = 1; m.addItem(toggle)
        m.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        m.addItem(NSMenuItem(title: "Refresh Now", action: #selector(refresh), keyEquivalent: "r"))
        let prev = NSMenuItem(title: "Preview Mode (sample data)", action: #selector(togglePreview), keyEquivalent: "")
        prev.tag = 2; m.addItem(prev)
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit Meterly", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for i in m.items where i.action != #selector(NSApplication.terminate(_:)) { i.target = self }
        statusItem.menu = m
    }

    @objc func toggleWidget() { settings.widgetVisible.toggle() }
    @objc func togglePreview() { settings.previewMode.toggle() }
    @objc func refresh() { claudeSource.load(); codexSource.refresh() }

    @objc func openSettings() {
        if settingsWindow == nil {
            let v = SettingsView(claude: claudeState, codex: codexState, onRefresh: { [weak self] in self?.refresh() })
                .environmentObject(settings).environmentObject(license)
            let w = NSWindow(contentViewController: NSHostingController(rootView: v))
            w.title = "Meterly Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

@main
struct Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = MainActor.assumeIsolated { AppDelegate() }
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
