import AppKit
import SwiftUI

// MARK: - Sections

enum Section: String, CaseIterable, Identifiable {
    case home = "Home"
    case projects = "Projects"
    case commands = "Commands"
    case running = "Running"
    case background = "Background"
    case workspaces = "Workspaces"
    case settings = "Settings"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: return "bolt.fill"
        case .projects: return "folder.fill"
        case .commands: return "terminal.fill"
        case .running: return "dot.radiowaves.left.and.right"
        case .background: return "gearshape.2.fill"
        case .workspaces: return "rectangle.3.group.fill"
        case .settings: return "slider.horizontal.3"
        }
    }

    var subtitle: String {
        switch self {
        case .home: return "What is running, and your recent projects"
        case .projects: return "Every git project in your folders, and what each can run"
        case .commands: return "Your command library, run in the project you choose"
        case .running: return "Local servers, containers, agents and terminal windows"
        case .background: return "Jobs macOS starts and keeps running for you"
        case .workspaces: return "Which Desktop each project opens on, and what opens with it"
        case .settings: return "Folders, apps, shortcut and files"
        }
    }
}

/// One runnable entry from commands.json.
struct CommandItem: Identifiable, Hashable {
    let id: String
    let title: String
    let category: String
    let symbol: String
    let command: String
    let danger: Bool
    let report: Bool
}

/// The card that asks for placeholder values or confirms a risky command.
struct PendingRun: Identifiable {
    let id = UUID()
    let title: String
    let template: String
    let fields: [String]
    let danger: Bool
    let report: Bool
}

/// One line in the search on Home: a project, a script, a command or a section.
struct QuickResult: Identifiable {
    let id: String
    let kind: String
    let title: String
    let detail: String
    let symbol: String
    let action: () -> Void
}

/// Light, dark, or whatever macOS is set to.
enum Appearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    var id: String { rawValue }
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// A stop or other irreversible action waiting for a yes.
struct Confirmation: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let button: String
    let action: () -> Void
}

let categorySymbols: [String: String] = [
    "pull": "arrow.down.circle.fill", "push": "arrow.up.circle.fill", "commit": "checkmark.circle.fill",
    "branch": "arrow.triangle.branch", "merge & rebase": "arrow.triangle.merge", "stash": "tray.full.fill",
    "clean up": "sparkles", "status & inspect": "magnifyingglass", "remote setup": "network",
    "containers": "shippingbox.fill", "dot files": "ellipsis.circle.fill", "ai agents": "sparkles",
    "local dev": "play.circle.fill"
]

// MARK: - Model

