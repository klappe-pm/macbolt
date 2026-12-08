import AppKit
import ApplicationServices

// Talking to macOS: running tools, scanning repos and processes, Spaces, the Dock.
// Every call that starts a process is meant to run off the main thread.

// MARK: - Running tools

/// Runs a program directly, never through a shell, and returns what it printed.
func runTool(_ path: String, _ arguments: [String], timeout: TimeInterval = 10) -> String? {
    guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    timer.cancel()
    return String(data: data, encoding: .utf8)
}

func appleScriptOutput(_ source: String) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", source]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
}

@discardableResult
func runAppleScript(_ source: String) -> Bool {
    return appleScriptOutput(source) != nil
}

/// Folders a GUI app does not get on its PATH, where command line tools usually live.
let toolFolders: [String] = {
    let home = NSHomeDirectory()
    return ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
            home + "/.local/bin", home + "/.npm-global/bin", home + "/.bun/bin",
            home + "/.cargo/bin", home + "/.docker/bin", home + "/bin",
            "/Applications/Docker.app/Contents/Resources/bin"]
}()

func findTool(_ name: String) -> String? {
    for folder in toolFolders {
        let path = folder + "/" + name
        if FileManager.default.isExecutableFile(atPath: path) { return path }
    }
    return nil
}

// MARK: - Repos

struct Repo: Identifiable, Hashable {
    var id: String { path }
    let name: String
    let path: String
    let webURL: URL?
    var branch: String = ""
    /// Most recent git activity (commit, checkout, staging or fetch).
    var lastActive: Date = .distantPast

    static func == (a: Repo, b: Repo) -> Bool { return a.path == b.path && a.branch == b.branch && a.lastActive == b.lastActive }
    func hash(into h: inout Hasher) { h.combine(path) }
}

/// Newest modification time among the git files that change when you work in a repo.
func lastGitActivity(gitDir: URL) -> Date {
    let fm = FileManager.default
    var newest = Date.distantPast
    for name in ["index", "HEAD", "FETCH_HEAD", "ORIG_HEAD", "logs/HEAD"] {
        let path = gitDir.appendingPathComponent(name).path
        if let date = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date, date > newest {
            newest = date
        }
    }
    return newest
}

/// The ".git" folder of a checkout; for a worktree, ".git" is a file pointing at it.
func gitDirectory(of folder: URL) -> URL {
    let dotGit = folder.appendingPathComponent(".git")
    var isDir: ObjCBool = false
    if FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDir), !isDir.boolValue,
       let text = readSmallFile(dotGit, limit: 4096), text.hasPrefix("gitdir:") {
        let target = text.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(fileURLWithPath: target, relativeTo: folder).standardizedFileURL
    }
    return dotGit
}

func currentBranch(gitDir: URL) -> String {
    guard let head = readSmallFile(gitDir.appendingPathComponent("HEAD"), limit: 4096) else { return "" }
    let text = head.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("ref: refs/heads/") { return String(text.dropFirst(16)) }
    return text.isEmpty ? "" : "detached"
}

func scanRepos(roots: [String], maxDepth: Int) -> [Repo] {
    return findRepoPaths(roots: roots, maxDepth: maxDepth).map { path in
        let folder = URL(fileURLWithPath: path)
        let git = gitDirectory(of: folder)
        let config = readSmallFile(git.appendingPathComponent("config"), limit: 256_000) ?? ""
        var repo = Repo(name: folder.lastPathComponent, path: path, webURL: webURL(fromGitConfig: config))
        repo.branch = currentBranch(gitDir: git)
        repo.lastActive = lastGitActivity(gitDir: git)
        return repo
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

// MARK: - Live activity

/// A coding agent or shell running in a folder.
struct Session: Identifiable, Hashable {
    var id: String { "\(pid)" }
    let pid: Int
    let command: String
    let directory: String
    /// When the process started, for "running 2h".
    var started: Date? = nil
}

/// Facts about a process from the kernel, without starting another program.
private func processInfo(_ pid: Int) -> kinfo_proc? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, Int32(pid)]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
    return info
}

func processStart(_ pid: Int) -> Date? {
    guard let info = processInfo(pid) else { return nil }
    let time = info.kp_proc.p_un.__p_starttime
    return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000)
}

