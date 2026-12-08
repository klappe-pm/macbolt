import Foundation

// The parts of MacBolt that do not need a window: configuration, command templates,
// the run scripts handed to the terminal, and reading git metadata. Everything here
// is plain Foundation so the test runner in Tests/ can compile it on its own.

// MARK: - Configuration

/// One entry in commands.json. A node with `children` is a group (shown as a category),
/// a node with `command` is a runnable tile. `symbol` is an optional SF Symbol name.
struct CommandNode: Decodable {
    let title: String
    let command: String?
    let symbol: String?
    let children: [CommandNode]?
    /// true saves the output as a report; left out, MacBolt decides from the command itself.
    let report: Bool?
}

/// One agent CLI: the name shown in menus and the command run inside the box.
struct AgentRuntime: Codable, Equatable {
    let name: String
    let command: String
}

struct Settings: Decodable {
    var repoRoots: [String] = Settings.suggestedRoots
    var scanDepth: Int = 3
    var sound: Bool = true
    var alphabetize: Bool = true
    /// An optional launcher that opens a project inside a container. Empty hides every
    /// container feature.
    var boxPath: String = ""
    /// Open each box in a new Space whose desktop names the project.
    var boxNewSpace: Bool = false
    /// What else opens beside the box: the repo's pull requests, its folder, and these documents when they exist.
    var boxOpenPullRequests: Bool = true
    var boxOpenFolder: Bool = true
    var boxDocuments: [String] = []
    /// Where a project keeps the saved output of commands that only print something.
    var reportsFolder: String = "docs/reports"
    /// Opens the launcher from any app: one character typed twice, such as "==", or a key
    /// combination such as "option+space" or "cmd+shift+m". Empty turns it off.
    var shortcut: String = ""
    /// The agent CLIs a box can start in.
    var runtimes: [AgentRuntime] = Settings.defaultRuntimes

    static let suggestedRoots = ["~/Developer", "~/Projects", "~/Code", "~/GitHub", "~/repos", "~/src"]
    static let defaultRuntimes = [
        AgentRuntime(name: "Claude Code", command: "claude"),
        AgentRuntime(name: "Codex", command: "codex"),
        AgentRuntime(name: "Cursor", command: "cursor-agent")
    ]

    enum CodingKeys: String, CodingKey {
        case repoRoots, scanDepth, sound, alphabetize, boxPath, boxNewSpace
        case boxOpenPullRequests, boxOpenFolder, boxDocuments, runtimes, reportsFolder, shortcut
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        repoRoots = try c.decodeIfPresent([String].self, forKey: .repoRoots) ?? d.repoRoots
        scanDepth = min(max(try c.decodeIfPresent(Int.self, forKey: .scanDepth) ?? d.scanDepth, 0), 8)
        sound = try c.decodeIfPresent(Bool.self, forKey: .sound) ?? d.sound
        alphabetize = try c.decodeIfPresent(Bool.self, forKey: .alphabetize) ?? d.alphabetize
        boxPath = try c.decodeIfPresent(String.self, forKey: .boxPath) ?? d.boxPath
        boxNewSpace = try c.decodeIfPresent(Bool.self, forKey: .boxNewSpace) ?? d.boxNewSpace
        boxOpenPullRequests = try c.decodeIfPresent(Bool.self, forKey: .boxOpenPullRequests) ?? d.boxOpenPullRequests
        boxOpenFolder = try c.decodeIfPresent(Bool.self, forKey: .boxOpenFolder) ?? d.boxOpenFolder
        boxDocuments = try c.decodeIfPresent([String].self, forKey: .boxDocuments) ?? d.boxDocuments
        runtimes = try c.decodeIfPresent([AgentRuntime].self, forKey: .runtimes) ?? d.runtimes
        reportsFolder = try c.decodeIfPresent(String.self, forKey: .reportsFolder) ?? d.reportsFolder
        shortcut = try c.decodeIfPresent(String.self, forKey: .shortcut) ?? d.shortcut
    }

    /// Whether the container features are configured at all.
    var boxEnabled: Bool {
        return !boxPath.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The settings file written by the setup window. Keys it does not mention keep
    /// whatever the existing file says, so a rerun of setup never drops your own edits.
    static func merged(into existing: Data?, repoRoots: [String], shortcut: String) -> Data {
        var object: [String: Any] = [:]
        if let existing = existing,
           let parsed = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] {
            object = parsed
        }
        if object.isEmpty {
            object = [
                "scanDepth": 3,
                "sound": true,
                "alphabetize": true,
                "reportsFolder": "docs/reports",
                "boxPath": "",
                "runtimes": defaultRuntimes.map { ["name": $0.name, "command": $0.command] }
            ]
        }
        object["repoRoots"] = repoRoots
        object["shortcut"] = shortcut
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? JSONSerialization.data(withJSONObject: object, options: options)) ?? Data("{}".utf8)
    }
}