@MainActor
final class AppModel: ObservableObject {
    // Navigation
    @Published var section: Section = Section(rawValue: UserDefaults.standard.string(forKey: "section") ?? "") ?? .home {
        didSet { if !demo { UserDefaults.standard.set(section.rawValue, forKey: "section") }; query = ""; cursor = 0; cursorShown = false }
    }
    @Published var query = "" {
        didSet { if query != oldValue { cursor = 0 } }
    }
    @Published var showCount = 0
    /// The row the arrow keys point at in the list the search field drives.
    @Published var cursor = 0
    /// The highlight shows once you type or use the arrow keys, not before.
    @Published var cursorShown = false
    /// Goes up by one each time something asks for the search field to take focus.
    @Published var focusRequest = 0
    /// The group Running scrolls to when it opens: "servers", "containers", "agents" or "terminals".
    @Published var runningFocus: String?
    @Published var appearance: Appearance = Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system {
        didSet {
            if !demo { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
            applyAppearance()
        }
    }

    // Configuration
    @Published var settings = Settings()
    @Published var commands: [CommandItem] = []
    @Published var categories: [String] = []
    @Published var loadError: String?
    @Published var workspaces: [String: WorkspacePlan] = [:]

    // What is on this Mac
    @Published var repos: [Repo] = []
    @Published var listeners: [Listener] = []
    @Published var containers: [ContainerInfo] = []
    @Published var agents: [Session] = []
    @Published var launchJobs: [LaunchJob] = []
    @Published var terminalWindows: [TerminalWindow] = []
    @Published var scanning = false
    @Published var lastScan: Date?
    @Published var desktops: Int?
    @Published var desktopShortcuts: Set<Int> = []
    @Published var axGranted = accessibilityGranted

    var terminals: [AppChoice] = []
    var editors: [AppChoice] = []
    var availableAgents: [AgentRuntime] = []

    // The selected project and what it can run
    @Published var selectedPath: String? = UserDefaults.standard.string(forKey: "targetPath") {
        didSet {
            UserDefaults.standard.set(selectedPath, forKey: "targetPath")
            loadScripts()
        }
    }
    @Published var scripts: [ProjectScript] = []
    @Published var projectSort: String = UserDefaults.standard.string(forKey: "projectSort") ?? "recent" {
        didSet { UserDefaults.standard.set(projectSort, forKey: "projectSort") }
    }
    @Published var category = "All" {
        didSet { if category != oldValue { cursor = 0 } }
    }

    // Preferences kept between launches
    @Published var terminalID: String = UserDefaults.standard.string(forKey: "terminalApp") ?? "" {
        didSet { UserDefaults.standard.set(terminalID, forKey: "terminalApp") }
    }
    @Published var editorID: String = UserDefaults.standard.string(forKey: "editorApp") ?? "" {
        didSet { UserDefaults.standard.set(editorID, forKey: "editorApp") }
    }
    @Published var showAppleJobs = false

    // Overlays
    @Published var pending: PendingRun?
    @Published var fieldValues: [String: String] = [:]
    @Published var confirmation: Confirmation?
    @Published var flash = ""
    private var flashTask: Task<Void, Never>?

    private var lastUsed: [String: Double] = (UserDefaults.standard.dictionary(forKey: "lastUsed") as? [String: Double]) ?? [:]
    /// Set when the app runs for screenshots: nothing is scanned and nothing is run.
    var demo = false
    /// The project whose workspace editor starts open, for screenshots.
    var demoEditing: String?

    var onClose: (Bool) -> Void = { _ in }
    var onRefresh: () -> Void = {}
    var onEditFile: (URL) -> Void = { _ in }
    var onSetup: () -> Void = {}
    var onKeepOpen: (Bool) -> Void = { _ in }
    /// Turns the open-MacBolt shortcut off while a new one is being recorded.
    var onPauseShortcut: (Bool) -> Void = { _ in }
    /// Says whether the shortcut from settings.json could be registered.
    @Published var shortcutProblem: String?

    // MARK: Derived

    var selectedRepo: Repo? {
        guard let path = selectedPath else { return nil }
        return repos.first(where: { $0.path == path })
    }

    var recentRepos: [Repo] {
        return repos.sorted { $0.lastActive > $1.lastActive }
    }

    var visibleRepos: [Repo] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let pool = q.isEmpty ? repos : repos.filter { $0.name.lowercased().contains(q) || $0.path.lowercased().contains(q) }
        if projectSort == "recent" { return pool.sorted { $0.lastActive > $1.lastActive } }
        return pool.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var visibleCommands: [(category: String, items: [CommandItem])] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var pool = commands
        if !q.isEmpty {
            pool = pool.filter { $0.title.lowercased().contains(q) || $0.command.lowercased().contains(q) || $0.category.lowercased().contains(q) }
        } else if category != "All" {
            pool = pool.filter { $0.category == category }
        }
        let kinds = Set(pool.map { $0.category }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return kinds.map { kind in
            (kind, pool.filter { $0.category == kind }.sorted { sortKey($0.title).localizedStandardCompare(sortKey($1.title)) == .orderedAscending })
        }
    }

    /// Commands in the order the Commands list shows them, for the arrow keys.
    var flatCommands: [CommandItem] { return visibleCommands.flatMap { $0.items } }

    /// What the search on Home finds: projects open their workspace, scripts of the chosen
    /// project and library commands run, sections open. Best matches first.
    var quickResults: [QuickResult] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        var scored: [(Int, Int, QuickResult)] = []
        var order = 0
        func add(_ score: Int?, _ result: QuickResult) {
            guard let score = score else { return }
            scored.append((score, order, result))
            order += 1
        }
        for repo in recentRepos {
            add(matchScore(q, repo.name).map { $0 + 30 }, QuickResult(
                id: "repo:" + repo.path, kind: "Project", title: repo.name,
                detail: "Open workspace" + (repo.branch.isEmpty ? "" : " · " + repo.branch), symbol: "folder.fill") { [weak self] in
                    self?.selectedPath = repo.path
                    self?.openWorkspace(repo)
                })
        }
        if let repo = selectedRepo {
            for script in scripts {
                add(matchScore(q, script.name).map { $0 + 20 }, QuickResult(
                    id: "script:" + script.id, kind: "Script", title: script.name,
                    detail: "Run in " + repo.name + " · " + script.command,
                    symbol: script.isDevServer ? "play.circle.fill" : (sourceSymbols[script.source] ?? "terminal")) { [weak self] in
                        self?.run(script, in: repo)
                    })
            }
        }
        let target = selectedRepo?.name ?? "the home folder"
        for item in commands {
            add([matchScore(q, item.title), matchScore(q, item.command).map { $0 - 10 }].compactMap { $0 }.max(), QuickResult(
                id: "command:" + item.id, kind: "Command", title: item.title,
                detail: "Run in " + target + " · " + item.command, symbol: item.symbol) { [weak self] in
                    self?.activate(item)
                })
        }
        for section in Section.allCases where section != .home {
            add(matchScore(q, section.rawValue).map { $0 + 10 }, QuickResult(
                id: "section:" + section.rawValue, kind: "Go to", title: section.rawValue,
                detail: section.subtitle, symbol: section.symbol) { [weak self] in
                    self?.section = section
                })
        }
        return scored.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.prefix(12).map { $0.2 }
    }