func processName(_ pid: Int) -> String? {
    guard var info = processInfo(pid) else { return nil }
    return withUnsafeBytes(of: &info.kp_proc.p_comm) { raw in
        String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
}

func parentPID(_ pid: Int) -> Int? {
    guard let info = processInfo(pid) else { return nil }
    let parent = Int(info.kp_eproc.e_ppid)
    return parent > 1 ? parent : nil
}

/// Brings forward the terminal window a process runs in. In Terminal it picks the tab by
/// the process's tty; in any other app it brings that app forward. False when no app owns it.
func revealTerminal(forPID pid: Int) -> Bool {
    var current: Int? = pid
    var steps = 0
    while let p = current, steps < 30 {
        if let app = NSRunningApplication(processIdentifier: pid_t(p)), app.activationPolicy == .regular {
            if app.bundleIdentifier == "com.apple.Terminal",
               let tty = runTool("/bin/ps", ["-o", "tty=", "-p", String(pid)])?.trimmingCharacters(in: .whitespacesAndNewlines),
               !tty.isEmpty, tty != "??", tty.allSatisfy({ $0.isLetter || $0.isNumber }) {
                let script = """
                tell application "Terminal"
                    repeat with w in windows
                        repeat with t in tabs of w
                            if tty of t is "/dev/\(tty)" then
                                set selected of t to true
                                set index of w to 1
                                activate
                                return
                            end if
                        end repeat
                    end repeat
                end tell
                """
                if runAppleScript(script) { return true }
            }
            return app.activate()
        }
        current = parentPID(p)
        steps += 1
    }
    return false
}

let agentCommands: [String: String] = [
    "claude": "Claude Code", "codex": "Codex", "cursor-agent": "Cursor Agent", "aider": "Aider",
    "gemini": "Gemini CLI", "opencode": "OpenCode", "goose": "Goose", "amp": "Amp"
]

/// Coding agents running now, with the folder each one works in.
func scanAgentSessions() -> [Session] {
    guard let output = runTool("/usr/sbin/lsof", ["-a", "-d", "cwd", "-u", NSUserName(), "-F", "pcn"]) else { return [] }
    var result: [Session] = []
    var pid = 0
    var command = ""
    for line in output.split(separator: "\n") {
        guard let kind = line.first else { continue }
        let value = String(line.dropFirst())
        switch kind {
        case "p": pid = Int(value) ?? 0
        case "c": command = value.hasPrefix("-") ? String(value.dropFirst()) : value
        case "n":
            if agentCommands[command] != nil { result.append(Session(pid: pid, command: command, directory: value, started: processStart(pid))) }
        default: break
        }
    }
    return result.sorted { $0.directory < $1.directory }
}

/// Programs of yours listening on a TCP port, with the folder each was started in.
func scanListeners() -> [Listener] {
    guard let output = runTool("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-u", NSUserName(), "-F", "pcn"]) else { return [] }
    var listeners = parseListeners(output).filter { listener in
        !systemListeners.contains(where: { listener.command.hasPrefix($0) })
    }
    let pids = Set(listeners.map { $0.pid }).map(String.init).joined(separator: ",")
    if !pids.isEmpty, let cwd = runTool("/usr/sbin/lsof", ["-a", "-d", "cwd", "-p", pids, "-F", "pn"]) {
        let folders = parseWorkingFolders(cwd)
        for i in listeners.indices { listeners[i].directory = folders[listeners[i].pid] }
    }
    // A program started from your home folder or the root is usually an app, not your project.
    let home = NSHomeDirectory()
    return listeners.filter { $0.directory != nil && $0.directory != "/" && $0.directory != home }
}

func scanContainers() -> [ContainerInfo] {
    var result: [ContainerInfo] = []
    if let docker = findTool("docker"),
       let output = runTool(docker, ["ps", "--format", "{{json .}}"], timeout: 5) {
        result += parseDockerPS(output)
    }
    if let tool = findTool("container"),
       let output = runTool(tool, ["list", "--format", "json"], timeout: 5),
       let data = output.data(using: .utf8),
       let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
        for entry in list {
            let config = entry["configuration"] as? [String: Any]
            let name = (config?["id"] as? String) ?? (entry["id"] as? String) ?? "container"
            let image = ((config?["image"] as? [String: Any])?["reference"] as? String) ?? ""
            result.append(ContainerInfo(name: name, image: image, status: (entry["status"] as? String) ?? "running",
                                        ports: "", engine: "Apple container", folder: nil))
        }
    }
    return result
}

