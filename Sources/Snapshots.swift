import AppKit
import SwiftUI

// `MacBolt --snapshots <folder>` renders each section with made-up projects into PNG files,
// for the README and the website. Nothing on this Mac is scanned, opened or run.

@MainActor
enum Snapshots {
    static func demoModel() -> AppModel {
        let model = AppModel()
        model.demo = true
        let home = NSHomeDirectory()
        let now = Date()
        func repo(_ name: String, _ branch: String, _ minutes: Double, web: Bool = true) -> Repo {
            var r = Repo(name: name, path: home + "/Code/" + name,
                         webURL: web ? URL(string: "https://github.com/example/" + name) : nil)
            r.branch = branch
            r.lastActive = now.addingTimeInterval(-minutes * 60)
            return r
        }
        var settings = Settings()
        settings.repoRoots = ["~/Code"]
        settings.shortcut = "=="
        model.settings = settings
        model.terminals = [AppChoice(name: "Ghostty", bundleID: "com.mitchellh.ghostty", url: URL(fileURLWithPath: "/Applications/Ghostty.app"))]
        // Fixed, so screenshots never show what is installed on the Mac that renders them.
        model.editors = [AppChoice(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode", url: URL(fileURLWithPath: "/Applications/Visual Studio Code.app"))]
        model.availableAgents = Settings.defaultRuntimes
        if let bundled = Bundle.main.url(forResource: "commands", withExtension: "json"),
           let data = try? Data(contentsOf: bundled),
           let nodes = try? JSONDecoder().decode([CommandNode].self, from: data) {
            model.loadDemoCommands(nodes)
        }
        let repos = [
            repo("storefront", "feat/checkout", 4),
            repo("pricing-api", "main", 38),
            repo("agent-playground", "try-tools", 95),
            repo("docs-site", "main", 60 * 26),
            repo("ml-notebooks", "main", 60 * 50, web: false),
            repo("ios-companion", "release/2.4", 60 * 24 * 4),
            repo("infra", "main", 60 * 24 * 9),
            repo("design-tokens", "main", 60 * 24 * 15)
        ]
        let p = { (name: String) in home + "/Code/" + name }
        model.setScan(
            repos: repos,
            listeners: [
                Listener(pid: 48211, command: "node", port: 3000, addresses: ["127.0.0.1"], directory: p("storefront")),
                Listener(pid: 48390, command: "node", port: 5173, addresses: ["::1"], directory: p("docs-site")),
                Listener(pid: 50122, command: "Python", port: 8000, addresses: ["*"], directory: p("pricing-api"))
            ],
            containers: [
                ContainerInfo(name: "storefront-db-1", image: "postgres:16", status: "Up 2 hours", ports: "5432/tcp", engine: "Docker", folder: p("storefront")),
                ContainerInfo(name: "storefront-cache-1", image: "redis:7", status: "Up 2 hours", ports: "6379/tcp", engine: "Docker", folder: p("storefront"))
            ],
            agents: [
                Session(pid: 51877, command: "claude", directory: p("storefront"), started: now.addingTimeInterval(-38 * 60)),
                Session(pid: 52004, command: "codex", directory: p("agent-playground"), started: now.addingTimeInterval(-2 * 3600 - 600))
            ],
            jobs: [
                LaunchJob(label: "homebrew.mxcl.postgresql@16", scope: .user, plistPath: home + "/Library/LaunchAgents/homebrew.mxcl.postgresql@16.plist",
                          program: "/opt/homebrew/opt/postgresql@16/bin/postgres", pid: 812, lastExit: 0, loaded: true, runAtLoad: true, keepAlive: true, logPath: nil),
                LaunchJob(label: "local.notes.backup", scope: .user, plistPath: home + "/Library/LaunchAgents/local.notes.backup.plist",
                          program: home + "/bin/backup-notes.sh", pid: nil, lastExit: 1, loaded: true, runAtLoad: false, keepAlive: false, logPath: nil),
                LaunchJob(label: "local.model-server", scope: .user, plistPath: home + "/Library/LaunchAgents/local.model-server.plist",
                          program: "/usr/local/bin/model-server", pid: 977, lastExit: 0, loaded: true, runAtLoad: true, keepAlive: true, logPath: nil),
                LaunchJob(label: "homebrew.mxcl.redis", scope: .user, plistPath: home + "/Library/LaunchAgents/homebrew.mxcl.redis.plist",
                          program: "/opt/homebrew/opt/redis/bin/redis-server", pid: nil, lastExit: 0, loaded: true, runAtLoad: true, keepAlive: false, logPath: nil),
                LaunchJob(label: "com.example.updater", scope: .allUsers, plistPath: "/Library/LaunchAgents/com.example.updater.plist",
                          program: "/Library/Application Support/Example/updater", pid: 640, lastExit: 0, loaded: true, runAtLoad: true, keepAlive: false, logPath: nil),
                LaunchJob(label: "com.example.vpn.helper", scope: .system, plistPath: "/Library/LaunchDaemons/com.example.vpn.helper.plist",
                          program: "/Library/PrivilegedHelperTools/com.example.vpn.helper", pid: 233, lastExit: 0, loaded: true, runAtLoad: true, keepAlive: true, logPath: nil)
            ],
            windows: [TerminalWindow(id: 1, title: "storefront — claude"), TerminalWindow(id: 2, title: "pricing-api — uvicorn"),
                      TerminalWindow(id: 3, title: "~ — zsh")])
        model.selectedPath = p("storefront")
        model.scripts = [
            ProjectScript(name: "dev", command: "pnpm run 'dev'", source: "pnpm", isDevServer: true),
            ProjectScript(name: "build", command: "pnpm run 'build'", source: "pnpm", isDevServer: false),
            ProjectScript(name: "lint", command: "pnpm run 'lint'", source: "pnpm", isDevServer: false),
            ProjectScript(name: "test", command: "pnpm run 'test'", source: "pnpm", isDevServer: false),
            ProjectScript(name: "db-reset", command: "make 'db-reset'", source: "make", isDevServer: false),
            ProjectScript(name: "seed", command: "make 'seed'", source: "make", isDevServer: false),
            ProjectScript(name: "up", command: "docker compose -f 'compose.yaml' up -d", source: "compose", isDevServer: true),
            ProjectScript(name: "down", command: "docker compose -f 'compose.yaml' down", source: "compose", isDevServer: false)
        ]
        var plan = WorkspacePlan()
        plan.desktop = 2
        plan.agent = "Claude Code"
        plan.devScript = "pnpm:dev"
        plan.urls = ["http://localhost:3000"]
        model.workspaces[p("storefront")] = plan
        var api = WorkspacePlan()
        api.desktop = 3
        api.agent = "Codex"
        model.workspaces[p("pricing-api")] = api
        model.demoEditing = p("storefront")
        model.desktops = 4
        model.desktopShortcuts = [1, 2, 3, 4]
        model.axGranted = true
        return model
    }

    static func render(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            for section in [Section.home, .projects, .commands, .running, .background, .workspaces, .settings] {
                let model = demoModel()
                model.section = section
                if section == .commands { model.category = "All" }
                let view = MainView(model: model).background(Color(nsColor: .windowBackgroundColor))
                save(view, size: windowSize, to: folder.appendingPathComponent("\(section.rawValue.lowercased())-\(name).png"))
            }
            for step in 0..<5 {
                let setup = SetupModel(demo: true)
                setup.step = step
                setup.looking = false
                setup.folders = [FolderChoice(path: "~/Code", projects: 8, chosen: true),
                                 FolderChoice(path: "~/Developer", projects: 3, chosen: true),
                                 FolderChoice(path: "~/Documents/experiments", projects: 2, chosen: false)]
                setup.agents = Settings.defaultRuntimes
                setup.shortcut = true
                setup.axGranted = step > 3
                setup.inDock = false
                let view = SetupView(setup: setup).background(Color(nsColor: .windowBackgroundColor))
                save(view, size: NSSize(width: 660, height: 540), to: folder.appendingPathComponent("setup-\(step + 1)-\(name).png"))
            }
        }
    }

    private static func save<V: View>(_ view: V, size: NSSize, to file: URL) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = NSApp.appearance
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: file) }
        window.orderOut(nil)
    }
}

extension AppModel {
    func loadDemoCommands(_ nodes: [CommandNode]) {
        var items: [CommandItem] = []
        func walk(_ list: [CommandNode], _ category: String) {
            for node in list where node.title != "-" {
                if let kids = node.children { walk(kids, category.isEmpty ? node.title : category) }
                else if let command = node.command {
                    let danger = node.title.unicodeScalars.first?.value == 0x26A0
                    items.append(CommandItem(id: "\(items.count)", title: danger ? sortKey(node.title) : node.title, category: category,
                                             symbol: danger ? "exclamationmark.triangle.fill" : (categorySymbols[category.lowercased()] ?? "terminal.fill"),
                                             command: command, danger: danger, report: node.report ?? isReportCommand(command)))
                }
            }
        }
        walk(nodes, "")
        commands = items
        categories = ["All"] + Set(items.map { $0.category }).sorted()
    }
}
