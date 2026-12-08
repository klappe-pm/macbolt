import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - Window

final class LauncherPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let model = AppModel()
    private var panel: LauncherPanel?
    private var setupWindow: NSWindow?
    private var lastHide = Date.distantPast
    private var keepOpen = false
    /// Repos and background jobs change slowly, so a full scan runs at most every 15 minutes
    /// on its own. Opening the window checks what is running if it is more than a minute old.
    private let fullScanInterval: TimeInterval = 15 * 60
    private var lastFullScan = Date.distantPast
    private var timer: Timer?
    private var keyMonitor: Any?
    private var installedShortcut = ""
    private var lastShortcutTap = Date.distantPast
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var shortcutPaused = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let index = CommandLine.arguments.firstIndex(of: "--snapshots"), index + 1 < CommandLine.arguments.count {
            Snapshots.render(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            NSApp.terminate(nil)
            return
        }
        seedConfig()
        buildMainMenu()
        model.onClose = { [weak self] focus in self?.hidePanel(returnFocus: focus) }
        model.onRefresh = { [weak self] in
            self?.scan(full: true)
            self?.installShortcut()
        }
        model.onPauseShortcut = { [weak self] paused in self?.pauseShortcut(paused) }
        model.applyAppearance()
        model.onEditFile = { [weak self] file in self?.openInTextEditor(file) }
        model.onSetup = { [weak self] in self?.showSetup() }
        model.onKeepOpen = { [weak self] keep in self?.keepOpen = keep }
        loadSettings()
        makePanel()
        let repeating = Timer.scheduledTimer(withTimeInterval: fullScanInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan(full: true) }
        }
        repeating.tolerance = 60
        timer = repeating
        scan(full: true)

        if UserDefaults.standard.bool(forKey: "onboarded") {
            showPanel()
        } else if FileManager.default.fileExists(atPath: Paths.settings.path) && UserDefaults.standard.object(forKey: "lastUsed") != nil {
            // Someone upgrading from an earlier MacBolt already chose their folders.
            UserDefaults.standard.set(true, forKey: "onboarded")
            showPanel()
        } else {
            showSetup()
        }
    }

    /// Every Dock icon click while the app is running toggles the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let setup = setupWindow, setup.isVisible {
            setup.makeKeyAndOrderFront(nil)
            return false
        }
        if let panel = panel, panel.isVisible {
            hidePanel(returnFocus: true)
        } else if Date().timeIntervalSince(lastHide) > 0.25 {
            showPanel()
        }
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(actionItem("Open MacBolt", #selector(openFromMenu)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(actionItem("Edit Commands…", #selector(editCommands)))
        menu.addItem(actionItem("Edit Settings…", #selector(editSettings)))
        menu.addItem(actionItem("Open Config Folder", #selector(openConfigFolder)))
        menu.addItem(actionItem("Run Setup Again…", #selector(setupFromMenu)))
        return menu
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        if keepOpen || model.pending != nil || model.confirmation != nil { return }
        // A menu or picker opened from the window takes key for a moment; leave the window be.
        if NSApp.keyWindow == nil && NSApp.isActive { return }
        hidePanel(returnFocus: false)
    }

    // MARK: Config

    private func seedConfig() {
        let fm = FileManager.default
        // Earlier versions were called Bolt and kept their files in a folder of that name.
        let legacy = Paths.dir.deletingLastPathComponent().appendingPathComponent("Bolt", isDirectory: true)
        if !fm.fileExists(atPath: Paths.dir.path), fm.fileExists(atPath: legacy.appendingPathComponent("settings.json").path) {
            try? fm.copyItem(at: legacy, to: Paths.dir)
        }
        try? fm.createDirectory(at: Paths.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Paths.dir.path)
        if !fm.fileExists(atPath: Paths.commands.path),
           let bundled = Bundle.main.url(forResource: "commands", withExtension: "json") {
            try? fm.copyItem(at: bundled, to: Paths.commands)
        }
        // Earlier versions wrote these readable by every account on the Mac.
        for file in [Paths.commands, Paths.settings, AppModel.workspacesFile] where fm.fileExists(atPath: file.path) {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        // Clear run scripts left over from earlier sessions.
        try? fm.removeItem(at: Paths.runDir)
        for group in ["AI Agents", "Local Dev"] { addBundledGroupOnce(group) }
    }

    /// An existing commands.json is never replaced, so a group that ships later is
    /// added to it once. Delete the group afterwards and it stays deleted.
    private func addBundledGroupOnce(_ title: String) {
        let key = "addedGroup:" + title
        if UserDefaults.standard.bool(forKey: key) { return }
        guard let bundled = Bundle.main.url(forResource: "commands", withExtension: "json"),
              let bundledData = try? Data(contentsOf: bundled),
              let bundledList = (try? JSONSerialization.jsonObject(with: bundledData)) as? [[String: Any]],
              let group = bundledList.first(where: { ($0["title"] as? String) == title }),
              let userData = try? Data(contentsOf: Paths.commands),
              var userList = (try? JSONSerialization.jsonObject(with: userData)) as? [[String: Any]] else { return }
        UserDefaults.standard.set(true, forKey: key)
        if userList.contains(where: { ($0["title"] as? String) == title }) { return }
        userList.append(group)
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let out = try? JSONSerialization.data(withJSONObject: userList, options: options) {
            try? writePrivate(out, to: Paths.commands)
        }
    }

    private func loadSettings() {
        var settings = Settings()
        if let data = try? Data(contentsOf: Paths.settings),
           let loaded = try? JSONDecoder().decode(Settings.self, from: data) {
            settings = loaded
        }
        model.apply(settings: settings)
    }

    /// Scans off the main thread. A full scan includes repos and background jobs; a quick
    /// one only what is running.
    private func scan(full: Bool) {
        if model.scanning { return }
        model.scanning = true
        if full { lastFullScan = Date() }
        let roots = model.settings.repoRoots
        let depth = model.settings.scanDepth
        let previousRepos = model.repos
        let previousJobs = model.launchJobs
        let wantWindows = model.section == .running
        Task.detached(priority: .userInitiated) {
            let repos = full ? scanRepos(roots: roots, maxDepth: depth) : previousRepos
            let jobs = full ? scanLaunchJobs() : previousJobs
            let listeners = scanListeners()
            let containers = scanContainers()
            let agents = scanAgentSessions()
            let windows = wantWindows ? scanTerminalWindows() : []
            await MainActor.run {
                self.model.setScan(repos: repos, listeners: listeners, containers: containers, agents: agents,
                                   jobs: jobs, windows: windows.isEmpty ? self.model.terminalWindows : windows)
                if self.model.scripts.isEmpty { self.model.loadScripts() }
            }
        }
    }

    // MARK: Panel

    private func makePanel() {
        let frame = NSRect(origin: .zero, size: windowSize)
        let p = LauncherPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.delegate = self
        p.onCancel = { [weak self] in
            guard let self = self else { return }
            if self.model.pending != nil { self.model.pending = nil }
            else if self.model.confirmation != nil { self.model.confirmation = nil }
            else { self.hidePanel(returnFocus: true) }
        }

        let effect = NSVisualEffectView(frame: frame)
        effect.material = .windowBackground
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 18
        effect.layer?.masksToBounds = true

        let host = NSHostingView(rootView: MainView(model: model))
        host.frame = effect.bounds
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)
        p.contentView = effect
        panel = p
    }

    /// Centered on the screen the pointer is on, inside the area the menu bar and Dock leave.
    private func anchorOrigin() -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        return NSPoint(x: (visible.midX - windowSize.width / 2).rounded(), y: (visible.midY - windowSize.height / 2).rounded())
    }

    private func showPanel() {
        guard let panel = panel else { return }
        loadSettings()
        panel.setFrameOrigin(anchorOrigin())
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        model.showCount += 1
        model.refreshDesktops()
        installShortcut()
        let stale = Date().timeIntervalSince(lastFullScan) >= fullScanInterval
        if stale || Date().timeIntervalSince(model.lastScan ?? .distantPast) > 60 { scan(full: stale) }
    }

    private func hidePanel(returnFocus: Bool) {
        guard let panel = panel, panel.isVisible else { return }
        panel.orderOut(nil)
        lastHide = Date()
        if returnFocus { NSApp.hide(nil) }
    }

    // MARK: Setup

    private func showSetup() {
        hidePanel(returnFocus: false)
        let setup = SetupModel()
        setup.onFinish = { [weak self] in
            self?.setupWindow?.close()
            self?.setupWindow = nil
            self?.loadSettings()
            self?.scan(full: true)
            self?.showPanel()
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 540),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SetupView(setup: setup))
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        setupWindow = window
    }

    // MARK: Keyboard shortcut

    /// Watches for the shortcut from settings.json: one character typed twice within 0.4
    /// seconds with no Command, Control or Option held. Seeing keys typed in other apps
    /// needs the Accessibility permission. Each key is compared and dropped; nothing is kept.
    ///
    /// A key combination such as "option+space" is registered with the system instead,
    /// which needs no permission and sees only that one combination.
    private func installShortcut() {
        let wanted = model.settings.shortcut
        if wanted == installedShortcut || shortcutPaused { return }
        removeShortcut()
        installedShortcut = wanted
        model.shortcutProblem = nil
        switch parseHotkey(wanted) {
        case .combo(let keyCode, let modifiers)?:
            registerHotKey(keyCode: keyCode, modifiers: modifiers)
        case .doubleTap(let character)?:
            watchDoubleTap(String(character))
        case nil:
            if !wanted.isEmpty { model.shortcutProblem = "settings.json has a shortcut MacBolt cannot read: " + wanted }
        }
    }

    private func removeShortcut() {
        if let monitor = keyMonitor { NSEvent.removeMonitor(monitor) }
        keyMonitor = nil
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        hotKeyRef = nil
    }

    /// While a new shortcut is recorded the old one must not fire.
    private func pauseShortcut(_ paused: Bool) {
        shortcutPaused = paused
        if paused {
            removeShortcut()
            installedShortcut = ""
        } else {
            installShortcut()
        }
    }

    private func registerHotKey(keyCode: UInt32, modifiers: UInt32) {
        if hotKeyHandler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let me = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
                guard let userData = userData else { return noErr }
                let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in delegate.togglePanel() }
                return noErr
            }, 1, &spec, me, &hotKeyHandler)
        }
        let id = EventHotKeyID(signature: OSType(0x4D42_4C54), id: 1)  // "MBLT"
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            hotKeyRef = nil
            model.shortcutProblem = "Another app already uses " + hotkeyDisplay(model.settings.shortcut) + ". Choose a different shortcut."
        }
    }

    private func togglePanel() {
        if let panel = panel, panel.isVisible { hidePanel(returnFocus: true) } else { showPanel() }
    }

    private func watchDoubleTap(_ key: String) {
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let held = event.modifierFlags.intersection([.command, .control, .option])
            let isKey = held.isEmpty && !event.isARepeat && event.charactersIgnoringModifiers == key
            Task { @MainActor in self?.shortcutKey(isKey) }
        }
    }

    private func shortcutKey(_ matched: Bool) {
        guard matched else {
            lastShortcutTap = .distantPast
            return
        }
        let now = Date()
        if now.timeIntervalSince(lastShortcutTap) > 0.4 {
            lastShortcutTap = now
            return
        }
        lastShortcutTap = .distantPast
        togglePanel()
    }

    // MARK: Menus

    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "About MacBolt", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
        appMenu.addItem(actionItem("Run Setup Again…", #selector(setupFromMenu)))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "Quit MacBolt", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        // An Edit menu makes copy, paste and select-all work in the text fields.
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu
        main.addItem(editItem)

        let goItem = NSMenuItem()
        let goMenu = NSMenu(title: "Go")
        for (index, section) in Section.allCases.filter({ $0 != .settings }).enumerated() {
            let item = actionItem(section.rawValue, #selector(goToSection(_:)))
            item.keyEquivalent = String(index + 1)
            item.representedObject = section.rawValue
            goMenu.addItem(item)
        }
        let settingsItem = actionItem("Settings", #selector(goToSection(_:)))
        settingsItem.keyEquivalent = ","
        settingsItem.representedObject = Section.settings.rawValue
        goMenu.addItem(settingsItem)
        goMenu.addItem(NSMenuItem.separator())
        let searchAll = actionItem("Search Everything", #selector(searchEverything))
        searchAll.keyEquivalent = "k"
        goMenu.addItem(searchAll)
        let find = actionItem("Find", #selector(findInSection))
        find.keyEquivalent = "f"
        goMenu.addItem(find)
        let rescan = actionItem("Scan Again", #selector(scanAgain))
        rescan.keyEquivalent = "r"
        goMenu.addItem(rescan)
        goItem.submenu = goMenu
        main.addItem(goItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let appearanceItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "Appearance")
        for choice in Appearance.allCases {
            let item = actionItem(choice.rawValue, #selector(chooseAppearance(_:)))
            item.representedObject = choice.rawValue
            appearanceMenu.addItem(item)
        }
        appearanceItem.submenu = appearanceMenu
        viewMenu.addItem(appearanceItem)
        viewItem.submenu = viewMenu
        main.addItem(viewItem)
        NSApp.mainMenu = main
    }

    private func actionItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openFromMenu() { showPanel() }

    /// Menu shortcuts do nothing while a run or stop card waits for an answer.
    private var overlayOpen: Bool { model.pending != nil || model.confirmation != nil }

    @objc private func goToSection(_ sender: NSMenuItem) {
        guard !overlayOpen, let name = sender.representedObject as? String, let section = Section(rawValue: name) else { return }
        model.section = section
    }

    @objc private func searchEverything() {
        guard !overlayOpen else { return }
        model.section = .home
        model.focusRequest += 1
    }

    @objc private func findInSection() {
        guard !overlayOpen else { return }
        if ![.home, .projects, .commands, .background].contains(model.section) { model.section = .home }
        model.focusRequest += 1
    }

    @objc private func scanAgain() { model.onRefresh() }

    @objc private func chooseAppearance(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let choice = Appearance(rawValue: name) else { return }
        model.appearance = choice
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(chooseAppearance(_:)) {
            item.state = (item.representedObject as? String) == model.appearance.rawValue ? .on : .off
        }
        if item.action == #selector(goToSection(_:)) {
            item.state = (item.representedObject as? String) == model.section.rawValue ? .on : .off
        }
        return true
    }
    @objc private func setupFromMenu() { showSetup() }
    @objc private func editCommands() { openInTextEditor(Paths.commands) }
    @objc private func editSettings() { openInTextEditor(Paths.settings) }
    @objc private func openConfigFolder() { NSWorkspace.shared.open(Paths.dir) }

    private func openInTextEditor(_ file: URL) {
        hidePanel(returnFocus: false)
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([file], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }
}

// MARK: - Entry point

@main
enum BoltMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