/// Background jobs from the three launchd folders, with what launchd says about each.
func scanLaunchJobs() -> [LaunchJob] {
    let fm = FileManager.default
    let folders: [(String, LaunchJob.Scope)] = [
        (NSHomeDirectory() + "/Library/LaunchAgents", .user),
        ("/Library/LaunchAgents", .allUsers),
        ("/Library/LaunchDaemons", .system)
    ]
    let listed = parseLaunchctlList(runTool("/bin/launchctl", ["list"]) ?? "")
    let processes = runTool("/bin/ps", ["-axo", "pid=,comm="]) ?? ""
    var programPIDs: [String: Int] = [:]
    for line in processes.split(separator: "\n") {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(of: " "), let pid = Int(trimmed[..<space]) else { continue }
        programPIDs[trimmed[space...].trimmingCharacters(in: .whitespaces)] = pid
    }
    var jobs: [LaunchJob] = []
    for (folder, scope) in folders {
        guard let names = try? fm.contentsOfDirectory(atPath: folder) else { continue }
        for name in names.sorted() where name.hasSuffix(".plist") {
            guard var job = launchJob(plist: URL(fileURLWithPath: folder + "/" + name), scope: scope) else { continue }
            if let entry = listed[job.label] {
                job.loaded = true
                job.pid = entry.pid
                job.lastExit = entry.status
            } else if scope != .user, let pid = programPIDs[job.program] {
                // launchctl list shows only your own jobs; a system job is running when its program is.
                job.pid = pid
                job.loaded = true
            }
            jobs.append(job)
        }
    }
    return jobs
}

// MARK: - Apps on this Mac

struct AppChoice: Identifiable, Hashable {
    var id: String { bundleID }
    let name: String
    let bundleID: String
    let url: URL
}

private func apps(_ list: [(String, String)]) -> [AppChoice] {
    return list.compactMap { name, id in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { AppChoice(name: name, bundleID: id, url: $0) }
    }
}

func installedTerminals() -> [AppChoice] {
    return apps([("Terminal", "com.apple.Terminal"), ("iTerm", "com.googlecode.iterm2"), ("Ghostty", "com.mitchellh.ghostty"),
                 ("Warp", "dev.warp.Warp-Stable"), ("kitty", "net.kovidgoyal.kitty"), ("WezTerm", "com.github.wez.wezterm")])
}

func installedEditors() -> [AppChoice] {
    return apps([("Visual Studio Code", "com.microsoft.VSCode"), ("Cursor", "com.todesktop.230313mzl4w4u92"),
                 ("Windsurf", "com.exafunction.windsurf"), ("Zed", "dev.zed.Zed"), ("Sublime Text", "com.sublimetext.4"),
                 ("Nova", "com.panic.Nova"), ("Xcode", "com.apple.dt.Xcode"), ("BBEdit", "com.barebones.bbedit")])
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

/// Agent command line tools found on this Mac, from settings, by name.
func installedAgents(_ runtimes: [AgentRuntime]) -> [AgentRuntime] {
    return runtimes.filter { runtime in
        guard let tool = runtime.command.split(separator: " ").first.map(String.init) else { return false }
        return tool.hasPrefix("/") ? FileManager.default.isExecutableFile(atPath: tool) : findTool(tool) != nil
    }
}

// MARK: - Spaces

var accessibilityGranted: Bool { return AXIsProcessTrusted() }

func requestAccessibility() {
    let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(prompt)
}

func openSystemSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
}

func currentDesktopCount() -> Int? {
    guard let output = runTool("/usr/bin/defaults", ["export", "com.apple.spaces", "-"]) else { return nil }
    return desktopCount(spacesPlist: Data(output.utf8))
}

func currentDesktopShortcuts() -> Set<Int> {
    guard let output = runTool("/usr/bin/defaults", ["export", "com.apple.symbolichotkeys", "-"]) else { return [] }
    return enabledDesktopShortcuts(hotkeysPlist: Data(output.utf8))
}