// MARK: - Search

/// How well a lowercased query matches a name: whole name, start of the name, start of a
/// word, anywhere, then letters in order ("sf" finds "storefront"). Nil when it does not match.
func matchScore(_ query: String, _ name: String) -> Int? {
    let q = query.lowercased()
    let n = name.lowercased()
    if q.isEmpty { return nil }
    if n == q { return 100 }
    if n.hasPrefix(q) { return 80 }
    let words = n.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
    if words.contains(where: { $0.hasPrefix(q) }) { return 60 }
    if n.contains(q) { return 40 }
    var rest = Substring(q)
    for character in n where character == rest.first { rest = rest.dropFirst() }
    return rest.isEmpty && q.count > 1 ? 10 : nil
}

// MARK: - Keyboard shortcut

/// The shortcut from settings.json, parsed.
enum Hotkey: Equatable {
    /// The same character typed twice within 0.4 seconds. Needs the Accessibility permission.
    case doubleTap(Character)
    /// A key with modifiers, registered with the system. Needs no permission.
    /// `modifiers` uses the Carbon flags: command 256, shift 512, option 2048, control 4096.
    case combo(keyCode: UInt32, modifiers: UInt32)
}

enum HotkeyModifier {
    static let command: UInt32 = 256
    static let shift: UInt32 = 512
    static let option: UInt32 = 2048
    static let control: UInt32 = 4096
    /// In the order macOS shows them, with their names in settings.json and their symbols.
    static let all: [(flag: UInt32, name: String, symbol: String)] = [
        (control, "ctrl", "⌃"), (option, "option", "⌥"), (shift, "shift", "⇧"), (command, "cmd", "⌘")
    ]
}

/// Key names in settings.json and their virtual key codes, which follow the key's place on
/// the keyboard rather than the letter printed on it (US layout).
let hotkeyKeyCodes: [String: UInt32] = {
    var keys: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
        "p": 35, "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44,
        "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "escape": 53,
        "left": 123, "right": 124, "down": 125, "up": 126
    ]
    let functionKeys: [UInt32] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
    for (index, code) in functionKeys.enumerated() { keys["f\(index + 1)"] = code }
    return keys
}()

/// Reads the shortcut setting. "==" is a double tap; "option+space" a combination. A
/// combination needs Command, Option or Control, unless its key is a function key, so a
/// plain letter can never be taken from every app.
func parseHotkey(_ text: String) -> Hotkey? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    let characters = Array(trimmed)
    if characters.count == 2, characters[0] == characters[1], !characters[0].isWhitespace {
        return .doubleTap(characters[0])
    }
    let parts = trimmed.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count >= 2, let keyName = parts.last, let code = hotkeyKeyCodes[keyName] else { return nil }
    var modifiers: UInt32 = 0
    for part in parts.dropLast() {
        switch part {
        case "cmd", "command", "⌘": modifiers |= HotkeyModifier.command
        case "shift", "⇧": modifiers |= HotkeyModifier.shift
        case "option", "opt", "alt", "⌥": modifiers |= HotkeyModifier.option
        case "ctrl", "control", "⌃": modifiers |= HotkeyModifier.control
        default: return nil
        }
    }
    let strong = modifiers & (HotkeyModifier.command | HotkeyModifier.option | HotkeyModifier.control) != 0
    guard strong || keyName.hasPrefix("f") && keyName.count > 1 else { return nil }
    return .combo(keyCode: code, modifiers: modifiers)
}

/// The settings.json form of a combination, such as "option+space".
func hotkeyString(keyCode: UInt32, modifiers: UInt32) -> String? {
    guard let name = hotkeyKeyCodes.first(where: { $0.value == keyCode })?.key else { return nil }
    let mods = HotkeyModifier.all.filter { modifiers & $0.flag != 0 }.map { $0.name }
    let text = (mods + [name]).joined(separator: "+")
    return parseHotkey(text) == nil ? nil : text
}

