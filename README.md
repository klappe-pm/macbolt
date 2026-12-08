<a href="https://macbolt.dev"><img src="assets/github/banner.png" alt="MacBolt: everything you build with, one click from the Dock. Projects, scripts, dev servers, containers, coding agents, background jobs and workspaces, in one Mac app."></a>

<p align="center">
  <a href="https://macbolt.dev"><strong>Website</strong></a> ·
  <a href="#install"><strong>Install</strong></a> ·
  <a href="#use-cases"><strong>Use Cases</strong></a> ·
  <a href="#uninstall"><strong>Uninstall</strong></a>
</p>

<p align="center">
  <a href="https://github.com/klappe-pm/macbolt/actions/workflows/test.yml"><img src="https://img.shields.io/github/actions/workflow/status/klappe-pm/macbolt/test.yml?branch=main&style=for-the-badge&label=tests&labelColor=15171c" alt="Test status"></a>
  <img src="https://img.shields.io/badge/macOS-26-ffc51f?style=for-the-badge&labelColor=15171c" alt="macOS 26">
  <img src="https://img.shields.io/badge/dependencies-none-ffc51f?style=for-the-badge&labelColor=15171c" alt="No dependencies">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-ffc51f?style=for-the-badge&labelColor=15171c" alt="MIT license"></a>
</p>

<p align="center">
  <img src="site/assets/screens/projects-light.png" width="860" alt="MacBolt's Projects view: a project's scripts, its running dev server, database containers and Claude Code session, with buttons to open a workspace, a terminal or an editor">
</p>

---

When you build with AI tools, the scripts pile up. A dev server in one project, a database in Docker for another, an agent running in a third terminal, a background job you installed last month and forgot. You end up remembering which command starts what, and which port belongs to which project.

MacBolt keeps track for you. It sits in your Dock. One click opens a window with every git project on your Mac, what each one can run, and everything that is running right now. Another click, or Esc, puts it away.

It is written for people who are new to this or somewhere in the middle: you do not need to know what `launchctl` or `lsof` are to see what they would tell you.

## Contents