    var recentCommands: [CommandItem] {
        return commands.filter { (lastUsed[$0.command] ?? 0) > 0 }
            .sorted { (lastUsed[$0.command] ?? 0) > (lastUsed[$1.command] ?? 0) }
    }

    var visibleJobs: [LaunchJob] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return launchJobs.filter { job in
            (showAppleJobs || !job.label.hasPrefix("com.apple."))
                && (q.isEmpty || job.label.lowercased().contains(q) || job.program.lowercased().contains(q))
        }
    }

    var runningCount: Int { return listeners.count + containers.count + agents.count }

    /// The project a path belongs to, for labelling servers, agents and containers.
    func repo(containing path: String?) -> Repo? {
        guard let path = path else { return nil }
        return repos.filter { path == $0.path || path.hasPrefix($0.path + "/") }.max(by: { $0.path.count < $1.path.count })
    }

    func listeners(for repo: Repo) -> [Listener] { return listeners.filter { self.repo(containing: $0.directory)?.path == repo.path } }
    func agents(for repo: Repo) -> [Session] { return agents.filter { self.repo(containing: $0.directory)?.path == repo.path } }
    func containers(for repo: Repo) -> [ContainerInfo] {
        return containers.filter { c in
            self.repo(containing: c.folder)?.path == repo.path
                || c.name.lowercased() == repo.name.lowercased() || c.name.lowercased() == "box-" + repo.name.lowercased()
        }
    }
    func isActive(_ repo: Repo) -> Bool {
        return !listeners(for: repo).isEmpty || !agents(for: repo).isEmpty || !containers(for: repo).isEmpty
    }

    func plan(for repo: Repo) -> WorkspacePlan { return workspaces[repo.path] ?? WorkspacePlan() }

    var terminalName: String { return terminals.first(where: { $0.bundleID == terminalID })?.name ?? "Terminal" }
    var editor: AppChoice? { return editors.first(where: { $0.bundleID == editorID }) ?? editors.first }

    // MARK: Loading

    func apply(settings: Settings) {
        self.settings = settings
        terminals = installedTerminals()
        editors = installedEditors()
        availableAgents = installedAgents(settings.runtimes)
        if !terminalID.isEmpty && !terminals.contains(where: { $0.bundleID == terminalID }) { terminalID = "" }
        if !editorID.isEmpty && !editors.contains(where: { $0.bundleID == editorID }) { editorID = "" }
        loadCommands()
        loadWorkspaces()
    }

    func loadCommands() {
        var items: [CommandItem] = []
        do {
            let data = try Data(contentsOf: Paths.commands)
            let nodes = try JSONDecoder().decode([CommandNode].self, from: data)
            collect(nodes, category: "", symbol: nil, into: &items)
            loadError = nil
        } catch {
            loadError = "commands.json could not be read. Open Settings and choose Edit Commands to fix it."
        }
        commands = items
        categories = ["All"] + Set(items.map { $0.category }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if !categories.contains(category) { category = "All" }
    }

    private func collect(_ nodes: [CommandNode], category: String, symbol: String?, into items: inout [CommandItem]) {
        for node in nodes where node.title != "-" {
            if let kids = node.children {
                collect(kids, category: category.isEmpty ? node.title : category, symbol: node.symbol ?? symbol, into: &items)
            } else if let command = node.command {
                let name = category.isEmpty ? "General" : category
                let danger = node.title.unicodeScalars.first?.value == 0x26A0
                items.append(CommandItem(
                    id: "\(items.count):" + node.title,
                    title: danger ? sortKey(node.title) : node.title,
                    category: name,
                    symbol: danger ? "exclamationmark.triangle.fill" : (node.symbol ?? symbol ?? categorySymbols[name.lowercased()] ?? "terminal.fill"),
                    command: command, danger: danger,
                    report: node.report ?? isReportCommand(command)))
            }
        }
    }

    static let workspacesFile = Paths.dir.appendingPathComponent("workspaces.json")

    func loadWorkspaces() {
        guard let data = try? Data(contentsOf: AppModel.workspacesFile),
              let plans = try? JSONDecoder().decode([String: WorkspacePlan].self, from: data) else { return }
        workspaces = plans
    }

    func savePlan(_ plan: WorkspacePlan?, for path: String) {
        workspaces[path] = plan
        if demo { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(workspaces) {
            try? writePrivate(data, to: AppModel.workspacesFile)
        }
    }

    func loadScripts() {
        guard let path = selectedPath, !demo else { return }
        let found = discoverScripts(in: path)
        scripts = found
    }

    func setScan(repos: [Repo], listeners: [Listener], containers: [ContainerInfo], agents: [Session],
                 jobs: [LaunchJob], windows: [TerminalWindow]) {
        self.repos = repos
        self.listeners = listeners
        self.containers = containers
        self.agents = agents
        self.launchJobs = jobs
        self.terminalWindows = windows
        lastScan = Date()
        scanning = false
        if let path = selectedPath, !FileManager.default.fileExists(atPath: path) { selectedPath = nil }
        if selectedPath == nil { selectedPath = recentRepos.first?.path }
    }

    func refreshDesktops() {
        if demo { return }
        axGranted = accessibilityGranted
        Task.detached(priority: .utility) {
            let count = currentDesktopCount()
            let shortcuts = currentDesktopShortcuts()
            await MainActor.run {
                self.desktops = count
                self.desktopShortcuts = shortcuts
            }
        }
    }

    // MARK: Feedback

    func say(_ text: String) {
        flash = text
        flashTask?.cancel()
        flashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled { self.flash = "" }
        }
    }

    func confirm(_ title: String, _ message: String, button: String, action: @escaping () -> Void) {
        confirmation = Confirmation(title: title, message: message, button: button, action: action)
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        say("Copied")
    }

    // MARK: Running things

    /// Opens a terminal in the folder and runs the command there, leaving a shell open.
    func openTerminal(directory: String, command: String?, label: String? = nil, reportTitle: String? = nil, close: Bool = true) {
        if demo { return }
        do {
            let name = label ?? (directory as NSString).lastPathComponent
            let script = try writeRunScript(command: command, directory: directory, label: name,
                                            reportTitle: reportTitle, reportsFolder: settings.reportsFolder)
            if let app = terminals.first(where: { $0.bundleID == terminalID }) {
                NSWorkspace.shared.open([script], withApplicationAt: app.url,
                                        configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
            } else {
                NSWorkspace.shared.open(script)
            }
            if settings.sound { NSSound(named: "Pop")?.play() }
            say("Opened in " + terminalName)
            if close {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    self.onClose(false)
                }
            }
        } catch {
            say("Could not start the terminal: " + error.localizedDescription)
        }
    }

    func markUsed(_ command: String) {
        lastUsed[command] = Date().timeIntervalSince1970
        UserDefaults.standard.set(lastUsed, forKey: "lastUsed")
    }

    /// A command from the library: runs at once, or asks first when it has blanks or is risky.
    func activate(_ item: CommandItem) {
        if let problem = placeholderProblem(in: item.command) {
            say(problem)
            return
        }
        let fields = placeholders(in: item.command)
        if fields.isEmpty && !item.danger, let path = selectedPath {
            markUsed(item.command)
            openTerminal(directory: path, command: item.command, reportTitle: item.report ? item.title : nil)
            return
        }
        fieldValues = [:]
        pending = PendingRun(title: item.title, template: item.command, fields: fields, danger: item.danger, report: item.report)
    }

    var previewCommand: String {
        guard let run = pending else { return "" }
        return fill(run.template, with: fieldValues)
    }

    var canRun: Bool {
        guard let run = pending, selectedPath != nil else { return false }
        return run.fields.allSatisfy { !(fieldValues[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    }

    func confirmPending() {
        guard let run = pending, canRun, let path = selectedPath else { return }
        markUsed(run.template)
        let command = previewCommand
        pending = nil
        openTerminal(directory: path, command: command, reportTitle: run.report ? run.title : nil)
    }

    func run(_ script: ProjectScript, in repo: Repo) {
        openTerminal(directory: repo.path, command: script.command, label: repo.name + " · " + script.name)
    }

    func startAgent(_ agent: AgentRuntime, in repo: Repo) {
        openTerminal(directory: repo.path, command: agent.command, label: repo.name + " · " + agent.name)
    }

    func openInEditor(_ repo: Repo) {
        if demo { return }
        guard let app = editor else {
            NSWorkspace.shared.open(URL(fileURLWithPath: repo.path, isDirectory: true))
            return
        }
        NSWorkspace.shared.open([URL(fileURLWithPath: repo.path, isDirectory: true)], withApplicationAt: app.url,
                                configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        onClose(false)
    }

    func reveal(_ path: String) {
        if demo { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    func open(_ url: URL) {
        if demo { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Workspaces

    /// Goes to the project's Desktop, then opens everything its plan lists. The terminal
    /// opens last so it ends up in front.
    func openWorkspace(_ repo: Repo) {
        if demo { return }
        let plan = self.plan(for: repo)
        let pointer = NSEvent.mouseLocation
        onClose(false)
        Task.detached(priority: .userInitiated) {
            var moved = true
            if plan.desktop > 0 {
                moved = switchToDesktop(plan.desktop)
            } else if plan.desktop == -1 {
                moved = addSpace()
                if moved {
                    await MainActor.run {
                        let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main
                        if let screen = screen, let picture = writeWallpaper(title: plainName(repo.name), fileName: repo.name, screen: screen) {
                            try? NSWorkspace.shared.setDesktopImageURL(picture, for: screen, options: [:])
                        }
                    }
                }
            }
            let switched = moved
            await MainActor.run {
                if !switched { self.say("Could not change Desktop, so it opened here. See Workspaces for what is needed.") }
                self.openPlanItems(plan, repo: repo)
            }
        }
    }

    private func openPlanItems(_ plan: WorkspacePlan, repo: Repo) {
        if plan.editor, let app = editor {
            NSWorkspace.shared.open([URL(fileURLWithPath: repo.path, isDirectory: true)], withApplicationAt: app.url,
                                    configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
        if plan.finder { NSWorkspace.shared.open(URL(fileURLWithPath: repo.path, isDirectory: true)) }
        if plan.pullRequests, let web = repo.webURL { NSWorkspace.shared.open(web.appendingPathComponent("pulls")) }
        for page in plan.urls where isSafeWorkspaceURL(page) {
            if let url = URL(string: page) { NSWorkspace.shared.open(url) }
        }
        // Plans store "source:name"; older ones stored only the name.
        if let id = plan.devScript, let script = discoverScripts(in: repo.path).first(where: { $0.id == id || (!id.contains(":") && $0.name == id) }) {
            openTerminal(directory: repo.path, command: script.command, label: repo.name + " · " + script.name, close: false)
        }
        if plan.terminal {
            let agent = settings.runtimes.first(where: { $0.name == plan.agent })
            openTerminal(directory: repo.path, command: agent?.command, label: repo.name, close: false)
        }
    }

    /// Opens the project in a container with the launcher from settings.
    func openBox(_ repo: Repo, agent: AgentRuntime?) {
        let launcher = (settings.boxPath as NSString).expandingTildeInPath
        guard FileManager.default.isExecutableFile(atPath: launcher) else {
            say("No container launcher at " + settings.boxPath)
            return
        }
        let line = shellQuote(launcher) + " " + shellQuote(repo.name) + (agent.map { " " + $0.command } ?? "")
        openTerminal(directory: repo.path, command: line, label: repo.name + " · container")
    }

    // MARK: Running and background

    func stop(_ listener: Listener) {
        confirm("Stop " + listener.command + " on port " + String(listener.port) + "?",
                "MacBolt sends it the normal quit signal. Anything it has not saved may be lost.", button: "Stop") { [weak self] in
            // The list can be a minute old, so check the process still holds the port first.
            Task.detached {
                let still = runTool("/usr/sbin/lsof", ["-a", "-nP", "-p", String(listener.pid), "-iTCP:" + String(listener.port), "-sTCP:LISTEN", "-F", "p"]) ?? ""
                let stopped = still.contains("p" + String(listener.pid)) && kill(pid_t(listener.pid), SIGTERM) == 0
                await MainActor.run {
                    self?.say(stopped ? "Stopped " + listener.command : "It is no longer on that port, so nothing was stopped")
                    self?.refreshSoon()
                }
            }
        }
    }

    func stop(_ container: ContainerInfo) {
        guard container.engine == "Docker", let docker = findTool("docker") else { return }
        confirm("Stop the container \(container.name)?", "Docker stops it. Its data stays unless it was started with --rm.", button: "Stop") { [weak self] in
            self?.say("Stopping \(container.name)…")
            Task.detached {
                let out = runTool(docker, ["stop", container.name], timeout: 30) ?? ""
                let stopped = out.trimmingCharacters(in: .whitespacesAndNewlines) == container.name
                await MainActor.run {
                    self?.say(stopped ? "Stopped \(container.name)" : "Docker could not stop \(container.name)")
                    self?.refreshSoon()
                }
            }
        }
    }

    func enter(_ container: ContainerInfo) {
        if container.engine == "Docker" {
            openTerminal(directory: NSHomeDirectory(), command: "docker exec -it \(shellQuote(container.name)) sh", label: container.name)
        } else {
            openTerminal(directory: NSHomeDirectory(), command: "container exec -it \(shellQuote(container.name)) /bin/sh", label: container.name)
        }
    }

    func logs(_ container: ContainerInfo) {
        let tool = container.engine == "Docker" ? "docker" : "container"
        openTerminal(directory: NSHomeDirectory(), command: "\(tool) logs -f \(shellQuote(container.name))", label: container.name + " logs")
    }

    func focus(_ window: TerminalWindow) {
        onClose(false)
        Task.detached { runAppleScript("tell application \"Terminal\"\nactivate\nset index of (first window whose id is \(window.id)) to 1\nend tell") }
    }

    /// Moves every Terminal window to the Desktop you are on. A minimized window comes
    /// back on the current Desktop, so each one is minimized and restored.
    func gatherTerminals() {
        let ids = terminalWindows.map { $0.id }
        onClose(false)
        Task.detached {
            for id in ids {
                runAppleScript("tell application \"Terminal\"\nset miniaturized of (first window whose id is \(id)) to true\ndelay 0.6\nset miniaturized of (first window whose id is \(id)) to false\nend tell")
            }
            runAppleScript("tell application \"Terminal\" to activate")
        }
    }

    private var domain: String { return "gui/\(getuid())/" }

    func start(_ job: LaunchJob) {
        guard job.scope == .user else { return }
        let target = domain + job.label
        let loaded = job.loaded
        let plist = job.plistPath
        Task.detached {
            if loaded {
                _ = runTool("/bin/launchctl", ["kickstart", target])
            } else if let plist = plist {
                _ = runTool("/bin/launchctl", ["bootstrap", "gui/\(getuid())", plist])
            }
        }
        say("Starting " + job.label)
        refreshSoon()
    }

    func stop(_ job: LaunchJob) {
        guard job.scope == .user else { return }
        let target = domain + job.label
        let note = job.keepAlive ? " It is set to keep running, so launchd may start it again." : ""
        confirm("Stop \(job.label)?", "MacBolt asks launchd to stop it until it next starts." + note, button: "Stop") { [weak self] in
            Task.detached { _ = runTool("/bin/launchctl", ["kill", "SIGTERM", target]) }
            self?.say("Stopping " + job.label)
            self?.refreshSoon()
        }
    }

    // MARK: Agents

    func showTerminal(of session: Session) {
        if demo { return }
        onClose(false)
        Task.detached {
            let found = revealTerminal(forPID: session.pid)
            if !found { await MainActor.run { self.say("Could not find the window it runs in") } }
        }
    }

    func stop(_ session: Session) {
        let name = agentCommands[session.command] ?? session.command
        confirm("Stop " + name + " in " + (repo(containing: session.directory)?.name ?? tildePath(session.directory)) + "?",
                "It stops where it is, in the middle of a task if it is working on one. Changes it already made to files stay.", button: "Stop") { [weak self] in
            Task.detached {
                // The list can be a minute old: only stop the pid if it is still that agent.
                let stopped = processName(session.pid) == session.command && kill(pid_t(session.pid), SIGTERM) == 0
                await MainActor.run {
                    self?.say(stopped ? "Stopped " + name : "It had already stopped")
                    self?.refreshSoon()
                }
            }
        }
    }

    // MARK: Settings written from the window

    /// Asks for code folders and adds them to settings.json.
    func addProjectFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose the folders where you keep your code."
        onKeepOpen(true)
        let result = panel.runModal()
        onKeepOpen(false)
        guard result == .OK else { return }
        var roots = settings.repoRoots
        for url in panel.urls {
            let path = tildePath(url.path)
            if !roots.contains(path) { roots.append(path) }
        }
        saveSettings(roots: roots, shortcut: settings.shortcut)
    }

    func saveSettings(roots: [String], shortcut: String) {
        if demo { return }
        let data = Settings.merged(into: try? Data(contentsOf: Paths.settings), repoRoots: roots, shortcut: shortcut)
        try? writePrivate(data, to: Paths.settings)
        settings.repoRoots = roots
        settings.shortcut = shortcut
        onRefresh()
        say("Saved")
    }

    func applyAppearance() {
        NSApp.appearance = appearance.nsAppearance
    }

    func refreshSoon() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            self.onRefresh()
        }
    }
}