/// How the shortcut reads in the app: "⌥Space", "⌘⇧M", or "= =" for a double tap.
func hotkeyDisplay(_ text: String) -> String {
    switch parseHotkey(text) {
    case .doubleTap(let character)?: return "\(character) \(character)"
    case .combo(let code, let modifiers)?:
        let name = hotkeyKeyCodes.first(where: { $0.value == code })?.key ?? "?"
        let names: [String: String] = ["space": "Space", "return": "↩", "tab": "⇥", "delete": "⌫", "escape": "⎋",
                                       "left": "←", "right": "→", "up": "↑", "down": "↓"]
        let key = names[name] ?? name.uppercased()
        return HotkeyModifier.all.filter { modifiers & $0.flag != 0 }.map { $0.symbol }.joined() + key
    case nil: return text.isEmpty ? "Off" : text
    }
}

enum Paths {
    static let dir: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MacBolt", isDirectory: true)
    static let commands = dir.appendingPathComponent("commands.json")
    static let settings = dir.appendingPathComponent("settings.json")
    static let githubIcon = dir.appendingPathComponent("github.png")
    static let runDir = dir.appendingPathComponent("run", isDirectory: true)
    static let wallpapers = dir.appendingPathComponent("wallpapers", isDirectory: true)
}

// MARK: - Files

/// Writes a file only you can read, replacing what was there.
func writePrivate(_ data: Data, to url: URL) throws {
    try data.write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
}

/// Reads a small text file. Anything that is not a regular file (a FIFO, a device, a folder)
/// or is larger than the limit gives nil, so a strange repo cannot stall a scan.
func readSmallFile(_ url: URL, limit: Int = 1_000_000) -> String? {
    guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
          values.isRegularFile == true, (values.fileSize ?? 0) <= limit,
          let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: limit) else { return "" }
    return String(data: data, encoding: .utf8)
}

func readSmallData(_ url: URL, limit: Int = 1_000_000) -> Data? {
    return readSmallFile(url, limit: limit).map { Data($0.utf8) }
}

// MARK: - Text helpers

func sortKey(_ title: String) -> String {
    return String(title.drop(while: { !($0.isLetter || $0.isNumber) }))
}

func shellQuote(_ s: String) -> String {
    return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// "holy-sheet" becomes "Holy Sheet".
func plainName(_ name: String) -> String {
    let words = name.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "." })
    return words.map { String($0.prefix(1)).uppercased() + String($0.dropFirst()) }.joined(separator: " ")
}

/// "Log graph (last 20)" becomes "log-graph-last-20".
func slug(_ text: String) -> String {
    var out = ""
    for scalar in text.lowercased().unicodeScalars {
        if CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII {
            out.unicodeScalars.append(scalar)
        } else if !out.hasSuffix("-") {
            out += "-"
        }
    }
    let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return trimmed.isEmpty ? "untitled" : trimmed
}

// MARK: - Command templates

private let placeholderPattern = "<([A-Za-z][A-Za-z0-9 _-]*)>"

/// Names inside angle brackets, e.g. "<branch>" and "<message>", in order of first use.
func placeholders(in command: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: placeholderPattern) else { return [] }
    let ns = command as NSString
    var names: [String] = []
    for match in regex.matches(in: command, range: NSRange(location: 0, length: ns.length)) {
        let name = ns.substring(with: match.range(at: 1))
        if !names.contains(name) { names.append(name) }
    }
    return names
}

/// Why a template's blanks cannot be filled safely, or nil when they can. Inside a command
/// substitution, backticks, $'...' quoting, a here-document or a comment, quoting a value
/// does not keep it literal, so templates with blanks may not use them.
func placeholderProblem(in template: String) -> String? {
    guard !placeholders(in: template).isEmpty else { return nil }
    for marker in ["$(", "`", "$'", "<<", " #", "\t#"] where template.contains(marker) {
        return "This command has blanks and also uses \(marker.trimmingCharacters(in: .whitespaces)), so MacBolt cannot fill them safely. Edit it in commands.json, or copy it and run it yourself."
    }
    return nil
}

