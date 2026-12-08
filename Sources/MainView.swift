import AppKit
import SwiftUI

let windowSize = NSSize(width: 1180, height: 760)

// MARK: - Frame

@MainActor
struct MainView: View {
    @ObservedObject var model: AppModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                Sidebar(model: model)
                    .frame(width: 214)
                Divider()
                VStack(spacing: 0) {
                    header
                    Divider().opacity(0.6)
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .disabled(model.pending != nil || model.confirmation != nil)

            if model.pending != nil || model.confirmation != nil {
                Color.black.opacity(0.18).ignoresSafeArea()
                    .onTapGesture { model.pending = nil; model.confirmation = nil }
            }
            if model.pending != nil { RunCard(model: model) }
            if let ask = model.confirmation { ConfirmCard(model: model, ask: ask) }

            if !model.flash.isEmpty {
                VStack {
                    Spacer()
                    Label(model.flash, systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor)))
                        .overlay(Capsule().stroke(Color.primary.opacity(0.1)))
                        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                        .padding(.bottom, 18)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .frame(width: windowSize.width, height: windowSize.height)
        .onExitCommand { escape() }
        .onAppear { focusSearch() }
        .onChange(of: model.showCount) { focusSearch() }
        .onChange(of: model.section) { focusSearch() }
        .onChange(of: model.focusRequest) { focusSearch() }
        .onChange(of: model.query) {
            // In Projects the first match is selected as you type, so Return opens it.
            if model.section == .projects, !model.query.isEmpty, let first = model.visibleRepos.first, first.path != model.selectedPath {
                model.selectedPath = first.path
            }
        }
    }

    private func escape() {
        if model.confirmation != nil { model.confirmation = nil }
        else if model.pending != nil { model.pending = nil }
        else if !model.query.isEmpty { model.query = "" }
        else { model.onClose(true) }
    }

    private func focusSearch() {
        DispatchQueue.main.async { searchFocused = [.home, .projects, .commands, .background].contains(model.section) }
    }

