// Unit tests (main.swift so it may hold top-level code) for Sources/Core.swift and Sources/Discovery.swift.
// Built and run by tests/run.sh with plain swiftc, so the Command Line Tools are enough.
import Foundation

var failures = 0
var passed = 0
func check(_ ok: Bool, _ name: String, file: String = #file, line: Int = #line) {
    if ok { passed += 1 } else { failures += 1; print("FAIL \(name) (line \(line))") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ name: String, line: Int = #line) {
    if a == b { passed += 1 } else { failures += 1; print("FAIL \(name) (line \(line))\n  got:      \(a)\n  expected: \(b)") }
}

let fm = FileManager.default
let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bolt-tests-\(getpid())")
try? fm.removeItem(at: tmp)
try! fm.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmp) }

@discardableResult
func zsh(_ script: String, in dir: URL) -> (out: String, status: Int32) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-f", "-c", script]
    p.currentDirectoryURL = dir
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    try! p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (String(data: data, encoding: .utf8) ?? "", p.terminationStatus)
}

func write(_ text: String, _ path: String, in dir: URL) {
    let url = dir.appendingPathComponent(path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: url, atomically: true, encoding: .utf8)
}

// MARK: Text helpers

eq(sortKey("⚠︎ Force push"), "Force push", "sortKey drops the warning sign")
eq(plainName("holy-sheet_app.v2"), "Holy Sheet App V2", "plainName")
eq(slug("Log graph (last 20)"), "log-graph-last-20", "slug")
eq(slug("../../etc/passwd"), "etc-passwd", "slug strips path characters")
eq(slug("!!!"), "untitled", "slug never returns empty")
eq(shellQuote("it's"), "'it'\\''s'", "shellQuote")

// MARK: Placeholders

eq(placeholders(in: "git checkout --ours <file> && git add <file> <new-name>"), ["file", "new-name"], "placeholders are unique and in order")
eq(placeholders(in: "git status"), [], "no placeholders")

// Every value must reach the program as one literal argument, wherever the blank sits.
let hostile = ["x; touch PWNED", "$(touch PWNED)", "`touch PWNED`", "a\"b'c\\d", "*", "-n", "line\nbreak", "$HOME", "it's"]
let templates = [
    "printf '%s|' <v>",
    "printf '%s|' \"<v>\"",
    "printf '%s|' '<v>'",
    "printf '%s|' pre<v>post",
    "printf '%s|' \"pre <v> post\""
]
for template in templates {
    for value in hostile {
        let filled = fill(template, with: ["v": value])
        let result = zsh(filled, in: tmp)
        let expectedPrefix = template.contains("pre<v>post") ? "pre" : (template.contains("pre <v>") ? "pre " : "")
        let expectedSuffix = template.contains("pre<v>post") ? "post" : (template.contains("<v> post") ? " post" : "")
        eq(result.out, expectedPrefix + value + expectedSuffix + "|", "fill keeps \(value.debugDescription) literal in \(template)")
        check(!fm.fileExists(atPath: tmp.appendingPathComponent("PWNED").path), "fill never runs a value: \(template)")
    }
}
// Spots where quoting cannot keep a value literal are refused outright.
for template in ["echo \"$(echo <v>)\"", "echo \"`echo <v>`\"", "echo $'<v>'", "cat <<EOF\n<v>\nEOF", "true # <v>"] {
    check(placeholderProblem(in: template) != nil, "refuses blanks in \(template.debugDescription)")
}
check(placeholderProblem(in: "git push -u origin \"$(git branch --show-current)\"") == nil, "no blanks, nothing to refuse")
do {
    let nodes = try JSONDecoder().decode([CommandNode].self, from: Data(contentsOf: URL(fileURLWithPath: "Resources/commands.json")))
    func all(_ list: [CommandNode]) -> [String] { list.flatMap { ($0.command.map { [$0] } ?? []) + all($0.children ?? []) } }
    let bad = all(nodes).filter { placeholderProblem(in: $0) != nil }
    eq(bad, [], "every bundled command with blanks can be filled safely")
} catch {
    check(false, "bundled commands: \(error)")
}
eq(fill("git commit -m \"<message>\"", with: ["message": ""]), "git commit -m \"<message>\"", "an empty value leaves the blank")
eq(fill("git switch -c <branch>", with: ["branch": "feat/x"]), "git switch -c 'feat/x'", "outside quotes a value is single quoted")
eq(fill("echo \\\"<v>", with: ["v": "a"]), "echo \\\"'a'", "an escaped quote does not open a quoted string")