/// Fills each placeholder with what was typed, quoted for the spot it sits in, so a value
/// is always one literal word to the shell: never a second command, a variable or a glob.
/// Inside double quotes the value is escaped, inside single quotes it closes and reopens
/// them, and anywhere else it is wrapped in single quotes.
func fill(_ command: String, with values: [String: String]) -> String {
    guard let regex = try? NSRegularExpression(pattern: placeholderPattern) else { return command }
    let chars = Array(command.utf16)
    let ns = command as NSString
    var matches: [Int: (length: Int, name: String)] = [:]
    for match in regex.matches(in: command, range: NSRange(location: 0, length: ns.length)) {
        matches[match.range.location] = (match.range.length, ns.substring(with: match.range(at: 1)))
    }

    enum Quote { case none, single, double }
    var state = Quote.none
    var out = ""
    var i = 0
    var segmentStart = 0
    func flush(to end: Int) {
        if end > segmentStart { out += ns.substring(with: NSRange(location: segmentStart, length: end - segmentStart)) }
    }
    while i < chars.count {
        if let hit = matches[i], let value = values[hit.name], !value.isEmpty {
            flush(to: i)
            switch state {
            case .double:
                var v = value
                for ch in ["\\", "\"", "$", "`"] { v = v.replacingOccurrences(of: ch, with: "\\" + ch) }
                out += v
            case .single:
                out += value.replacingOccurrences(of: "'", with: "'\\''")
            case .none:
                out += shellQuote(value)
            }
            i += hit.length
            segmentStart = i
            continue
        }
        let c = chars[i]
        switch state {
        case .none:
            if c == 0x5C { i += 2; continue }          // backslash escapes the next character
            if c == 0x27 { state = .single }            // '
            else if c == 0x22 { state = .double }       // "
        case .single:
            if c == 0x27 { state = .none }
        case .double:
            if c == 0x5C { i += 2; continue }
            if c == 0x22 { state = .none }
        }
        i += 1
    }
    flush(to: chars.count)
    return out
}

/// Commands that only print something: a status, a list, a diff, a graph. Their output is
/// worth keeping, and running them changes nothing. A `report` value in commands.json overrides this.
func isReportCommand(_ command: String) -> Bool {
    let text = command.trimmingCharacters(in: .whitespaces)
    let starts = [
        "git status", "git log", "git diff", "git branch -vv", "git branch -a", "git remote -v",
        "git rev-list", "git stash list", "git clean -n", "gh auth status"
    ]
    if starts.contains(where: { text.hasPrefix($0) }) { return true }
    return text.hasSuffix(" list") || text.hasSuffix(" ps")
}

// MARK: - Run scripts

/// The script lines that run a command and keep its output as a Markdown report in the
/// project: <folder>/<yyyy-mm-dd>-<project>-<action>.md, with the plain name as an alias.
func reportLines(command: String, directory: String, title: String, folder: String, date: Date = Date()) -> [String] {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let day = formatter.string(from: date)
    let project = (directory as NSString).lastPathComponent
    let file = folder + "/" + day + "-" + slug(project) + "-" + slug(title) + ".md"
    let quoted = "\"" + title.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    // The report is written only when its folder really is inside the project and the file
    // is not a link: a cloned repo could otherwise point docs/reports, or the report file
    // itself, at ~/.zshrc and have the output written there.
    return [
        "report=\(shellQuote(file))",
        "report_dir=\"$(mkdir -p -- \(shellQuote(folder)) 2>/dev/null && cd -P -- \(shellQuote(folder)) && pwd -P)\"",
        "project_dir=\"$(pwd -P)\"",
        "if [[ -n $report_dir && $report_dir/ == $project_dir/* && ! -L $report && ( ! -e $report || -f $report ) ]]; then",
        "{",
        "print -r -- '---'",
        "print -r -- \(shellQuote("title: " + day + " " + project + " " + slug(title)))",
        "print -r -- \(shellQuote("aliases: [" + quoted + "]"))",
        "print -r -- \(shellQuote("date-created: " + day))",
        "print -r -- \(shellQuote("project: " + project))",
        "print -r -- '---'",
        "print",
        "print -r -- \(shellQuote("# " + title))",
        "print",
        "print -r -- \(shellQuote("Project " + project + ", branch")) \"$(git branch --show-current 2>/dev/null)\", \"$(date '+%Y-%m-%d %H:%M')\".",
        "print",
        "print -r -- '```sh'",
        "print -r -- \(shellQuote(command))",
        "print -r -- '```'",
        "print",
        "print -r -- '```text'",
        "} >| \"$report\"",
        "{",
        command,
        "} 2>&1 | tee -a -- \"$report\"",
        "print -r -- '```' >> \"$report\"",
        "print",
        "print -r -- \"Saved to $report\"",
        "else",
        "print -r -- \(shellQuote("Not saving a report: " + folder + " leads outside this project, or the report file is a link."))",
        "print",
        command,
        "fi"
    ]
}