    private var searchPrompt: String {
        switch model.section {
        case .home: return "Open a project, run a command…"
        case .projects: return "Find a project"
        case .commands: return "Find a command"
        case .background: return "Find a job"
        default: return ""
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.section.rawValue).font(.title2.weight(.bold))
                Text(model.section.subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !searchPrompt.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(searchPrompt, text: $model.query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit(submitSearch)
                        .onKeyPress(.upArrow) { move(-1) }
                        .onKeyPress(.downArrow) { move(1) }
                    if !model.query.isEmpty {
                        Button(action: { model.query = "" }) {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(width: model.section == .home ? 320 : 260)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
            }
            if let scan = model.lastScan {
                TimelineView(.periodic(from: .now, by: 15)) { _ in
                    Text(model.scanning ? "Scanning…" : "Scanned " + ago(scan))
                        .font(.caption).foregroundStyle(.tertiary).monospacedDigit()
                }
            }
            Button(action: { model.onRefresh() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.body.weight(.semibold))
                    .rotationEffect(.degrees(model.scanning ? 360 : 0))
                    .animation(model.scanning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: model.scanning)
            }
            .buttonStyle(.plain)
            .help("Scan again (⌘R)")
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }

    private func submitSearch() {
        switch model.section {
        case .home:
            let results = model.quickResults
            if results.indices.contains(model.cursor) { results[model.cursor].action() }
        case .projects:
            if let repo = model.selectedRepo, model.visibleRepos.contains(where: { $0.path == repo.path }) {
                model.openWorkspace(repo)
            } else if let first = model.visibleRepos.first {
                model.selectedPath = first.path
            }
        case .commands:
            let items = model.flatCommands
            if items.indices.contains(model.cursor) { model.activate(items[model.cursor]) }
        default: break
        }
    }

    /// The arrow keys in the search field move through the list below it.
    private func move(_ step: Int) -> KeyPress.Result {
        switch model.section {
        case .home:
            let count = model.quickResults.count
            guard count > 0 else { return .ignored }
            model.cursor = min(max(model.cursor + step, 0), count - 1)
        case .projects:
            let repos = model.visibleRepos
            guard !repos.isEmpty else { return .ignored }
            let index = repos.firstIndex(where: { $0.path == model.selectedPath }).map { $0 + step } ?? 0
            model.selectedPath = repos[min(max(index, 0), repos.count - 1)].path
        case .commands:
            let count = model.flatCommands.count
            guard count > 0 else { return .ignored }
            model.cursor = min(max(model.cursor + step, 0), count - 1)
        default:
            return .ignored
        }
        model.cursorShown = true
        return .handled
    }

    @ViewBuilder
    private var content: some View {
        switch model.section {
        case .home:
            if model.query.trimmingCharacters(in: .whitespaces).isEmpty { HomeView(model: model) } else { QuickResultsView(model: model) }
        case .projects: ProjectsView(model: model)
        case .commands: CommandsView(model: model)
        case .running: RunningView(model: model)
        case .background: BackgroundView(model: model)
        case .workspaces: WorkspacesView(model: model)
        case .settings: SettingsView(model: model)
        }
    }
}

// MARK: - Sidebar

@MainActor
struct Sidebar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                    .resizable()
                    .frame(width: 30, height: 30)
                Text("MacBolt").font(.title3.weight(.heavy)).italic()
            }
            .padding(.horizontal, 10)
            .padding(.top, 20)
            .padding(.bottom, 16)

            ForEach(Section.allCases.filter { $0 != .settings }) { section in
                row(section)
            }
            Spacer()
            if !model.repos.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("COMMANDS RUN IN").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                    Menu {
                        ProjectPickerItems(model: model)
                    } label: {
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.selectedRepo?.name ?? (model.selectedPath == NSHomeDirectory() ? "Home folder" : "Choose a project"))
                                    .font(.callout.weight(.semibold)).lineLimit(1)
                                if let branch = model.selectedRepo?.branch, !branch.isEmpty {
                                    Label(branch, systemImage: "arrow.triangle.branch")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
                        .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .help("Where commands, scripts and the search on Home run")
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)
            }
            row(.settings)
                .padding(.bottom, 14)
        }
        .padding(.horizontal, 10)
        .background(Color.primary.opacity(0.03))
    }

    private func count(_ section: Section) -> Int {
        switch section {
        case .running: return model.runningCount
        case .background: return model.launchJobs.filter { !$0.label.hasPrefix("com.apple.") && $0.isRunning }.count
        case .projects: return model.repos.count
        default: return 0
        }
    }

    private func row(_ section: Section) -> some View {
        let selected = model.section == section
        return HoverRow(selected: selected, action: { model.section = section }) {
            Image(systemName: section.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(selected ? .accentColor : .secondary)
                .frame(width: 20)
            Text(section.rawValue).font(.body.weight(selected ? .semibold : .regular))
            Spacer()
            if count(section) > 0 {
                Text("\(count(section))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundColor(section == .running ? .green : .secondary)
            }
        }
    }
}

// MARK: - Home

@MainActor
struct HomeView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    StatCard(title: "Local servers", value: model.listeners.count, symbol: "network",
                             warn: model.listeners.contains { $0.exposed }) { go("servers") }
                    StatCard(title: "Containers", value: model.containers.count, symbol: "shippingbox.fill") { go("containers") }
                    StatCard(title: "Agents working", value: model.agents.count, symbol: "sparkles") { go("agents") }
                    StatCard(title: "Background jobs", value: model.launchJobs.filter { !$0.label.hasPrefix("com.apple.") && $0.isRunning }.count,
                             symbol: "gearshape.2.fill") { model.section = .background }
                }

                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Recent projects", detail: "by last git activity")
                    if model.repos.isEmpty {
                        Card {
                            EmptyState(symbol: "folder.badge.questionmark", title: "No projects yet",
                                       message: "MacBolt looks for git projects in the folders you choose. Add the folder where you keep your code.",
                                       button: "Add Folder…", action: { model.addProjectFolders() })
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(model.recentRepos.prefix(6)) { repo in
                                ProjectCard(model: model, repo: repo)
                            }
                        }
                    }
                }

                if !model.listeners.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        GroupTitle(title: "Running locally")
                        Card(padding: 6) {
                            ForEach(model.listeners) { listener in ListenerRow(model: model, listener: listener) }
                        }
                    }
                }

                if !model.recentCommands.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        GroupTitle(title: "Run again", detail: model.selectedRepo.map { "in " + $0.name } ?? "")
                        FlowRow(spacing: 8) {
                            ForEach(model.recentCommands.prefix(4)) { item in
                                ActionButton(title: item.title, symbol: item.symbol) { model.activate(item) }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func go(_ group: String) {
        model.runningFocus = group
        model.section = .running
    }
}

/// A count on Home that opens the list it counts.
struct StatCard: View {
    let title: String
    let value: Int
    let symbol: String
    var warn = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: symbol).foregroundColor(value > 0 ? .accentColor : .secondary)
                    Spacer()
                    if warn {
                        Label("open to network", systemImage: "exclamationmark.triangle.fill")
                            .labelStyle(.iconOnly)
                            .foregroundColor(.orange)
                            .help("A server is reachable from other machines on your network. Click to see which.")
                    }
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                        .opacity(hovering ? 1 : 0)
                }
                Text("\(value)").font(.system(size: 30, weight: .bold).monospacedDigit())
                Text(title).font(.callout).foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(hovering ? 0.08 : 0.045)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(hovering ? 0.12 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Show " + title.lowercased())
    }
}

