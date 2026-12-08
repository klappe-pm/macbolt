import AppKit
import SwiftUI

// The setup window shown on first launch, and from Settings > Run Setup Again.

struct FolderChoice: Identifiable, Hashable {
    var id: String { path }
    let path: String
    var projects: Int
    var chosen: Bool
}

@MainActor
final class SetupModel: ObservableObject {
    @Published var step = 0
    @Published var folders: [FolderChoice] = []
    @Published var looking = true
    @Published var shortcut = false
    @Published var axGranted = accessibilityGranted
    @Published var inDock = false
    @Published var terminalID = UserDefaults.standard.string(forKey: "terminalApp") ?? ""
    @Published var editorID = UserDefaults.standard.string(forKey: "editorApp") ?? ""
    let terminals = installedTerminals()
    let editors = installedEditors()
    var agents: [AgentRuntime] = []
    var demo = false
    var onFinish: () -> Void = {}

    let steps = ["Welcome", "Folders", "Apps", "Shortcut", "Dock"]

    init(demo: Bool = false) {
        self.demo = demo
        if demo { return }
        let current = (try? Data(contentsOf: Paths.settings)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        shortcut = !current.shortcut.isEmpty
        agents = installedAgents(current.runtimes)
        inDock = isInDock(Bundle.main.bundlePath)
        let existing = FileManager.default.fileExists(atPath: Paths.settings.path) ? current.repoRoots : []
        Task.detached(priority: .userInitiated) {
            var roots = suggestedRepoRoots()
            for root in existing where !roots.contains(root) { roots.append(root) }
            let choices = roots.map { root in
                FolderChoice(path: root, projects: findRepoPaths(roots: [root], maxDepth: 3).count,
                             chosen: existing.isEmpty ? true : existing.contains(root))
            }
            await MainActor.run {
                self.folders = choices
                self.looking = false
            }
        }
    }

    var projectCount: Int { return folders.filter { $0.chosen }.reduce(0) { $0 + $1.projects } }

    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose the folders where you keep your code."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = tildePath(url.path)
            if let i = folders.firstIndex(where: { $0.path == path }) {
                folders[i].chosen = true
            } else {
                folders.append(FolderChoice(path: path, projects: findRepoPaths(roots: [url.path], maxDepth: 3).count, chosen: true))
            }
        }
    }

    func keepInDock() {
        inDock = addToDock(Bundle.main.bundlePath)
    }

    func finish() {
        if !demo {
            let roots = folders.filter { $0.chosen }.map { $0.path }
            let data = Settings.merged(into: try? Data(contentsOf: Paths.settings), repoRoots: roots, shortcut: shortcut ? "==" : "")
            try? writePrivate(data, to: Paths.settings)
            UserDefaults.standard.set(terminalID, forKey: "terminalApp")
            UserDefaults.standard.set(editorID, forKey: "editorApp")
            UserDefaults.standard.set(true, forKey: "onboarded")
        }
        onFinish()
    }
}

