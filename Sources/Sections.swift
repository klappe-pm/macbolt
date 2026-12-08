import AppKit
import SwiftUI

// MARK: - Commands

@MainActor
struct CommandsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Run in").foregroundStyle(.secondary)
                ProjectPicker(model: model)
                Spacer()
                if let error = model.loadError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange).font(.callout)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            if model.query.isEmpty {
                FlowRow(spacing: 6) {
                    ForEach(model.categories, id: \.self) { name in
                        Chip(title: name, selected: model.category == name) { model.category = name }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
            let cursorID = (model.cursorShown || !model.query.isEmpty) && model.flatCommands.indices.contains(model.cursor) ? model.flatCommands[model.cursor].id : nil
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.visibleCommands.isEmpty {
                        EmptyState(symbol: "magnifyingglass", title: "No matches", message: "Try other words, or add your own command to commands.json in Settings.")
                    }
                    ForEach(model.visibleCommands, id: \.category) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            GroupTitle(title: group.category)
                            Card(padding: 6) {
                                ForEach(group.items) { item in
                                    HoverRow(selected: item.id == cursorID, hint: "Run", action: { model.activate(item) }) {
                                        Image(systemName: item.symbol)
                                            .foregroundColor(item.danger ? .orange : .accentColor)
                                            .frame(width: 18)
                                        Text(item.title).font(.callout.weight(.semibold)).lineLimit(1).layoutPriority(1)
                                        Text(item.command).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        if item.report { Badge(text: "saves a report") }
                                        if item.danger { Badge(text: "asks first", color: .orange) }
                                    }
                                    .contextMenu {
                                        Button("Run") { model.activate(item) }
                                        Button("Copy Command") { model.copy(item.command) }
                                    }
                                    .id(item.id)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .onChange(of: model.cursor) { if let id = cursorID { proxy.scrollTo(id) } }
            }
        }
    }
}

@MainActor
struct ProjectPicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            ProjectPickerItems(model: model)
        } label: {
            Label(model.selectedRepo?.name ?? (model.selectedPath == NSHomeDirectory() ? "Home folder" : "Choose a project"),
                  systemImage: "scope")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

/// The projects commands can run in, for the pickers in Commands, the run card and the sidebar.
@MainActor
struct ProjectPickerItems: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ForEach(model.repos.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { repo in
            Toggle(repo.name, isOn: Binding(get: { repo.path == model.selectedPath }, set: { if $0 { model.selectedPath = repo.path } }))
        }
        Divider()
        Toggle("Home Folder", isOn: Binding(get: { model.selectedPath == NSHomeDirectory() }, set: { if $0 { model.selectedPath = NSHomeDirectory() } }))
    }
}

// MARK: - Running

@MainActor
struct RunningView: View {
    @ObservedObject var model: AppModel

    @State private var showFix = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                group("Local servers", detail: "programs of yours answering on a port", count: model.listeners.count) {
                    if model.listeners.isEmpty {
                        quiet("No dev server is running. Start one from a project's Scripts.")
                    }
                    ForEach(model.listeners) { ListenerRow(model: model, listener: $0) }
                }
                .id("servers")
                if model.listeners.contains(where: { $0.exposed }) {
                    HStack(spacing: 8) {
                        Label("Other machines on your Wi-Fi can reach a server marked “open to your network”.", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundColor(.orange)
                        Button("How to fix") { showFix.toggle() }
                            .buttonStyle(.link)
                            .popover(isPresented: $showFix, arrowEdge: .bottom) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Keep it on this Mac").font(.headline)
                                    Text("Stop it, then start it again with its option to listen on localhost only. Most dev servers take one of these:")
                                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                                    Text("--host 127.0.0.1\n--hostname localhost\n--bind 127.0.0.1")
                                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                                    Text("If you meant to share it, for testing on your phone, you can leave it.")
                                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(16)
                                .frame(width: 320)
                            }
                    }
                }
                group("Containers", detail: "Docker and Apple container", count: model.containers.count) {
                    if model.containers.isEmpty { quiet("No container is running.") }
                    ForEach(model.containers) { ContainerRow(model: model, container: $0) }
                }
                .id("containers")
                group("Agents", detail: "coding agents working in a folder", count: model.agents.count) {
                    if model.agents.isEmpty { quiet("No coding agent is running. Start one from a project's Agent menu.") }
                    ForEach(model.agents) { AgentRow(model: model, session: $0) }
                }
                .id("agents")
                group("Terminal windows", detail: "", count: model.terminalWindows.count) {
                    if model.terminalWindows.isEmpty { quiet("Terminal has no windows open.") }
                    ForEach(model.terminalWindows) { window in
                        HoverRow(action: { model.focus(window) }) {
                            Image(systemName: "terminal").foregroundStyle(.secondary).frame(width: 18)
                            Text(window.title).font(.callout).lineLimit(1)
                            Spacer()
                            Image(systemName: "arrow.up.forward.app").foregroundStyle(.tertiary)
                        }
                    }
                    if model.terminalWindows.count > 1 {
                        Button("Bring All to This Desktop") { model.gatherTerminals() }
                            .buttonStyle(.link).padding(.horizontal, 10).padding(.vertical, 4)
                    }
                }
                .id("terminals")
            }
            .padding(24)
        }
        .onAppear {
            if let target = model.runningFocus {
                DispatchQueue.main.async { withAnimation { proxy.scrollTo(target, anchor: .top) } }
                model.runningFocus = nil
            }
        }
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.vertical, 6)
    }

    private func group<Content: View>(_ title: String, detail: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupTitle(title: title + (count > 0 ? "  \(count)" : ""), detail: detail)
            Card(padding: 6) { content() }
        }
    }
}