/// What the search on Home found. The arrow keys move the highlight and Return runs it.
@MainActor
struct QuickResultsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let results = model.quickResults
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if results.isEmpty {
                        EmptyState(symbol: "magnifyingglass", title: "Nothing matches",
                                   message: "Search finds projects, the scripts of the project commands run in, your command library and sections.")
                    } else {
                        GroupTitle(title: "Results", detail: "↑↓ to choose, Return to open, Esc to go back")
                        Card(padding: 6) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                                HoverRow(selected: index == model.cursor, hint: result.kind == "Go to" ? "Open" : (result.kind == "Project" ? "Open" : "Run"),
                                         action: { result.action() }) {
                                    Image(systemName: result.symbol).foregroundColor(.accentColor).frame(width: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(result.title).font(.callout.weight(.semibold)).lineLimit(1)
                                        Text(result.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                                    }
                                    Spacer()
                                    Badge(text: result.kind)
                                }
                                .id(result.id)
                            }
                        }
                    }
                }
                .padding(24)
            }
            .onChange(of: model.cursor) {
                if results.indices.contains(model.cursor) { proxy.scrollTo(results[model.cursor].id) }
            }
        }
    }
}

@MainActor
struct ProjectCard: View {
    @ObservedObject var model: AppModel
    let repo: Repo

