import Foundation

// Reading what is on this Mac: a project's scripts, background jobs, listening ports,
// containers and Desktops. The parsers take text so the tests can feed them samples;
// the callers in System.swift supply the real command output.

// MARK: - Project scripts

/// Something a project knows how to run: an npm script, a make target, a shell script.
struct ProjectScript: Identifiable, Hashable {
    var id: String { source + ":" + name }
    let name: String
    let command: String
    /// "npm", "pnpm", "yarn", "bun", "make", "just", "script", "procfile" or "compose".
    let source: String
    /// Likely starts a local server you keep running while you work.
    let isDevServer: Bool
}

private let devNames: Set<String> = ["dev", "start", "serve", "server", "preview", "watch", "web", "storybook"]

func looksLikeDevServer(_ name: String) -> Bool {
    let lower = name.lowercased()
    if devNames.contains(lower) { return true }
    return lower.hasPrefix("dev:") || lower.hasSuffix(":dev") || lower.hasPrefix("start:") || lower == "up"
}

/// The package manager a JavaScript project uses, from its lock file.
func packageManager(in files: Set<String>) -> String {
    if files.contains("pnpm-lock.yaml") { return "pnpm" }
    if files.contains("yarn.lock") { return "yarn" }
    if files.contains("bun.lockb") || files.contains("bun.lock") { return "bun" }
    return "npm"
}

func packageScripts(json: Data, manager: String) -> [ProjectScript] {
    guard let object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
          let scripts = object["scripts"] as? [String: Any] else { return [] }
    return scripts.keys.sorted().compactMap { name in
        guard scripts[name] is String, !name.hasPrefix("-") else { return nil }
        // npm runs "prebuild" and "postbuild" around "build" by itself.
        for hook in ["pre", "post"] where name.hasPrefix(hook) {
            let base = String(name.dropFirst(hook.count))
            if scripts[base] != nil || base == "install" || base == "publish" || base == "pack" { return nil }
        }
        return ProjectScript(name: name, command: manager + " run " + shellQuote(name), source: manager,
                             isDevServer: looksLikeDevServer(name))
    }
}

/// Targets a person would type: not pattern rules, not variables, not dot targets.
func makeTargets(_ text: String) -> [String] {
    var names: [String] = []
    for line in text.components(separatedBy: .newlines) {
        guard let first = line.first, first.isLetter || first.isNumber else { continue }
        guard let colon = line.firstIndex(of: ":") else { continue }
        let after = line[line.index(after: colon)...]
        if after.hasPrefix("=") || after.hasPrefix(":") { continue }
        let head = line[..<colon]
        if head.contains("=") || head.contains("%") || head.contains("$") { continue }
        for word in head.split(separator: " ") {
            let name = String(word)
            if name.allSatisfy({ $0.isLetter || $0.isNumber || "-_./".contains($0) }) && !names.contains(name) {
                names.append(name)
            }
        }
    }
    return names
}

func justRecipes(_ text: String) -> [String] {
    var names: [String] = []
    for line in text.components(separatedBy: .newlines) {
        guard let first = line.first, first.isLetter || first == "_" else { continue }
        guard let colon = line.firstIndex(of: ":") else { continue }
        let after = line[line.index(after: colon)...]
        if after.hasPrefix("=") { continue }
        let head = line[..<colon].trimmingCharacters(in: .whitespaces)
        if head.hasPrefix("set ") || head.hasPrefix("export ") || head.hasPrefix("alias ") || head.contains(":=") { continue }
        guard let name = head.split(separator: " ").first.map(String.init),
              name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { continue }
        if !name.hasPrefix("_") && !names.contains(name) { names.append(name) }
    }
    return names
}

func procfileEntries(_ text: String) -> [(name: String, command: String)] {
    var entries: [(String, String)] = []
    for line in text.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") { continue }
        guard let colon = trimmed.firstIndex(of: ":") else { continue }
        let name = String(trimmed[..<colon])
        let command = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, !command.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) {
            entries.append((name, command))
        }
    }
    return entries
}