// MARK: - Background

@MainActor
struct BackgroundView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Launch agents and daemons are programs macOS starts for you, at login or on a schedule, and often keeps running. Tools you install add them: updaters, sync clients, databases, local AI servers. Here you can see which are running and which failed.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Toggle("Show Apple's own jobs", isOn: $model.showAppleJobs).toggleStyle(.checkbox)
                    Spacer()
                    legend(.green, "running")
                    legend(.secondary, "waiting")
                    legend(.red, "last run failed")
                }
                ForEach(LaunchJob.Scope.allCases, id: \.self) { scope in
                    let jobs = model.visibleJobs.filter { $0.scope == scope }
                    VStack(alignment: .leading, spacing: 8) {
                        GroupTitle(title: scope.rawValue + "  \(jobs.count)", detail: detail(scope))
                        Card(padding: 6) {
                            if jobs.isEmpty {
                                Text("None.").font(.callout).foregroundStyle(.secondary).padding(8)
                            }
                            ForEach(jobs) { job in JobRow(model: model, job: job) }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) { StatusDot(color: color); Text(text).font(.caption).foregroundStyle(.secondary) }
    }

    private func detail(_ scope: LaunchJob.Scope) -> String {
        switch scope {
        case .user: return "~/Library/LaunchAgents, you can start and stop these"
        case .allUsers: return "/Library/LaunchAgents, view only"
        case .system: return "/Library/LaunchDaemons, run as root, view only"
        }
    }
}

@MainActor
struct JobRow: View {
    @ObservedObject var model: AppModel
    let job: LaunchJob

    private var color: Color { job.isRunning ? .green : (job.failed ? .red : .secondary) }
    private var state: String {
        if let pid = job.pid { return "running, pid " + String(pid) }
        if job.failed { return "exited with code \(job.lastExit ?? 0)" }
        return job.loaded ? "waiting" : "not loaded"
    }

    var body: some View {
        HoverRow {
            StatusDot(color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(job.label).font(.callout.weight(.semibold)).lineLimit(1)
                Text(tildePath(job.program)).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if job.keepAlive { Badge(text: "keeps running") } else if job.runAtLoad { Badge(text: "at login") }
            Text(state).font(.caption).foregroundColor(job.failed ? .red : .secondary).frame(width: 130, alignment: .trailing)
            if let log = job.logPath, FileManager.default.fileExists(atPath: log) {
                IconButton(symbol: "doc.plaintext", help: "Show its log") { model.reveal(log) }
            }
            if let plist = job.plistPath {
                IconButton(symbol: "folder", help: "Show its property list") { model.reveal(plist) }
            }
            if job.scope == .user {
                if job.isRunning {
                    StopButton(help: "Stop this job") { model.stop(job) }
                } else {
                    IconButton(symbol: "play.fill", help: "Start it", tint: .green) { model.start(job) }
                }
            }
        }
    }
}

// MARK: - Workspaces

@MainActor
struct WorkspacesView: View {
    @ObservedObject var model: AppModel
    @State private var editing: String?