/// Switches to Desktop n by pressing Control and its number, the shortcut macOS offers in
/// Keyboard Shortcuts > Mission Control. Needs Accessibility and that shortcut turned on.
func switchToDesktop(_ n: Int) -> Bool {
    guard let code = desktopKeyCode(n) else { return false }
    let ok = runAppleScript("tell application \"System Events\" to key code \(code) using control down")
    Thread.sleep(forTimeInterval: 0.8)
    return ok
}

/// Adds a Desktop in Mission Control and switches to it. macOS has no supported way to
/// do this, so it drives the Mission Control interface, which needs Accessibility.
func addSpace() -> Bool {
    let script = """
    do shell script "open -b com.apple.exposelauncher"
    delay 0.8
    tell application "System Events"
        tell process "Dock"
            set bar to group 2 of group 1 of group 1
            set before to count of buttons of list 1 of bar
            click button 1 of bar
            delay 0.6
            set after to count of buttons of list 1 of bar
            if after is not greater than before then error "Mission Control did not add a Space"
            set desks to {}
            try
                set desks to (buttons of list 1 of bar whose name starts with "Desktop")
            end try
            if (count of desks) > 0 then
                click item -1 of desks
            else
                click button after of list 1 of bar
            end if
        end tell
    end tell
    delay 0.9
    """
    if runAppleScript(script) { return true }
    runAppleScript("tell application \"System Events\" to key code 53")
    return false
}

/// Draws a black desktop picture with the name in white near the top and the bottom.
@MainActor
func writeWallpaper(title: String, fileName: String, screen: NSScreen) -> URL? {
    let size = screen.frame.size
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.black.setFill()
    NSRect(origin: .zero, size: size).fill()
    let font = NSFont.systemFont(ofSize: max(36, size.height * 0.06), weight: .semibold)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
    let text = title as NSString
    let textSize = text.size(withAttributes: attributes)
    let x = (size.width - textSize.width) / 2
    text.draw(at: NSPoint(x: x, y: size.height - textSize.height - size.height * 0.07), withAttributes: attributes)
    text.draw(at: NSPoint(x: x, y: size.height * 0.11), withAttributes: attributes)
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
          let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
    let file = Paths.wallpapers.appendingPathComponent(slug(fileName) + ".png")
    do {
        try FileManager.default.createDirectory(at: Paths.wallpapers, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try png.write(to: file, options: .atomic)
    } catch { return nil }
    return file
}

// MARK: - Terminal windows

struct TerminalWindow: Identifiable, Hashable {
    let id: Int
    let title: String
}

/// Terminal's windows, asked only when Terminal is already running.
func scanTerminalWindows() -> [TerminalWindow] {
    if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").isEmpty { return [] }
    let script = """
    set out to ""
    tell application "Terminal"
        repeat with w in windows
            try
                set out to out & ((id of w) as text) & (character id 9) & (name of w) & linefeed
            end try
        end repeat
    end tell
    return out
    """
    guard let output = appleScriptOutput(script) else { return [] }
    return output.split(separator: "\n").compactMap { line in
        let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let id = Int(parts[0]) else { return nil }
        return TerminalWindow(id: id, title: String(parts[1]))
    }
}

// MARK: - Dock

/// Whether an app at this path is pinned in the Dock.
func isInDock(_ appPath: String) -> Bool {
    guard let output = runTool("/usr/bin/defaults", ["read", "com.apple.dock", "persistent-apps"]) else { return false }
    let target = URL(fileURLWithPath: appPath).absoluteString
    return output.contains(target) || output.contains(target.hasSuffix("/") ? String(target.dropLast()) : target + "/")
}

/// Pins the app to the end of the Dock's app section and restarts the Dock to show it.
func addToDock(_ appPath: String) -> Bool {
    if isInDock(appPath) { return true }
    let url = URL(fileURLWithPath: appPath, isDirectory: true).absoluteString
        .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    let tile = "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>\(url)</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"
    guard runTool("/usr/bin/defaults", ["write", "com.apple.dock", "persistent-apps", "-array-add", tile]) != nil else { return false }
    _ = runTool("/usr/bin/killall", ["Dock"])
    return true
}