/// Everything runnable in a project folder, in a stable order.
func discoverScripts(in directory: String) -> [ProjectScript] {
    let fm = FileManager.default
    let base = URL(fileURLWithPath: directory)
    let files = Set((try? fm.contentsOfDirectory(atPath: directory)) ?? [])
    var result: [ProjectScript] = []

    if files.contains("package.json"), let data = readSmallData(base.appendingPathComponent("package.json")) {
        result += packageScripts(json: data, manager: packageManager(in: files))
    }
    for name in ["Makefile", "makefile", "GNUmakefile"] where files.contains(name) {
        if let text = readSmallFile(base.appendingPathComponent(name)) {
            result += makeTargets(text).map {
                ProjectScript(name: $0, command: "make " + shellQuote($0), source: "make", isDevServer: looksLikeDevServer($0))
            }
        }
        break
    }
    for name in ["justfile", "Justfile", ".justfile"] where files.contains(name) {
        if let text = readSmallFile(base.appendingPathComponent(name)) {
            result += justRecipes(text).map {
                ProjectScript(name: $0, command: "just " + shellQuote($0), source: "just", isDevServer: looksLikeDevServer($0))
            }
        }
        break
    }
    if files.contains("Procfile"), let text = readSmallFile(base.appendingPathComponent("Procfile")) {
        result += procfileEntries(text).map {
            ProjectScript(name: $0.name, command: $0.command, source: "procfile", isDevServer: $0.name == "web")
        }
    }
    if let compose = ["compose.yaml", "compose.yml", "docker-compose.yml", "docker-compose.yaml"].first(where: files.contains) {
        let file = shellQuote(compose)
        result.append(ProjectScript(name: "up", command: "docker compose -f \(file) up -d", source: "compose", isDevServer: true))
        result.append(ProjectScript(name: "down", command: "docker compose -f \(file) down", source: "compose", isDevServer: false))
        result.append(ProjectScript(name: "logs", command: "docker compose -f \(file) logs -f", source: "compose", isDevServer: false))
    }
    // Shell scripts at the top and in the usual script folders.
    for folder in ["", "scripts", "bin"] {
        let dir = folder.isEmpty ? base : base.appendingPathComponent(folder)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
        for name in names.sorted() where name.hasSuffix(".sh") && !name.hasPrefix(".") {
            let relative = folder.isEmpty ? name : folder + "/" + name
            let values = try? dir.appendingPathComponent(name).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            result.append(ProjectScript(name: relative, command: "sh " + shellQuote("./" + relative),
                                        source: "script", isDevServer: false))
        }
    }
    return result
}

// MARK: - Background jobs

/// A launchd job: something macOS starts and keeps running for you.
struct LaunchJob: Identifiable, Hashable {
    var id: String { scope.rawValue + ":" + label }
    enum Scope: String, CaseIterable {
        case user = "Your Agents"
        case allUsers = "Agents for All Users"
        case system = "System Daemons"
    }
    let label: String
    let scope: Scope
    let plistPath: String?
    let program: String
    var pid: Int?
    var lastExit: Int?
    var loaded: Bool
    let runAtLoad: Bool
    let keepAlive: Bool
    let logPath: String?

    var isRunning: Bool { return pid != nil }
    /// Loaded, not running, and the last run ended in an error.
    var failed: Bool { return pid == nil && (lastExit ?? 0) != 0 }
}

/// `launchctl list` prints "PID  Status  Label"; PID is "-" when the job is not running.
func parseLaunchctlList(_ text: String) -> [String: (pid: Int?, status: Int?)] {
    var map: [String: (pid: Int?, status: Int?)] = [:]
    for line in text.components(separatedBy: .newlines).dropFirst() {
        let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { continue }
        let label = String(parts[2]).trimmingCharacters(in: .whitespaces)
        if label.isEmpty { continue }
        map[label] = (Int(parts[0].trimmingCharacters(in: .whitespaces)), Int(parts[1].trimmingCharacters(in: .whitespaces)))
    }
    return map
}

