# Changelog

All notable changes to this project are documented in this file. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 1.1.0

- Search everything from Home: projects, the chosen project's scripts, your commands and sections. The arrow keys choose and Return opens it.
- Keyboard: ⌘1 to ⌘6 switch sections, ⌘, opens Settings, ⌘K searches everything, ⌘F finds in the section, ⌘R scans again. In Projects and Commands the arrow keys move through the list and Return opens or runs the highlighted item.
- Pick your own shortcut to open MacBolt: a combination such as ⌥Space, which needs no permission, or any key typed twice.
- Appearance: follow macOS, or always Light or Dark, from Settings or the View menu.
- The Home counts open Running at the matching group.
- Agents show how long they have run, and can be brought forward, shown in Finder or stopped.
- Stop buttons say Stop. Stopping a container says when it has stopped, or that it could not.
- The note about servers open to your network is one line, with the fix in a popover.
- The Commands categories wrap instead of running off the edge. Rows say Run when you point at them.
- The sidebar picks the project commands run in. Lists with no projects offer Add Folder… there and then.
- The header shows when MacBolt last scanned.
- "List dot files" moved from AI Agents to Local Dev.
- The web installer works with the bash that comes with macOS again.

## 1.0.0

The first public release.

- A larger window with a sidebar: Home, Projects, Commands, Running, Background, Workspaces and Settings.
- Projects list their own scripts from package.json, Makefile, justfile, Procfile, Compose files and shell scripts.
- Running shows local servers (with a warning when one is open to the network), Docker and Apple containers, coding agents and Terminal windows.
- Background shows launch agents and daemons, and starts or stops your own.
- Workspaces open a project with its editor, terminal or agent, dev server and pages on the Desktop you choose.
- A setup window on first launch; install and uninstall scripts; a new icon.
- Values typed into command blanks are now always quoted for the shell.