@MainActor
struct SetupView: View {
    @ObservedObject var setup: SetupModel
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            // Progress
            HStack(spacing: 6) {
                ForEach(Array(setup.steps.enumerated()), id: \.offset) { index, name in
                    HStack(spacing: 6) {
                        Circle().fill(index <= setup.step ? Color.accentColor : Color.primary.opacity(0.15)).frame(width: 8, height: 8)
                        Text(name).font(.caption.weight(index == setup.step ? .bold : .regular))
                            .foregroundStyle(index == setup.step ? .primary : .secondary)
                    }
                    if index < setup.steps.count - 1 {
                        Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 22)

            Group {
                switch setup.step {
                case 0: welcome
                case 1: folders
                case 2: apps
                case 3: shortcut
                default: dock
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 40)
            .padding(.top, 26)

            Divider()
            HStack {
                if setup.step > 0 { Button("Back") { setup.step -= 1 } }
                Spacer()
                if setup.step < setup.steps.count - 1 {
                    Button(setup.step == 0 ? "Get Started" : "Continue") { setup.step += 1 }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Open MacBolt") { setup.finish() }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 660, height: 540)
        .onReceive(timer) { _ in
            if !setup.demo { setup.axGranted = accessibilityGranted }
        }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 26, weight: .heavy)).italic()
            Text(text).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var welcome: some View {
        HStack(alignment: .top, spacing: 28) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().frame(width: 150, height: 150)
            VStack(alignment: .leading, spacing: 18) {
                heading("Bolt it onto your Dock.", "One click on the Dock icon, or == typed anywhere, opens everything you work with:")
                VStack(alignment: .leading, spacing: 12) {
                    point("folder.fill", "Your projects", "Every git project in your folders, with its scripts ready to run.")
                    point("dot.radiowaves.left.and.right", "What is running", "Dev servers, containers, agents and background jobs, in one place.")
                    point("rectangle.3.group.fill", "Workspaces", "Open a project with its editor, terminal, agent and dev server, on the Desktop you choose.")
                    point("terminal.fill", "Commands", "A library of git and dev commands that ask before anything risky.")
                }
                Text("Setup takes a minute. Everything stays on this Mac.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundColor(.accentColor).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Where is your code?", "MacBolt looks for git projects in these folders, three levels down. Pick the ones you use.")
            Card(padding: 8) {
                if setup.looking {
                    HStack { ProgressView().controlSize(.small); Text("Looking in your home folder…").foregroundStyle(.secondary) }.padding(8)
                } else if setup.folders.isEmpty {
                    Text("No code folders found yet. Add the folder where you keep your projects.").foregroundStyle(.secondary).padding(8)
                }
                ForEach($setup.folders) { $folder in
                    HStack {
                        Toggle(isOn: $folder.chosen) {
                            Text(folder.path).font(.system(.body, design: .monospaced))
                        }
                        .toggleStyle(.checkbox)
                        Spacer()
                        Text(folder.projects == 1 ? "1 project" : "\(folder.projects) projects").foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                }
            }
            HStack {
                Button("Add Folder…") { setup.addFolder() }
                Spacer()
                Text("\(setup.projectCount) projects").font(.callout.weight(.semibold))
            }
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Your tools", "MacBolt opens projects in the apps you already use. You can change these later in Settings.")
            Card {
                HStack {
                    Text("Terminal").frame(width: 110, alignment: .leading)
                    Picker("", selection: $setup.terminalID) {
                        Text("Default for .command files").tag("")
                        ForEach(setup.terminals) { Text($0.name).tag($0.bundleID) }
                    }.labelsHidden().fixedSize().frame(width: 300, alignment: .leading)
                    Spacer()
                }
                HStack {
                    Text("Editor").frame(width: 110, alignment: .leading)
                    Picker("", selection: $setup.editorID) {
                        Text(setup.editors.first.map { "First found (\($0.name))" } ?? "Finder").tag("")
                        ForEach(setup.editors) { Text($0.name).tag($0.bundleID) }
                    }.labelsHidden().fixedSize().frame(width: 300, alignment: .leading)
                    Spacer()
                }
                HStack(alignment: .top) {
                    Text("Agents").frame(width: 110, alignment: .leading)
                    Text(setup.agents.isEmpty
                         ? "No coding agent found. When you install Claude Code, Codex or Cursor's agent, MacBolt offers to start it in any project."
                         : setup.agents.map { $0.name }.joined(separator: ", ") + ". MacBolt can start these in any project.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Open it from anywhere", "Optional. Two things use the Accessibility permission; MacBolt works without both.")
            Card {
                Toggle("Type == in any app to open or close MacBolt", isOn: $setup.shortcut).toggleStyle(.switch)
                Text("MacBolt compares each key you type with = and nothing else. It stores nothing and sends nothing. In Settings you can pick another shortcut, such as ⌥Space, which needs no permission.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Card {
                Text("Workspaces on a chosen Desktop").font(.callout.weight(.semibold))
                Text("MacBolt switches Desktops by pressing Control and a number for you, the way you would.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Image(systemName: setup.axGranted ? "checkmark.circle.fill" : "lock.circle")
                    .foregroundColor(setup.axGranted ? .green : .orange)
                Text(setup.axGranted ? "Accessibility is on for MacBolt." : "Accessibility is off for MacBolt.")
                Spacer()
                if !setup.axGranted {
                    Button("Turn On in System Settings") {
                        requestAccessibility()
                        openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
                    }
                }
            }
        }
    }

    private var dock: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Keep it in the Dock", "MacBolt lives in the Dock. Click it to open, click again or press Esc to close. Right-click it for settings.")
            HStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 8) {
                    if setup.inDock {
                        Label("MacBolt is in your Dock.", systemImage: "checkmark.circle.fill").foregroundColor(.green).font(.headline)
                    } else {
                        Button("Keep MacBolt in the Dock") { setup.keepInDock() }.controlSize(.large)
                        Text("Adds it at the end of your apps and restarts the Dock. Or right-click its icon, then Options, Keep in Dock.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Card {
                Text("Next").font(.callout.weight(.semibold))
                Text("Pick a project, press Open Workspace, and set the Desktop it opens on under Workspaces.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