/// Reads one job's property list. Program is the executable, or the first argument.
func launchJob(plist: URL, scope: LaunchJob.Scope) -> LaunchJob? {
    guard let data = try? Data(contentsOf: plist),
          let dict = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
          let label = dict["Label"] as? String else { return nil }
    let args = dict["ProgramArguments"] as? [String] ?? []
    let program = (dict["Program"] as? String) ?? args.first ?? ""
    let keepAlive: Bool
    if let flag = dict["KeepAlive"] as? Bool { keepAlive = flag } else { keepAlive = dict["KeepAlive"] is [String: Any] }
    return LaunchJob(label: label, scope: scope, plistPath: plist.path, program: program,
                     pid: nil, lastExit: nil, loaded: false,
                     runAtLoad: dict["RunAtLoad"] as? Bool ?? false, keepAlive: keepAlive,
                     logPath: (dict["StandardOutPath"] as? String) ?? (dict["StandardErrorPath"] as? String))
}

// MARK: - Listening ports

/// A program on this Mac that accepts connections on a TCP port.
struct Listener: Identifiable, Hashable {
    var id: String { "\(pid):\(port)" }
    let pid: Int
    let command: String
    let port: Int
    /// Every address it listens on, such as "127.0.0.1" or "*".
    var addresses: [String]
    var directory: String?

    /// Listening on all interfaces means other machines on your network can reach it.
    var exposed: Bool {
        return addresses.contains { $0 == "*" || $0 == "0.0.0.0" || $0 == "[::]" || $0 == "::" }
    }
    var url: URL? { return URL(string: "http://localhost:\(port)/") }
}

/// Parses `lsof -nP -iTCP -sTCP:LISTEN -F pcn`: "p" starts a process, "c" names it,
/// "n" gives each address as "host:port".
func parseListeners(_ text: String) -> [Listener] {
    var byKey: [String: Listener] = [:]
    var order: [String] = []
    var pid = 0
    var command = ""
    for line in text.split(separator: "\n") {
        guard let kind = line.first else { continue }
        let value = String(line.dropFirst())
        switch kind {
        case "p": pid = Int(value) ?? 0
        case "c": command = value
        case "n":
            guard let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
            let host = String(value[..<colon])
            let key = "\(pid):\(port)"
            if byKey[key] == nil {
                byKey[key] = Listener(pid: pid, command: command, port: port, addresses: [], directory: nil)
                order.append(key)
            }
            if !(byKey[key]!.addresses.contains(host)) { byKey[key]!.addresses.append(host) }
        default: break
        }
    }
    return order.compactMap { byKey[$0] }.sorted { $0.port < $1.port }
}

/// Parses `lsof -a -d cwd -F pn`: each process and its working folder.
func parseWorkingFolders(_ text: String) -> [Int: String] {
    var map: [Int: String] = [:]
    var pid = 0
    for line in text.split(separator: "\n") {
        guard let kind = line.first else { continue }
        let value = String(line.dropFirst())
        if kind == "p" { pid = Int(value) ?? 0 } else if kind == "n", pid != 0 { map[pid] = value }
    }
    return map
}

/// Processes that are part of the system or of apps, not something you started while coding.
let systemListeners: Set<String> = [
    "rapportd", "ControlCe", "ControlCenter", "sharingd", "AirPlayXPCHelper", "launchd", "mDNSResponder",
    "remoted", "identityservicesd", "WiFiAgent", "UserEventAgent", "netbiosd", "Spotify", "Dropbox", "Raycast",
    "figma_agent", "Adobe", "com.docker.backend", "Code Helper", "Cursor Helper", "Electron"
]

// MARK: - Containers

struct ContainerInfo: Identifiable, Hashable {
    var id: String { engine + ":" + name }
    let name: String
    let image: String
    let status: String
    let ports: String
    /// "Docker" or "Apple container".
    let engine: String
    /// The folder a Compose project was started from, when Docker says.
    let folder: String?
}