    init(model: AppModel) {
        self.model = model
        _editing = State(initialValue: model.demoEditing)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("A workspace is everything a project needs, opened together on the Desktop you choose: the editor, a terminal or an agent, the dev server, and the pages you check. Open it from Home, Projects or a project's right-click menu.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                readiness

                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Projects", detail: "click one to choose its Desktop and what opens")
                    Card(padding: 6) {
                        if model.repos.isEmpty {
                            HStack {
                                Text("No projects yet. Add the folder where you keep your code.").font(.callout).foregroundStyle(.secondary)
                                Spacer()
                                Button("Add Folder…") { model.addProjectFolders() }
                            }
                            .padding(8)
                        }
                        ForEach(orderedRepos) { repo in
                            VStack(alignment: .leading, spacing: 0) {
                                HoverRow(selected: editing == repo.path, action: { editing = editing == repo.path ? nil : repo.path }) {
                                    Image(systemName: editing == repo.path ? "chevron.down" : "chevron.right")
                                        .font(.caption.weight(.bold)).foregroundStyle(.tertiary).frame(width: 12)
                                    Text(repo.name).font(.callout.weight(.semibold))
                                    Spacer()
                                    Text(model.plan(for: repo).desktopTitle).font(.callout).foregroundStyle(.secondary)
                                    if model.workspaces[repo.path] != nil { Badge(text: "set up", color: .accentColor) }
                                }
                                if editing == repo.path {
                                    PlanEditor(model: model, repo: repo)
                                        .padding(.leading, 32).padding(.trailing, 10).padding(.vertical, 10)
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .onAppear { model.refreshDesktops() }
    }

    /// Projects with a plan first, then the rest by recent activity.
    private var orderedRepos: [Repo] {
        let planned = model.recentRepos.filter { model.workspaces[$0.path] != nil }
        let rest = model.recentRepos.filter { model.workspaces[$0.path] == nil }
        return planned + rest
    }

    private var readiness: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupTitle(title: "What choosing a Desktop needs")
            Card {
                check(model.axGranted, "Accessibility permission for MacBolt",
                      "So MacBolt can press Control and a number to switch Desktops.", button: "Open Settings") {
                    requestAccessibility()
                    openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
                }
                let count = model.desktops ?? 0
                check(count > 1, count > 0 ? "You have \(count) Desktop\(count == 1 ? "" : "s")" : "Desktops in Mission Control",
                      "Add Desktops with the + at the top of Mission Control.", button: "Open Mission Control") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
                }
                let on = model.desktopShortcuts.sorted()
                check(!on.isEmpty, on.isEmpty ? "“Switch to Desktop” shortcuts" : "Shortcuts on for Desktop " + on.map(String.init).joined(separator: ", "),
                      "Turn them on in Keyboard Shortcuts, Mission Control.", button: "Open Keyboard Shortcuts") {
                    openSystemSettings("com.apple.preference.keyboard?Shortcuts")
                }
                Text("“A new Desktop” needs only Accessibility: MacBolt adds one in Mission Control and names it after the project.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func check(_ ok: Bool, _ title: String, _ hint: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").foregroundColor(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold))
                if !ok { Text(hint).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if !ok { Button(button, action: action) }
        }
    }
}

@MainActor
struct PlanEditor: View {
    @ObservedObject var model: AppModel
    let repo: Repo
    @State private var plan = WorkspacePlan()
    @State private var newURL = ""
    @State private var scripts: [ProjectScript] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Open on").frame(width: 110, alignment: .leading)
                Picker("", selection: $plan.desktop) {
                    Text("The current Desktop").tag(0)
                    Text("A new Desktop").tag(-1)
                    Divider()
                    ForEach(1...max(model.desktops ?? 9, 2), id: \.self) { n in
                        Text("Desktop \(n)").tag(n)
                    }
                }
                .labelsHidden().frame(width: 220)
                Spacer()
            }
            HStack(alignment: .top) {
                Text("Open").frame(width: 110, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("The project in " + (model.editor?.name ?? "your editor"), isOn: $plan.editor)
                    Toggle("A terminal in the project", isOn: $plan.terminal)
                    Toggle("The folder in Finder", isOn: $plan.finder)
                    if repo.webURL != nil { Toggle("Its pull requests on the web", isOn: $plan.pullRequests) }
                }
                .toggleStyle(.checkbox)
            }
            if plan.terminal {
                HStack {
                    Text("In the terminal").frame(width: 110, alignment: .leading)
                    Picker("", selection: Binding(get: { plan.agent ?? "" }, set: { plan.agent = $0.isEmpty ? nil : $0 })) {
                        Text("A plain shell").tag("")
                        ForEach(model.settings.runtimes, id: \.name) { Text("Start " + $0.name).tag($0.name) }
                    }
                    .labelsHidden().frame(width: 220)
                    Spacer()
                }
            }
            HStack {
                Text("Also run").frame(width: 110, alignment: .leading)
                Picker("", selection: Binding(get: { plan.devScript ?? "" }, set: { plan.devScript = $0.isEmpty ? nil : $0 })) {
                    Text("Nothing").tag("")
                    ForEach(scripts) { Text($0.name + "  (" + $0.source + ($0.isDevServer ? ", dev server" : "") + ")").tag($0.id) }
                }
                .labelsHidden().frame(width: 220)
                Spacer()
            }
            HStack(alignment: .top) {
                Text("Pages").frame(width: 110, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(plan.urls, id: \.self) { page in
                        HStack {
                            Text(page).font(.system(.callout, design: .monospaced))
                            IconButton(symbol: "minus.circle", help: "Remove") { plan.urls.removeAll { $0 == page } }
                        }
                    }
                    HStack {
                        TextField("http://localhost:3000", text: $newURL).textFieldStyle(.roundedBorder).frame(width: 240)
                            .onSubmit(addURL)
                        Button("Add", action: addURL).disabled(!isSafeWorkspaceURL(newURL.trimmingCharacters(in: .whitespaces)))
                    }
                }
            }
            HStack {
                Spacer()
                if model.workspaces[repo.path] != nil {
                    Button("Reset") { model.savePlan(nil, for: repo.path); plan = WorkspacePlan() }
                }
                Button("Open Now") { model.savePlan(plan, for: repo.path); model.openWorkspace(repo) }
                Button("Save") { model.savePlan(plan, for: repo.path); model.say("Saved the workspace for " + repo.name) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            plan = model.plan(for: repo)
            scripts = model.demo ? model.scripts : discoverScripts(in: repo.path)
        }
    }

    private func addURL() {
        let text = newURL.trimmingCharacters(in: .whitespaces)
        guard isSafeWorkspaceURL(text), !plan.urls.contains(text) else { return }
        plan.urls.append(text)
        newURL = ""
    }
}

// MARK: - Settings

@MainActor
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var shortcutOn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Project folders", detail: "MacBolt finds every git project in these, \(model.settings.scanDepth) levels down")
                    Card(padding: 8) {
                        ForEach(model.settings.repoRoots, id: \.self) { root in
                            HStack {
                                Image(systemName: "folder").foregroundStyle(.secondary)
                                Text(root).font(.system(.callout, design: .monospaced))
                                Spacer()
                                IconButton(symbol: "minus.circle", help: "Stop looking here") {
                                    model.saveSettings(roots: model.settings.repoRoots.filter { $0 != root }, shortcut: model.settings.shortcut)
                                }
                            }
                            .padding(.horizontal, 6)
                        }
                        Button("Add Folder…") { model.addProjectFolders() }.padding(6)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Apps")
                    Card {
                        row("Terminal") {
                            Picker("", selection: $model.terminalID) {
                                Text("Default for .command files").tag("")
                                ForEach(model.terminals) { Text($0.name).tag($0.bundleID) }
                            }.labelsHidden().fixedSize().frame(width: 300, alignment: .leading)
                        }
                        row("Editor") {
                            Picker("", selection: $model.editorID) {
                                Text(model.editors.first.map { "First found (\($0.name))" } ?? "Finder").tag("")
                                ForEach(model.editors) { Text($0.name).tag($0.bundleID) }
                            }.labelsHidden().fixedSize().frame(width: 300, alignment: .leading)
                        }
                        row("Agents found") {
                            Text(model.availableAgents.isEmpty ? "None. Add yours under runtimes in settings.json."
                                 : model.availableAgents.map { $0.name }.joined(separator: ", "))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Appearance")
                    Card {
                        row("Theme") {
                            Picker("", selection: $model.appearance) {
                                ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 240)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Keyboard shortcut")
                    Card {
                        Toggle("Open or close MacBolt from any app with a shortcut", isOn: $shortcutOn)
                            .toggleStyle(.switch)
                            .onChange(of: shortcutOn) { _, on in saveShortcut(on) }
                        if shortcutOn {
                            row("Shortcut") {
                                ShortcutRecorder(value: model.settings.shortcut, onPause: model.onPauseShortcut) { text in
                                    if case .doubleTap? = parseHotkey(text) { requestAccessibility() }
                                    model.saveSettings(roots: model.settings.repoRoots, shortcut: text)
                                }
                            }
                            if let problem = model.shortcutProblem {
                                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundColor(.orange)
                            }
                            Text(shortcutNote).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Files", detail: tildePath(Paths.dir.path))
                    Card {
                        HStack(spacing: 8) {
                            Button("Edit Commands") { model.onEditFile(Paths.commands) }
                            Button("Edit Settings") { model.onEditFile(Paths.settings) }
                            Button("Show Config Folder") { model.open(Paths.dir) }
                            Spacer()
                            Button("Run Setup Again") { model.onSetup() }
                        }
                        Text("MacBolt reads both files each time it opens. commands.json is your command library; settings.json holds folders, agents, the reports folder and the optional container launcher.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "About")
                    Card {
                        HStack {
                            Text("MacBolt " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).font(.callout.weight(.semibold))
                            Text("MIT licensed. Runs entirely on this Mac and sends nothing anywhere.").font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Button("Website") { model.open(URL(string: "https://macbolt.dev")!) }.buttonStyle(.link)
                            Button("Source Code") { model.open(URL(string: "https://github.com/klappe-pm/macbolt")!) }.buttonStyle(.link)
                        }
                        Text("To uninstall, quit MacBolt and run ./scripts/uninstall.sh from the source folder, or drag MacBolt from Applications to the Trash and delete " + tildePath(Paths.dir.path) + ".")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(24)
        }
        .onAppear {
            shortcutOn = !model.settings.shortcut.isEmpty
        }
    }

    private var shortcutNote: String {
        if case .doubleTap(let character)? = parseHotkey(model.settings.shortcut) {
            return "MacBolt watches for two \(character) typed within 0.4 seconds. It needs the Accessibility permission to see keys typed in other apps, and it only compares each key with \(character); it stores and sends nothing. The two characters still reach the app you typed them in."
        }
        return "A key combination is registered with macOS and needs no permission. If another app already uses it, pick a different one."
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).frame(width: 120, alignment: .leading)
            content()
            Spacer()
        }
    }

    private func saveShortcut(_ on: Bool) {
        let current = model.settings.shortcut
        let value = on ? (current.isEmpty ? "==" : current) : ""
        if on && current.isEmpty { requestAccessibility() }
        if value != current { model.saveSettings(roots: model.settings.repoRoots, shortcut: value) }
    }
}

// MARK: - Overlays

@MainActor
struct RunCard: View {
    @ObservedObject var model: AppModel
    @FocusState private var focused: String?

    var body: some View {
        if let run = model.pending {
            VStack(alignment: .leading, spacing: 12) {
                Text(run.title).font(.title2.weight(.bold))
                Text(model.previewCommand)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text("Run in").font(.callout).foregroundStyle(.secondary)
                    ProjectPicker(model: model)
                }
                ForEach(run.fields, id: \.self) { name in
                    TextField(name, text: Binding(get: { model.fieldValues[name] ?? "" }, set: { model.fieldValues[name] = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .focused($focused, equals: name)
                        .onSubmit { model.confirmPending() }
                }
                if run.danger {
                    Label("This can discard work and cannot be undone.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.weight(.semibold)).foregroundColor(.orange)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { model.pending = nil }.keyboardShortcut(.cancelAction)
                    Button(run.danger ? "Run Anyway" : "Run") { model.confirmPending() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.canRun)
                }
            }
            .padding(22)
            .frame(width: 500)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(nsColor: .windowBackgroundColor)))
            .shadow(color: .black.opacity(0.3), radius: 24, y: 8)
            .onAppear { DispatchQueue.main.async { focused = run.fields.first } }
        }
    }
}

@MainActor
struct ConfirmCard: View {
    @ObservedObject var model: AppModel
    let ask: Confirmation

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ask.title).font(.title3.weight(.bold))
            Text(ask.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { model.confirmation = nil }.keyboardShortcut(.cancelAction)
                Button(ask.button) {
                    let action = ask.action
                    model.confirmation = nil
                    action()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(nsColor: .windowBackgroundColor)))
        .shadow(color: .black.opacity(0.3), radius: 24, y: 8)
    }
}
