import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let statusItemAutosaveName = "DataStock"
    private let legacyStatusItemName = "Item-0"
    private let store = DataStore()
    private let chromeState = WindowChromeState()
    private let openWindowOnLaunch: Bool
    private var scheduler: Scheduler?
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var toolbarDelegate: TitleToolbarDelegate?
    private var languageObserver: NSObjectProtocol?

    init(openWindowOnLaunch: Bool = true) {
        self.openWindowOnLaunch = openWindowOnLaunch
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMainMenu()
        observeLanguageChanges()
        LaunchAtLoginManager.cleanupLegacyRegistration()
        store.settings.launchAtLogin = LaunchAtLoginManager.isEnabled
        scheduler = Scheduler(store: store)
        scheduler?.start()
        makeStatusItemVisibleInPreferences()
        configureStatusItem()

        if openWindowOnLaunch {
            showMainWindow()
        } else {
            updateActivationPolicyForWindowState()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !isStatusItemUsable
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduler?.stop()
        store.save()
    }

    private var isStatusItemUsable: Bool {
        guard let statusItem else { return false }
        return statusItem.isVisible && statusItem.button != nil
    }

    private var hasVisibleMainWindow: Bool {
        window?.isVisible == true
    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "DataStock")

        appMenu.addItem(NSMenuItem(title: L10n.text(.appOpen), action: #selector(showMainWindowAction), keyEquivalent: "o", target: self))
        appMenu.addItem(NSMenuItem(title: L10n.text(.showMenuBarIcon), action: #selector(showStatusItemAction), keyEquivalent: "r", target: self))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L10n.text(.appQuit), action: #selector(quitAction), keyEquivalent: "q", target: self))

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = statusItemAutosaveName
        item.behavior = [.terminationOnRemoval]
        item.isVisible = true

        if let button = item.button {
            button.image = NSImage(systemSymbolName: "externaldrive.badge.plus", accessibilityDescription: "DataStock")
            button.image?.isTemplate = true
            button.toolTip = "DataStock"
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func showStatusItem() {
        makeStatusItemVisibleInPreferences()

        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.configureStatusItem()
        }
    }

    private func makeStatusItemVisibleInPreferences() {
        let statusItemNames = [statusItemAutosaveName, legacyStatusItemName]
        let domains: [(UserDefaults?, CFString)] = [
            (.standard, (Bundle.main.bundleIdentifier ?? "com.maximejansen.DataStock") as CFString),
            (UserDefaults(suiteName: "com.apple.systemuiserver"), "com.apple.systemuiserver" as CFString),
            (UserDefaults(suiteName: "com.apple.controlcenter"), "com.apple.controlcenter" as CFString)
        ]

        for (defaults, domainName) in domains {
            for itemName in statusItemNames {
                defaults?.set(true, forKey: "NSStatusItem Visible \(itemName)")
                CFPreferencesSetAppValue("NSStatusItem Visible \(itemName)" as CFString, kCFBooleanTrue, domainName)
            }
            defaults?.synchronize()
            CFPreferencesAppSynchronize(domainName)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let title = NSMenuItem(title: "DataStock", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: store.t(.appOpen), action: #selector(showMainWindowAction), keyEquivalent: "", target: self))
        menu.addItem(NSMenuItem(title: store.t(.syncAllNow), action: #selector(syncAllAction), keyEquivalent: "", target: self))

        if !store.jobs.isEmpty {
            menu.addItem(.separator())
            for job in store.jobs {
                let item = NSMenuItem(title: store.t(.syncJobFormat, job.name), action: #selector(syncJobAction(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = job.id.uuidString
                item.isEnabled = job.canRun && !store.runningJobIDs.contains(job.id)
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let loginItem = NSMenuItem(
            title: store.t(.launchAtLoginStatusFormat, LaunchAtLoginManager.statusText(language: store.language)),
            action: #selector(toggleLaunchAtLoginAction),
            keyEquivalent: ""
        )
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: store.t(.showMenuBarIcon), action: #selector(showStatusItemAction), keyEquivalent: "", target: self))
        menu.addItem(NSMenuItem(title: store.t(.appQuit), action: #selector(quitAction), keyEquivalent: "", target: self))
    }

    @objc private func showMainWindowAction() {
        showMainWindow()
    }

    @objc private func syncAllAction() {
        store.runAll()
    }

    @objc private func syncJobAction(_ sender: NSMenuItem) {
        guard let rawID = sender.representedObject as? String,
              let id = UUID(uuidString: rawID) else { return }
        store.run(jobID: id)
    }

    @objc private func toggleLaunchAtLoginAction() {
        store.setLaunchAtLogin(!LaunchAtLoginManager.isEnabled)
    }

    @objc private func showStatusItemAction() {
        showStatusItem()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func showMainWindow() {
        setActivationPolicy(.regular)

        if window == nil {
            let rootView = DataStockRootView(store: store, chromeState: chromeState)
            let hostingView = NSHostingView(rootView: rootView)
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1060, height: 700),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            newWindow.title = "DataStock"
            newWindow.titleVisibility = .hidden
            newWindow.titlebarAppearsTransparent = true
            if #available(macOS 11.0, *) {
                newWindow.toolbarStyle = .unifiedCompact
            }
            newWindow.delegate = self
            newWindow.isReleasedWhenClosed = false
            newWindow.minSize = NSSize(width: 900, height: 580)
            newWindow.contentView = hostingView
            configureWindowButtons(for: newWindow)
            configureToolbar(for: newWindow)
            window = newWindow
        }

        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func updateActivationPolicyForWindowState() {
        setActivationPolicy(hasVisibleMainWindow ? .regular : .accessory)
    }

    private func setActivationPolicy(_ policy: NSApplication.ActivationPolicy) {
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }

    private func observeLanguageChanges() {
        languageObserver = NotificationCenter.default.addObserver(
            forName: .dataStockLanguageDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.configureMainMenu()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow,
              closingWindow === window else {
            return
        }

        if !isStatusItemUsable {
            NSApp.terminate(nil)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.updateActivationPolicyForWindowState()
            }
        }
    }

    private func configureWindowButtons(for window: NSWindow) {
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for type in buttons {
            guard let button = window.standardWindowButton(type) else { continue }
            button.controlSize = .regular
        }
    }

    private func configureToolbar(for window: NSWindow) {
        let delegate = TitleToolbarDelegate(chromeState: chromeState, store: store)
        let toolbar = NSToolbar(identifier: "DataStockToolbar")
        toolbar.delegate = delegate
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.showsBaselineSeparator = false
        toolbarDelegate = delegate
        window.toolbar = toolbar
    }
}

private final class TitleToolbarDelegate: NSObject, NSToolbarDelegate {
    private let chromeState: WindowChromeState
    private let store: DataStore
    private let titleIdentifier = NSToolbarItem.Identifier("DataStockTitleItem")

    init(chromeState: WindowChromeState, store: DataStore) {
        self.chromeState = chromeState
        self.store = store
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [titleIdentifier, .flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [titleIdentifier, .flexibleSpace]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard itemIdentifier == titleIdentifier else { return nil }

        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        let view = NSHostingView(rootView: TitleBarAccessoryView(chromeState: chromeState, store: store))
        view.frame = NSRect(x: 0, y: 0, width: 220, height: 28)
        item.view = view
        return item
    }
}

private extension NSMenuItem {
    convenience init(title: String, action: Selector?, keyEquivalent: String, target: AnyObject?) {
        self.init(title: title, action: action, keyEquivalent: keyEquivalent)
        self.target = target
    }
}