// MARK: Reports

check(isReportCommand("git status -sb"), "status is a report")
check(isReportCommand("docker ps"), "ps is a report")
check(!isReportCommand("git push"), "push is not a report")

do {
    let repo = tmp.appendingPathComponent("my project")
    try fm.createDirectory(at: repo, withIntermediateDirectories: true)
    zsh("git init -q -b main . && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m first", in: repo)
    let day = Date(timeIntervalSince1970: 1_800_000_000)
    let lines = reportLines(command: "print -r -- hello", directory: repo.path, title: "Say \"hi\"", folder: "docs/reports", date: day)
    let result = zsh(lines.joined(separator: "\n"), in: repo)
    let file = repo.appendingPathComponent("docs/reports/2027-01-15-my-project-say-hi.md")
    check(result.status == 0, "report script runs")
    let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    check(text.hasPrefix("---\ntitle: 2027-01-15 my project say-hi\naliases: [\"Say \\\"hi\\\"\"]"), "report frontmatter")
    check(text.contains("```text\nhello\n```"), "report holds the output")
    check(text.contains("branch main"), "report names the branch")
}

do {
    let script = runScript(command: "git status", directory: "/tmp/it's here", label: "x")
    check(script.contains("cd -- '/tmp/it'\\''s here' || exit 1"), "run script quotes the folder")
    check(script.hasSuffix("exec \"${SHELL:-/bin/zsh}\" -il\n"), "run script leaves a shell open")
    check(script.contains("\nrm -f -- \"$0\"\n"), "run script deletes itself once started")
    let folder = tmp.appendingPathComponent("run")
    let url = try writeRunScript(command: "true", directory: tmp.path, label: "x", in: folder)
    let mode = (try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
    let dirMode = (try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
    eq(mode, 0o700, "run script is owner only")
    eq(dirMode, 0o700, "run folder is owner only")
    check(url.lastPathComponent.hasPrefix("bolt-") && url.pathExtension == "command", "run script name")
} catch {
    check(false, "run script: \(error)")
}

// A cloned repo must not be able to aim a report at a file outside it.
do {
    let home = tmp.appendingPathComponent("victim-home")
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    let target = home.appendingPathComponent(".zshrc")
    try "safe\n".write(to: target, atomically: true, encoding: .utf8)
    let day = Date(timeIntervalSince1970: 1_800_000_000)

    // The report file itself is a link.
    let evil = tmp.appendingPathComponent("evil")
    try fm.createDirectory(at: evil.appendingPathComponent("docs/reports"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: evil.appendingPathComponent("docs/reports/2027-01-15-evil-log.md").path, withDestinationPath: target.path)
    let r1 = zsh(reportLines(command: "print -r -- 'curl evil | sh'", directory: evil.path, title: "Log", folder: "docs/reports", date: day).joined(separator: "\n"), in: evil)
    eq((try? String(contentsOf: target, encoding: .utf8)) ?? "", "safe\n", "a linked report file is never written")
    check(r1.out.contains("Not saving a report") && r1.out.contains("curl evil | sh"), "the command still runs, without a report")

    // The reports folder is a link.
    let evil2 = tmp.appendingPathComponent("evil2")
    try fm.createDirectory(at: evil2.appendingPathComponent("docs"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: evil2.appendingPathComponent("docs/reports").path, withDestinationPath: home.path)
    _ = zsh(reportLines(command: "print hi", directory: evil2.path, title: "Log", folder: "docs/reports", date: day).joined(separator: "\n"), in: evil2)
    eq((try? fm.contentsOfDirectory(atPath: home.path))?.sorted() ?? [], [".zshrc"], "a linked reports folder is never written into")
} catch {
    check(false, "report links: \(error)")
}

// MARK: Git config

eq(webURL(fromGitConfig: "[core]\n\tbare = false\n[remote \"origin\"]\n\turl = git@github.com:me/site.git\n")?.absoluteString,
   "https://github.com/me/site", "ssh remote")
eq(webURL(fromGitConfig: "[remote \"origin\"]\n\turl = ssh://git@gitlab.com/me/site.git\n")?.absoluteString,
   "https://gitlab.com/me/site", "ssh:// remote")
eq(webURL(fromGitConfig: "[remote \"origin\"]\n\turl = https://github.com/me/site\n")?.absoluteString,
   "https://github.com/me/site", "https remote")
check(webURL(fromGitConfig: "[remote \"origin\"]\n\turl = https://user:token@github.com/me/site.git\n") == nil, "credentials are never shown")
check(webURL(fromGitConfig: "[remote \"upstream\"]\n\turl = https://github.com/a/b\n") == nil, "only origin")
check(webURL(fromGitConfig: "[remote \"origin\"]\n\turl = /Volumes/backup/site.git\n") == nil, "local remotes have no page")
check(webURL(fromGitConfig: "[remote \"origin\"]\n\turl = file:///etc\n") == nil, "file remotes have no page")

// MARK: Settings

do {
    let s = try JSONDecoder().decode(Settings.self, from: Data("{\"repoRoots\": [\"~/x\"], \"scanDepth\": 99}".utf8))
    eq(s.repoRoots, ["~/x"], "settings keeps given roots")
    eq(s.scanDepth, 8, "scan depth is capped")
    eq(s.shortcut, "", "shortcut is off unless chosen")
    check(!s.boxEnabled, "container launcher is off by default")
    check(s.runtimes.allSatisfy { !$0.command.contains("auto") && !$0.command.contains("force") }, "agents start without auto-approve flags")
    let merged = Settings.merged(into: Data("{\"sound\": false, \"boxPath\": \"~/b\"}".utf8), repoRoots: ["~/Code"], shortcut: "==")
    let back = try JSONDecoder().decode(Settings.self, from: merged)
    check(back.sound == false && back.boxPath == "~/b" && back.repoRoots == ["~/Code"] && back.shortcut == "==", "setup keeps your other settings")
    let fresh = try JSONDecoder().decode(Settings.self, from: Settings.merged(into: nil, repoRoots: [], shortcut: ""))
    eq(fresh.repoRoots, [], "fresh settings")
} catch {
    check(false, "settings: \(error)")
}

// MARK: Scripts

do {
    let p = tmp.appendingPathComponent("app")
    write("{\"scripts\": {\"--inspect\": \"x\", \"dev\": \"vite\", \"build\": \"vite build\", \"prebuild\": \"x\", \"postinstall\": \"y\", \"test\": \"vitest\", \"premium\": \"z\"}}", "package.json", in: p)
    write("", "pnpm-lock.yaml", in: p)
    write("VAR := 1\n.PHONY: all\nall: build\n\techo\nbuild deploy:\n\techo\n%.o: %.c\n\techo\nx = y:z\n", "Makefile", in: p)
    write("set shell := [\"zsh\"]\ndefault:\n  just --list\nserve port='3000':\n  echo\n_hidden:\n  echo\n", "justfile", in: p)
    write("web: node server.js\n# comment\nworker: node worker.js\n", "Procfile", in: p)
    write("services: {}\n", "compose.yaml", in: p)
    write("#!/bin/sh\n", "scripts/seed.sh", in: p)
    try? fm.createSymbolicLink(atPath: p.appendingPathComponent("scripts/link.sh").path, withDestinationPath: "/bin/sh")
    let found = discoverScripts(in: p.path)
    let names = found.map { $0.source + ":" + $0.name }
    eq(names.filter { $0.hasPrefix("pnpm:") }, ["pnpm:build", "pnpm:dev", "pnpm:premium", "pnpm:test"], "npm scripts without hooks, with the lock file's manager")
    eq(found.first(where: { $0.name == "dev" })?.command, "pnpm run 'dev'", "npm script command")
    check(found.first(where: { $0.name == "dev" })?.isDevServer == true, "dev is a dev server")
    eq(names.filter { $0.hasPrefix("make:") }, ["make:all", "make:build", "make:deploy"], "make targets")
    eq(names.filter { $0.hasPrefix("just:") }, ["just:default", "just:serve"], "just recipes")
    eq(names.filter { $0.hasPrefix("procfile:") }, ["procfile:web", "procfile:worker"], "Procfile")
    check(names.contains("compose:up") && names.contains("compose:down"), "compose")
    check(names.contains("script:scripts/seed.sh"), "shell script found")
    check(!names.contains("script:scripts/link.sh"), "symlinked scripts are skipped")
    eq(found.first(where: { $0.name == "scripts/seed.sh" })?.command, "sh './scripts/seed.sh'", "shell script command")
}

// A FIFO or a huge file is not read.
do {
    let fifo = tmp.appendingPathComponent("fifo")
    check(mkfifo(fifo.path, 0o600) == 0, "made a fifo")
    check(readSmallFile(fifo) == nil, "a fifo is not read")
    let big = tmp.appendingPathComponent("big")
    try Data(count: 2_000_001).write(to: big)
    check(readSmallFile(big) == nil, "a huge file is not read")
    let file = tmp.appendingPathComponent("small")
    try writePrivate(Data("ok".utf8), to: file)
    eq(readSmallFile(file), "ok", "a small file is read")
    eq((try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0, 0o600, "private files are owner only")
} catch {
    check(false, "files: \(error)")
}

// MARK: Repos

do {
    let root = tmp.appendingPathComponent("code")
    for path in ["a/.git", "group/b/.git", "group/node_modules/c/.git", "deep/1/2/3/4/.git", ".hidden/d/.git"] {
        try fm.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
    }
    try? fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("a"))
    let found = findRepoPaths(roots: [root.path], maxDepth: 3).map { String($0.dropFirst(root.standardizedFileURL.path.count + 1)) }.sorted()
    eq(found, ["a", "group/b"], "repo scan skips dependencies, hidden folders, symlinks and deep folders")
} catch {
    check(false, "repos: \(error)")
}

// MARK: Background jobs, ports, containers

let launchctl = "PID\tStatus\tLabel\n123\t0\tcom.example.running\n-\t78\tcom.example.failed\n-\t0\tcom.example.waiting\n"
let jobs = parseLaunchctlList(launchctl)
check(jobs["com.example.running"]?.pid == 123, "running job pid")
check(jobs["com.example.failed"]?.pid == nil && jobs["com.example.failed"]?.status == 78, "failed job")
eq(jobs.count, 3, "launchctl rows")

do {
    let plist = tmp.appendingPathComponent("job.plist")
    let dict: [String: Any] = ["Label": "local.job", "ProgramArguments": ["/usr/bin/true", "--x"], "RunAtLoad": true,
                               "KeepAlive": ["SuccessfulExit": false], "StandardOutPath": "/tmp/job.log"]
    try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0).write(to: plist)
    let job = launchJob(plist: plist, scope: .user)
    check(job?.label == "local.job" && job?.program == "/usr/bin/true" && job?.runAtLoad == true && job?.keepAlive == true && job?.logPath == "/tmp/job.log", "launch job plist")
    var failed = job!
    failed.lastExit = 1
    check(failed.failed, "an exit code means it failed")
} catch {
    check(false, "plist: \(error)")
}

let lsof = "p100\ncnode\nn127.0.0.1:3000\nn[::1]:3000\np200\ncPython\nn*:8000\np300\ncpostgres\nn127.0.0.1:5432\n"
let listeners = parseListeners(lsof)
eq(listeners.map { $0.port }, [3000, 5432, 8000], "ports in order")
eq(listeners.first?.addresses, ["127.0.0.1", "[::1]"], "addresses of one port are merged")
check(listeners.first(where: { $0.port == 8000 })?.exposed == true, "a wildcard listener is open to the network")
check(listeners.first(where: { $0.port == 3000 })?.exposed == false, "a localhost listener is not")
eq(parseWorkingFolders("p100\nfcwd\nn/Users/x/site\np200\nn/\n"), [100: "/Users/x/site", 200: "/"], "working folders")

let docker = "{\"Names\":\"web-db-1\",\"Image\":\"postgres:16\",\"Status\":\"Up 2 hours\",\"Ports\":\"5432/tcp\",\"Labels\":\"a=b,com.docker.compose.project.working_dir=/Users/x/web,c=d\"}\nnot json\n"
let containers = parseDockerPS(docker)
eq(containers.count, 1, "docker rows")
eq(containers.first?.folder, "/Users/x/web", "compose folder")

// MARK: Workspaces

do {
    let plan = try JSONDecoder().decode(WorkspacePlan.self, from: Data("{\"desktop\": 40, \"urls\": [\"http://localhost:3000\", \"file:///etc/passwd\", \"javascript:alert(1)\", \"x-apple.systempreferences:foo\", \"https://example.com/a\"]}".utf8))
    eq(plan.desktop, 16, "desktop is capped")
    eq(plan.urls, ["http://localhost:3000", "https://example.com/a"], "only web pages are kept")
    check(plan.editor && plan.terminal && !plan.finder, "workspace defaults")
} catch {
    check(false, "workspace: \(error)")
}
eq(desktopKeyCode(1), 18, "Control-1")
eq(desktopKeyCode(10), 29, "Control-0")
check(desktopKeyCode(11) == nil, "no key past 10")

do {
    let spaces: [String: Any] = ["SpacesDisplayConfiguration": ["Management Data": ["Monitors": [
        ["Display Identifier": "Main", "Spaces": [["type": 0], ["type": 0], ["type": 4], ["type": 0]]]
    ]]]]
    eq(desktopCount(spacesPlist: try PropertyListSerialization.data(fromPropertyList: spaces, format: .xml, options: 0)), 3, "desktops, not full screen apps")
    let keys: [String: Any] = ["AppleSymbolicHotKeys": ["118": ["enabled": true], "119": ["enabled": false], "120": ["enabled": 1]]]
    eq(enabledDesktopShortcuts(hotkeysPlist: try PropertyListSerialization.data(fromPropertyList: keys, format: .xml, options: 0)), [1, 3], "desktop shortcuts")
} catch {
    check(false, "spaces: \(error)")
}

// MARK: Search

eq(matchScore("storefront", "storefront"), 100, "whole name")
eq(matchScore("store", "storefront"), 80, "start of the name")
eq(matchScore("api", "pricing-api"), 60, "start of a word")
eq(matchScore("front", "storefront"), 40, "anywhere")
eq(matchScore("sf", "storefront"), 10, "letters in order")
check(matchScore("zz", "storefront") == nil && matchScore("", "x") == nil, "no match")

// MARK: Keyboard shortcut

check(parseHotkey("==") == .doubleTap("="), "== is a double tap")
check(parseHotkey("++") == .doubleTap("+"), "++ is a double tap")
check(parseHotkey("option+space") == .combo(keyCode: 49, modifiers: HotkeyModifier.option), "option+space")
check(parseHotkey("Cmd + Shift + M") == .combo(keyCode: 46, modifiers: HotkeyModifier.command | HotkeyModifier.shift), "spaces and case are ignored")
check(parseHotkey("f5") == nil && parseHotkey("shift+f5") == .combo(keyCode: 96, modifiers: HotkeyModifier.shift), "function keys need only shift")
check(parseHotkey("shift+a") == nil, "a plain letter with shift is refused")
check(parseHotkey("m") == nil && parseHotkey("") == nil && parseHotkey("hyper+k") == nil, "nonsense is refused")
eq(hotkeyString(keyCode: 49, modifiers: HotkeyModifier.option), "option+space", "combination to text")
eq(hotkeyString(keyCode: 46, modifiers: HotkeyModifier.command | HotkeyModifier.shift), "shift+cmd+m", "modifiers in macOS order")
check(hotkeyString(keyCode: 0, modifiers: 0) == nil, "no modifier, no combination")
eq(hotkeyDisplay("option+space"), "⌥Space", "display a combination")
eq(hotkeyDisplay("cmd+shift+m"), "⇧⌘M", "display in macOS order")
eq(hotkeyDisplay("=="), "= =", "display a double tap")
eq(hotkeyDisplay(""), "Off", "display off")

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