/// Parses `docker ps --format '{{json .}}'`, one JSON object per line.
func parseDockerPS(_ text: String) -> [ContainerInfo] {
    var result: [ContainerInfo] = []
    for line in text.split(separator: "\n") {
        guard let data = line.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
        let labels = (dict["Labels"] as? String) ?? ""
        var folder: String?
        for pair in labels.split(separator: ",") where pair.hasPrefix("com.docker.compose.project.working_dir=") {
            folder = String(pair.dropFirst("com.docker.compose.project.working_dir=".count))
        }
        result.append(ContainerInfo(name: (dict["Names"] as? String) ?? "container",
                                    image: (dict["Image"] as? String) ?? "",
                                    status: (dict["Status"] as? String) ?? "",
                                    ports: (dict["Ports"] as? String) ?? "",
                                    engine: "Docker", folder: folder))
    }
    return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

// MARK: - Workspaces

/// What opens when you open a project's workspace, and on which Desktop.
struct WorkspacePlan: Codable, Equatable {
    /// 0 is the Desktop you are on, -1 adds a new Desktop, 1 to 16 is that Desktop.
    var desktop: Int = 0
    var editor: Bool = true
    var terminal: Bool = true
    var finder: Bool = false
    var pullRequests: Bool = false
    /// A script from the project to start in its own terminal, by name.
    var devScript: String? = nil
    /// An agent to start in the terminal, by name, instead of a plain shell.
    var agent: String? = nil
    /// Pages to open, such as a local server.
    var urls: [String] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WorkspacePlan()
        desktop = min(max(try c.decodeIfPresent(Int.self, forKey: .desktop) ?? d.desktop, -1), 16)
        editor = try c.decodeIfPresent(Bool.self, forKey: .editor) ?? d.editor
        terminal = try c.decodeIfPresent(Bool.self, forKey: .terminal) ?? d.terminal
        finder = try c.decodeIfPresent(Bool.self, forKey: .finder) ?? d.finder
        pullRequests = try c.decodeIfPresent(Bool.self, forKey: .pullRequests) ?? d.pullRequests
        devScript = try c.decodeIfPresent(String.self, forKey: .devScript)
        agent = try c.decodeIfPresent(String.self, forKey: .agent)
        urls = (try c.decodeIfPresent([String].self, forKey: .urls) ?? []).filter(isSafeWorkspaceURL)
    }

    var desktopTitle: String {
        switch desktop {
        case -1: return "A new Desktop"
        case 0: return "The current Desktop"
        default: return "Desktop \(desktop)"
        }
    }
}

/// Workspace pages may be web addresses only, never file or app links.
func isSafeWorkspaceURL(_ text: String) -> Bool {
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), url.host != nil else { return false }
    return scheme == "http" || scheme == "https"
}

/// The key code of each number key, for Control-1 to Control-9 and Control-0.
func desktopKeyCode(_ desktop: Int) -> Int? {
    let codes = [1: 18, 2: 19, 3: 20, 4: 21, 5: 23, 6: 22, 7: 26, 8: 28, 9: 25, 10: 29]
    return codes[desktop]
}

/// How many Desktops the main display has, from Mission Control's preferences.
func desktopCount(spacesPlist: Data) -> Int? {
    guard let root = (try? PropertyListSerialization.propertyList(from: spacesPlist, format: nil)) as? [String: Any],
          let config = root["SpacesDisplayConfiguration"] as? [String: Any],
          let management = config["Management Data"] as? [String: Any],
          let monitors = management["Monitors"] as? [[String: Any]] else { return nil }
    for monitor in monitors {
        if let spaces = monitor["Spaces"] as? [[String: Any]] {
            let desktops = spaces.filter { ($0["type"] as? Int ?? 0) == 0 }
            if !desktops.isEmpty { return desktops.count }
        }
    }
    return nil
}

/// Which "Switch to Desktop N" shortcuts are turned on in Keyboard Shortcuts.
/// Desktop 1 is hot key 118, Desktop 2 is 119, and so on.
func enabledDesktopShortcuts(hotkeysPlist: Data) -> Set<Int> {
    guard let root = (try? PropertyListSerialization.propertyList(from: hotkeysPlist, format: nil)) as? [String: Any],
          let keys = root["AppleSymbolicHotKeys"] as? [String: Any] else { return [] }
    var on = Set<Int>()
    for n in 1...16 {
        if let entry = keys[String(117 + n)] as? [String: Any], (entry["enabled"] as? Bool) == true || (entry["enabled"] as? Int) == 1 {
            on.insert(n)
        }
    }
    return on
}