    var body: some View {
        Card {
            HStack(spacing: 10) {
                SymbolTile(symbol: "folder.fill", tint: .accentColor, size: 34, active: model.isActive(repo))
                VStack(alignment: .leading, spacing: 2) {
                    Text(repo.name).font(.headline).lineLimit(1)
                    Text([repo.branch, ago(repo.lastActive)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture {
                model.selectedPath = repo.path
                model.section = .projects
            }
            HStack(spacing: 6) {
                ActionButton(title: "Workspace", symbol: "rectangle.3.group.fill",
                             help: "Open on " + model.plan(for: repo).desktopTitle) { model.openWorkspace(repo) }
                IconButton(symbol: "terminal", help: "Open in " + model.terminalName) {
                    model.openTerminal(directory: repo.path, command: nil)
                }
                IconButton(symbol: "chevron.left.forwardslash.chevron.right", help: "Open in " + (model.editor?.name ?? "Finder")) {
                    model.openInEditor(repo)
                }
                Spacer()
                ForEach(model.listeners(for: repo).prefix(2)) { listener in
                    Badge(text: ":" + String(listener.port), color: .green)
                }
            }
        }
    }
}

// MARK: - Projects

@MainActor
struct ProjectsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("\(model.visibleRepos.count) projects").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $model.projectSort) {
                        Text("Recent").tag("recent")
                        Text("Name").tag("name")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 130)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(model.visibleRepos) { repo in
                            HoverRow(selected: model.selectedPath == repo.path, action: { model.selectedPath = repo.path }) {
                                SymbolTile(symbol: "folder.fill", tint: .secondary, size: 24, active: model.isActive(repo))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(repo.name).font(.callout.weight(.semibold)).lineLimit(1)
                                    Text(repo.branch.isEmpty ? tildePath(repo.path) : repo.branch)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(ago(repo.lastActive)).font(.caption).foregroundStyle(.tertiary)
                            }
                            .contextMenu { ProjectMenu(model: model, repo: repo) }
                            .id(repo.path)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
                }
                .onChange(of: model.selectedPath) { if let path = model.selectedPath { proxy.scrollTo(path) } }
                }
            }
            .frame(width: 280)
            .layoutPriority(1)
            Divider()
            if let repo = model.selectedRepo {
                ProjectDetail(model: model, repo: repo)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
            } else {
                EmptyState(symbol: "folder", title: model.repos.isEmpty ? "No projects found" : "Choose a project",
                           message: model.repos.isEmpty ? "Add the folder where you keep your code." : "Pick one on the left to see what it can run.",
                           button: model.repos.isEmpty ? "Add Folder…" : nil,
                           action: model.repos.isEmpty ? { model.addProjectFolders() } : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

@MainActor
struct ProjectMenu: View {
    @ObservedObject var model: AppModel
    let repo: Repo

    var body: some View {
        Button("Open Workspace") { model.openWorkspace(repo) }
        Button("Open in " + model.terminalName) { model.openTerminal(directory: repo.path, command: nil) }
        Button("Open in " + (model.editor?.name ?? "Finder")) { model.openInEditor(repo) }
        Button("Show in Finder") { model.reveal(repo.path) }
        if let web = repo.webURL { Button("Open on the Web") { model.open(web) } }
        Divider()
        Button("Copy Path") { model.copy(repo.path) }
        if let web = repo.webURL { Button("Copy Web Address") { model.copy(web.absoluteString) } }
    }
}

@MainActor
struct ProjectDetail: View {
    @ObservedObject var model: AppModel
    let repo: Repo

    private var groupedScripts: [(String, [ProjectScript])] {
        let order = ["npm", "pnpm", "yarn", "bun", "make", "just", "procfile", "compose", "script"]
        let names = ["npm": "package.json", "pnpm": "package.json", "yarn": "package.json", "bun": "package.json",
                     "make": "Makefile", "just": "justfile", "procfile": "Procfile", "compose": "Docker Compose", "script": "Shell scripts"]
        return order.compactMap { source in
            let list = model.scripts.filter { $0.source == source }
            return list.isEmpty ? nil : (names[source] ?? source, list)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Who and where
                HStack(alignment: .top, spacing: 14) {
                    SymbolTile(symbol: "folder.fill", size: 48, active: model.isActive(repo))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(repo.name).font(.title.weight(.bold)).lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 10) {
                            if !repo.branch.isEmpty { Label(repo.branch, systemImage: "arrow.triangle.branch") }
                            if repo.lastActive != .distantPast { Label(ago(repo.lastActive), systemImage: "clock") }
                        }
                        .font(.callout).foregroundStyle(.secondary)
                        Text(tildePath(repo.path)).font(.system(.caption, design: .monospaced)).foregroundStyle(.tertiary)
                            .lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Spacer()
                }

                // Open it
                FlowRow(spacing: 8) {
                    ActionButton(title: "Open Workspace", symbol: "rectangle.3.group.fill", prominent: true,
                                 help: "Opens on " + model.plan(for: repo).desktopTitle) { model.openWorkspace(repo) }
                    ActionButton(title: model.terminalName, symbol: "terminal") { model.openTerminal(directory: repo.path, command: nil) }
                    ActionButton(title: model.editor?.name ?? "Finder", symbol: "chevron.left.forwardslash.chevron.right") { model.openInEditor(repo) }
                    if let web = repo.webURL {
                        ActionButton(title: "Web", symbol: "globe") { model.open(web) }
                    }
                    Menu {
                        if model.availableAgents.isEmpty {
                            Text("No agent found. Add one in Settings.")
                        }
                        ForEach(model.availableAgents, id: \.name) { agent in
                            Button("Start " + agent.name) { model.startAgent(agent, in: repo) }
                        }
                        if model.settings.boxEnabled {
                            Divider()
                            Button("Open in a Container") { model.openBox(repo, agent: nil) }
                            ForEach(model.availableAgents, id: \.name) { agent in
                                Button("Open in a Container with " + agent.name) { model.openBox(repo, agent: agent) }
                            }
                        }
                    } label: {
                        Label("Agent", systemImage: "sparkles")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .padding(.leading, 4)
                }

                // What is running for it
                let servers = model.listeners(for: repo)
                let sessions = model.agents(for: repo)
                let boxes = model.containers(for: repo)
                if !servers.isEmpty || !sessions.isEmpty || !boxes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        GroupTitle(title: "Running now")
                        Card(padding: 6) {
                            ForEach(servers) { ListenerRow(model: model, listener: $0, showProject: false) }
                            ForEach(sessions) { AgentRow(model: model, session: $0, showProject: false) }
                            ForEach(boxes) { ContainerRow(model: model, container: $0) }
                        }
                    }
                }

                // What it can run
                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Scripts", detail: "found in this project, click one to run it in " + model.terminalName)
                    if model.scripts.isEmpty {
                        Card {
                            Text("No package.json scripts, Makefile, justfile, Procfile, Compose file or shell scripts here.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(groupedScripts, id: \.0) { group in
                            Card(padding: 6) {
                                Text(group.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.top, 4)
                                ForEach(group.1) { script in
                                    HoverRow(hint: "Run", action: { model.run(script, in: repo) }) {
                                        Image(systemName: script.isDevServer ? "play.circle.fill" : (sourceSymbols[script.source] ?? "terminal"))
                                            .foregroundColor(script.isDevServer ? .green : .accentColor)
                                            .frame(width: 18)
                                        Text(script.name).font(.callout.weight(.semibold)).lineLimit(1).layoutPriority(1)
                                        if script.isDevServer { Badge(text: "dev server", color: .green) }
                                        Text(script.command).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                                            .help(script.command)
                                        Spacer()
                                    }
                                }
                            }
                        }
                    }
                }

                // Git
                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Git", detail: "from your command library")
                    FlowRow(spacing: 8) {
                        ForEach(quickGit, id: \.id) { item in
                            ActionButton(title: shortTitle(item), symbol: item.symbol) { model.activate(item) }
                        }
                        Button("All Commands") { model.section = .commands }
                            .buttonStyle(.link)
                            .padding(.leading, 4)
                    }
                }

                // Workspace summary
                VStack(alignment: .leading, spacing: 8) {
                    GroupTitle(title: "Workspace")
                    Card {
                        HStack {
                            Text(planSummary(model.plan(for: repo))).font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Button("Edit Workspace") { model.section = .workspaces }.buttonStyle(.link)
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    /// The everyday git commands, picked from the library by what they run.
    private var quickGit: [CommandItem] {
        let wanted = ["git status -sb", "git pull", "git push", "git add -A && git commit -m \"<message>\"", "git switch -c <branch>"]
        return wanted.compactMap { command in model.commands.first(where: { $0.command == command }) }
    }

    private func shortTitle(_ item: CommandItem) -> String {
        switch item.command {
        case "git status -sb": return "Status"
        case "git pull": return "Pull"
        case "git push": return "Push"
        case "git switch -c <branch>": return "New Branch"
        default: return item.command.contains("commit") ? "Commit" : item.title
        }
    }

    func planSummary(_ plan: WorkspacePlan) -> String {
        var parts: [String] = []
        if plan.editor { parts.append(model.editor?.name ?? "the editor") }
        if plan.terminal { parts.append(plan.agent.map { model.terminalName + " with " + $0 } ?? model.terminalName) }
        if let dev = plan.devScript { parts.append("runs " + (dev.split(separator: ":", maxSplits: 1).last.map(String.init) ?? dev)) }
        if plan.pullRequests { parts.append("pull requests") }
        if plan.finder { parts.append("Finder") }
        if !plan.urls.isEmpty { parts.append(plan.urls.count == 1 ? "1 page" : "\(plan.urls.count) pages") }
        let what = parts.isEmpty ? "nothing yet" : parts.joined(separator: ", ")
        return "Opens on \(plan.desktopTitle.lowercased()): \(what)."
    }
}

// MARK: - Rows shared by Home, Projects and Running

@MainActor
struct ListenerRow: View {
    @ObservedObject var model: AppModel
    let listener: Listener
    var showProject = true

    var body: some View {
        HoverRow(action: { if let url = listener.url { model.open(url) } }) {
            StatusDot(color: .green)
            Text(verbatim: ":" + String(listener.port)).font(.system(.callout, design: .monospaced).weight(.semibold)).frame(width: 64, alignment: .leading)
            Text(listener.command).font(.callout)
            if showProject, let repo = model.repo(containing: listener.directory) {
                Text(repo.name).font(.callout).foregroundStyle(.secondary)
            }
            if listener.exposed {
                Badge(text: "open to your network", color: .orange)
                    .help("It listens on every network interface, so other machines on your Wi-Fi can reach it. Most dev servers have a --host option to keep it on localhost.")
            }
            Spacer()
            IconButton(symbol: "safari", help: "Open localhost:" + String(listener.port)) { if let url = listener.url { model.open(url) } }
            if let dir = listener.directory {
                IconButton(symbol: "folder", help: "Show its folder") { model.reveal(dir) }
            }
            StopButton(help: "Stop " + listener.command + " on port " + String(listener.port)) { model.stop(listener) }
        }
    }
}

@MainActor
struct AgentRow: View {
    @ObservedObject var model: AppModel
    let session: Session
    var showProject = true

    var body: some View {
        HoverRow {
            Image(systemName: "sparkles").foregroundColor(.purple).frame(width: 18)
            Text(agentCommands[session.command] ?? session.command).font(.callout.weight(.semibold))
            Text(showProject ? (model.repo(containing: session.directory)?.name ?? tildePath(session.directory)) : tildePath(session.directory))
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            if let started = session.started {
                Text("running " + duration(since: started)).font(.caption).foregroundStyle(.secondary)
                    .help("Process " + String(session.pid) + ", started " + started.formatted(date: .abbreviated, time: .shortened))
            }
            IconButton(symbol: "macwindow", help: "Show the window it runs in") { model.showTerminal(of: session) }
            IconButton(symbol: "folder", help: "Show its folder") { model.reveal(session.directory) }
            StopButton(help: "Stop this agent") { model.stop(session) }
        }
    }
}

@MainActor
struct ContainerRow: View {
    @ObservedObject var model: AppModel
    let container: ContainerInfo

    var body: some View {
        HoverRow {
            Image(systemName: "shippingbox.fill").foregroundColor(.blue).frame(width: 18)
            Text(container.name).font(.callout.weight(.semibold)).lineLimit(1)
            Text(container.image).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Text(container.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            IconButton(symbol: "terminal", help: "Open a shell inside") { model.enter(container) }
            IconButton(symbol: "doc.plaintext", help: "Follow its logs") { model.logs(container) }
            if container.engine == "Docker" {
                StopButton(help: "Stop the container") { model.stop(container) }
            }
        }
    }
}