- [What It Does](#what-it-does)
- [Requirements](#requirements)
- [Install](#install)
- [Setup](#setup)
- [A Worked Example](#a-worked-example)
- [Use Cases](#use-cases)
- [Configuration](#configuration)
- [Security and Privacy](#security-and-privacy)
- [Troubleshooting](#troubleshooting)
- [Uninstall](#uninstall)
- [Development](#development)

## What It Does

| Section | What you get |
|---|---|
| **Home** | Counts of local servers, containers, agents and background jobs, your six most recent projects, and the commands you ran last. |
| **Projects** | Every git project under your code folders. For each one: its branch, the scripts it can run (from `package.json`, a `Makefile`, a `justfile`, a `Procfile`, a Compose file and `scripts/*.sh`), what is running for it, and buttons for a terminal, your editor, the web page and a coding agent. |
| **Commands** | A library of git and dev commands. Commands with blanks such as `<branch>` ask for them first; risky ones ask before they run. Read-only ones, such as `git status`, also save their output as a dated Markdown report in the project. |
| **Running** | Programs of yours listening on a port, with the project each belongs to and a warning when one is reachable from your network. Docker and Apple containers. Claude Code, Codex and other agents, and the folder each works in. Terminal windows. |
| **Background** | Launch agents and daemons, the programs macOS starts at login and keeps alive: which are running, which are waiting, and which failed last time. Start and stop your own. |
| **Workspaces** | For each project, the Desktop it opens on and what opens with it: the editor, a terminal or an agent, the dev server, the pull requests page, any local pages. |

Other things worth knowing:

- **A keyboard shortcut.** Turn it on to open or close MacBolt from any app: type `==`, or record your own in Settings, such as ⌥Space.
- **Search everything.** Type on Home to find a project, a script or a command; the arrow keys choose and Return opens it. ⌘K jumps there from anywhere, ⌘1 to ⌘6 switch sections, ⌘R scans again.
- **Light or dark.** Follow macOS, or pick Light or Dark in Settings or the View menu.
- **Your apps.** It opens projects in the terminal and editor you choose: Terminal, iTerm, Ghostty, Warp; VS Code, Cursor, Zed, Windsurf and others.
- **Light on the battery.** It scans when you open it, at most once a minute for what is running and every 15 minutes for projects and jobs.
- **No dependencies.** One Swift app built on your Mac with the tools Apple provides. Nothing to download at run time.

## Requirements

| Requirement | Notes |
|---|---|
| macOS 26 | MacBolt targets the current macOS only. |
| Command Line Tools | `xcode-select --install`. MacBolt is compiled on your Mac, so it is never quarantined and never needs notarizing. |
| Docker Desktop, agents | Optional. MacBolt shows them when they are there. |

No administrator rights are needed.

## Install

The quick way. It downloads the source, builds it, installs `MacBolt.app` and pins it to your Dock. [Read the script](site/install.sh) first if you like; it is short.

```sh
curl -fsSL https://macbolt.dev/install.sh | bash
```

From a checkout:

```sh
git clone https://github.com/klappe-pm/macbolt.git
cd bolt
./scripts/install.sh
```

| Option | Effect |
|---|---|
| `--user` | Install in `~/Applications` instead of `/Applications`. |
| `--no-dock` | Do not pin it to the Dock. |
| `--no-open` | Do not open it when done. |

To update, run the same command again. Your settings are kept.

## Setup

The first time MacBolt opens, a short setup asks four things:

1. **Folders.** MacBolt suggests the code folders it finds in your home folder, with how many projects each holds. Tick the ones you use or add your own.
2. **Apps.** Your terminal and editor, and the coding agents it found.
3. **Shortcut.** Whether `==` should open MacBolt. This, and choosing a Desktop for a workspace, use the Accessibility permission. Both are optional. In Settings you can record a different shortcut, such as ⌥Space, which needs no permission.
4. **Dock.** One click keeps MacBolt in the Dock.

<p align="center">
  <img src="site/assets/screens/setup-2-light.png" width="560" alt="Setup, step two: three code folders found, with project counts and checkboxes">
</p>

Run it again any time from Settings or the Dock icon's right-click menu.

## A Worked Example

Say you are building a shop front with Next.js and Postgres, and you use Claude Code. Its folder is `~/Code/storefront` and it has these scripts in `package.json`: `dev`, `build`, `lint`, `test`, plus a `compose.yaml` for the database.

**1. Find it.** Click the bolt in the Dock. `storefront` is at the top of Home because you worked on it last. Click it.

**2. Start the database and the dev server.** In Projects, under Scripts, click `up` under Docker Compose, then `dev` under package.json. Each runs in its own terminal tab, in the project's folder. A green dot appears on the project, and Running now shows `:3000 node`, `storefront-db-1` and `storefront-cache-1`.

**3. Start the agent.** Choose Agent, then Start Claude Code. It opens in the project folder. MacBolt lists it under Running, Agents.

**4. Make it one click.** In Workspaces, open `storefront` and set:

| Setting | Value |
|---|---|
| Open on | Desktop 2 |
| Open | The project in your editor, a terminal in the project |
| In the terminal | Start Claude Code |
| Also run | `dev` |
| Pages | `http://localhost:3000` |

Tomorrow, Open Workspace switches to Desktop 2 and opens the editor, the dev server, Claude Code and the page, in that order.

<p align="center">
  <img src="site/assets/screens/workspaces-light.png" width="760" alt="Workspaces: storefront opens on Desktop 2 with the editor, a terminal starting Claude Code, the dev script and localhost:3000">
</p>

**5. Commit.** Commands, then Stage everything and commit. MacBolt asks for the message, shows you the exact command, then runs it in the project.

**6. Wrap up.** In Running, the stop button ends the dev server after asking. MacBolt sends the normal quit signal, the same as Control-C.

## Use Cases

- **Ten side projects, one memory.** Each project lists its own scripts, so you never need to reopen `package.json` to remember whether it was `dev` or `start`.
- **What is on port 3000?** Running names the program, the project it came from and its folder, and stops it for you.
- **Agents in many folders.** See which projects Claude Code or Codex are working in right now.
- **The job you forgot.** Background shows the updater, database or model server that starts at login, and whether it is failing.
- **One Desktop per project.** Workspaces give each project its own Desktop with the same windows every time.
- **Git without memorizing flags.** The command library covers pulling, branching, stashing, rebasing and cleaning up, and asks before anything destructive.
- **Status reports.** Read-only commands save their output in `docs/reports/` so you can paste them into a pull request or a chat with an agent.

## Configuration

Settings > Files opens these, and MacBolt rereads them each time it opens. They live in `~/Library/Application Support/MacBolt/`.

### settings.json

| Key | Meaning | Default |
|---|---|---|
| `repoRoots` | Folders scanned for git projects | Chosen during setup |
| `scanDepth` | How many folder levels down to look, up to 8 | `3` |
| `sound` | Play a sound when a command starts | `true` |
| `shortcut` | Opens MacBolt from any app: one character twice, such as `==`, or a combination such as `option+space` or `cmd+shift+m`. Settings records it for you. Empty turns it off | `""` |
| `reportsFolder` | Where in a project read-only commands save their output | `docs/reports` |
| `runtimes` | Agent commands offered in the Agent menu: `{ "name": "...", "command": "..." }` | Claude Code, Codex, Cursor |
| `boxPath` | Optional script that opens a project inside a container. Empty hides the container menu items | `""` |

Agents start without any approve-without-asking flag. Add one to `command` if you want it.

### commands.json

Your command library: groups, each with commands.

```json
[
  {
    "title": "Deploy",
    "children": [
      { "title": "Preview deploy", "command": "vercel deploy" },
      { "title": "Tag a release", "command": "git tag <version> && git push origin <version>" },
      { "title": "⚠︎ Delete a tag everywhere", "command": "git tag -d <tag> && git push origin :refs/tags/<tag>" },
      { "title": "Open pull requests", "command": "gh pr list", "report": true }
    ]
  }
]
```

- `<name>` is a blank MacBolt asks you to fill in. What you type is quoted, so it is always one literal value to the shell, never a second command.
- A title starting with ⚠︎ marks a risky command: MacBolt shows it and waits for Run Anyway.
- `"report": true` saves the output in the project; `false` never does. Left out, MacBolt decides from the command.

### workspaces.json

Written by the Workspaces section. Each project's path maps to its Desktop (`0` the current one, `-1` a new one, `1` to `16`) and what opens. Pages must be `http` or `https` addresses.

## Security and Privacy

MacBolt runs entirely on your Mac and makes no network requests. It collects nothing. See [SECURITY.md](SECURITY.md) for the full list and the [Privacy Policy](https://macbolt.dev/privacy) for the details; in short:

- Commands run in a terminal you can see, never hidden in the background.
- Values you type into blanks are quoted for the shell, and the tests prove it with hostile input.
- Run scripts are written with owner-only permissions and delete themselves once started.
- Reports are saved only inside the project, never through a link.
- Stopping anything asks first. Only your own launch agents can be started or stopped; system jobs are read-only.
- A double-tap shortcut such as `==` compares each key with its character and drops it. A combination such as ⌥Space is registered with macOS and needs no permission.
- Remote URLs with a user name or password in them are never shown or opened.

## Troubleshooting

| Problem | Fix |
|---|---|
| A project is missing | Add its parent folder in Settings, or raise `scanDepth`. Hidden folders and `node_modules` are skipped. |
| Open Workspace stays on the current Desktop | Workspaces lists what is missing: the Accessibility permission, more Desktops, or the "Switch to Desktop" shortcuts in System Settings > Keyboard > Keyboard Shortcuts > Mission Control. |
| `==` does nothing | Turn on Accessibility for MacBolt in System Settings > Privacy & Security. macOS asks again after each rebuild. Or record a key combination in Settings instead; it needs no permission. |
| A key combination does nothing | Another app already uses it; Settings says so under the shortcut. Record a different one. |
| A dev server is not listed | MacBolt lists programs started from inside a project folder. One started from your home folder is not tied to a project. |
| MacBolt asks to control Terminal | That is how it lists and arranges Terminal windows in Running. Decline and the rest still works. |

## Uninstall

```sh
curl -fsSL https://macbolt.dev/uninstall.sh | bash
```

Or from a checkout, `./scripts/uninstall.sh`. It quits MacBolt, removes the app, its Dock tile, its preferences and the permissions macOS granted it, and asks before deleting your commands and settings. `--all` deletes them without asking; `--keep-settings` keeps them. Only items with MacBolt's bundle identifier are removed.

## Development

```sh
./tests/run.sh      # unit tests, a bundle check, install and uninstall in a temporary folder, a privacy scan
make build          # build/MacBolt.app, nothing installed
make snapshots      # renders the screenshots in site/assets/screens from made-up projects
make icon           # rebuilds the icon from assets/icon.svg
```

The source is plain Swift and SwiftUI with no packages: `Core.swift` and `Discovery.swift` hold everything testable, `System.swift` talks to macOS, and the views are in `MainView.swift`, `Sections.swift` and `Onboarding.swift`. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License and Contact

[MIT](LICENSE). Made by [lappe.ai](https://lappe.ai). Read the [Security](https://macbolt.dev/security), [Privacy Policy](https://macbolt.dev/privacy), [Terms of Use](https://macbolt.dev/terms) and [Legal](https://macbolt.dev/legal) pages. Say hello at hello@macbolt.dev.