/// The text of a small zsh script that enters the folder, runs the command, and leaves a
/// shell open there. Written to a ".command" file, it opens in the default terminal app.
func runScript(command: String?, directory: String, label: String,
               reportTitle: String? = nil, reportsFolder: String = "docs/reports",
               keepShellOpen: Bool = true) -> String {
    var lines = [
        "#!/bin/zsh -il",
        "rm -f -- \"$0\"",
        "cd -- \(shellQuote(directory)) || exit 1",
        "clear",
        "print -r -- \(shellQuote("MacBolt: " + label)) \"$(git branch --show-current 2>/dev/null)\""
    ]
    if let command = command {
        lines.append("print -r -- \(shellQuote("$ " + command))")
        lines.append("print")
        if let title = reportTitle {
            lines.append(contentsOf: reportLines(command: command, directory: directory, title: title, folder: reportsFolder))
        } else {
            lines.append(command)
        }
        lines.append("print")
    }
    if keepShellOpen { lines.append("exec \"${SHELL:-/bin/zsh}\" -il") }
    return lines.joined(separator: "\n") + "\n"
}

/// Writes the script with owner-only permissions in a folder only you can read.
func writeRunScript(command: String?, directory: String, label: String,
                    reportTitle: String? = nil, reportsFolder: String = "docs/reports",
                    in folder: URL = Paths.runDir) throws -> URL {
    let fm = FileManager.default
    try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    let file = folder.appendingPathComponent("bolt-\(UUID().uuidString).command")
    let text = runScript(command: command, directory: directory, label: label,
                         reportTitle: reportTitle, reportsFolder: reportsFolder)
    guard fm.createFile(atPath: file.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o700]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return file
}

// MARK: - Git metadata

/// The web address of the "origin" remote in a git config file, for https and GitHub-style
/// ssh remotes. Anything else, including addresses with a user name or password, gives nil.
func webURL(fromGitConfig text: String) -> URL? {
    var inOrigin = false
    for raw in text.components(separatedBy: .newlines) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("[") {
            inOrigin = (line == "[remote \"origin\"]")
            continue
        }
        guard inOrigin, line.hasPrefix("url"), let eq = line.firstIndex(of: "=") else { continue }
        var u = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
        if u.hasPrefix("ssh://git@") {
            u = "https://" + String(u.dropFirst(10))
        } else if u.hasPrefix("git@") {
            u = "https://" + String(u.dropFirst(4)).replacingOccurrences(of: ":", with: "/")
        }
        if u.hasSuffix(".git") { u = String(u.dropLast(4)) }
        guard let url = URL(string: u), url.scheme == "https" || url.scheme == "http",
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
    return nil
}

// MARK: - Folder discovery

let skippedFolders: Set<String> = ["node_modules", "Library", "Pods", "vendor", "build", "dist", "venv"]

/// Every folder under the roots that holds a ".git", up to `maxDepth` levels down.
/// Hidden folders, packages and dependency folders are skipped.
func findRepoPaths(roots: [String], maxDepth: Int) -> [String] {
    let fm = FileManager.default
    var found: [String] = []
    var seen = Set<String>()

    func walk(_ url: URL, _ depth: Int) {
        if fm.fileExists(atPath: url.appendingPathComponent(".git").path) {
            let path = url.standardizedFileURL.path
            if seen.insert(path).inserted { found.append(path) }
            return
        }
        guard depth < maxDepth else { return }
        guard let kids = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return }
        for kid in kids {
            let values = try? kid.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { continue }
            if values?.isDirectory != true || skippedFolders.contains(kid.lastPathComponent) { continue }
            walk(kid, depth + 1)
        }
    }

    for root in roots {
        let expanded = (root as NSString).expandingTildeInPath
        if fm.fileExists(atPath: expanded) {
            walk(URL(fileURLWithPath: expanded), 0)
        }
    }
    return found
}

/// Folders worth offering during setup: the usual code folders that exist, plus any folder
/// directly in your home that holds a git repo one or two levels down.
func suggestedRepoRoots(home: String = NSHomeDirectory()) -> [String] {
    let fm = FileManager.default
    var result: [String] = []
    for root in Settings.suggestedRoots {
        let expanded = (root as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue { result.append(root) }
    }
    let homeURL = URL(fileURLWithPath: home)
    let ignore: Set<String> = ["Applications", "Desktop", "Downloads", "Library", "Movies", "Music", "Pictures", "Public"]
    if let kids = try? fm.contentsOfDirectory(at: homeURL, includingPropertiesForKeys: [.isDirectoryKey],
                                              options: [.skipsHiddenFiles]) {
        for kid in kids.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = kid.lastPathComponent
            if ignore.contains(name) { continue }
            let tilde = "~/" + name
            if result.contains(where: { $0.lowercased() == tilde.lowercased() }) { continue }
            guard (try? kid.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            if !findRepoPaths(roots: [kid.path], maxDepth: 2).isEmpty { result.append(tilde) }
        }
    }
    return result
}
