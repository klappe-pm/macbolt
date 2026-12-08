# Security

This policy is also published at [macbolt.dev/security](https://macbolt.dev/security).

## Reporting a problem

Please report a suspected vulnerability privately, through GitHub security advisories: open this repository's **Security** tab and choose **Report a vulnerability**, or go to <https://github.com/klappe-pm/macbolt/security/advisories/new>. Do not open a public issue for it. Include your macOS version, the steps that show the problem and, if it involves your configuration, the relevant part with anything private removed.

Only the latest release and the `main` branch receive security fixes.

## What MacBolt is trusted to do

MacBolt runs on your Mac, as you. It needs no administrator rights, makes no network requests and collects nothing. It reads your git folders, the process list and launchd's job list, and it opens apps and terminals when you ask.

Your files in `~/Library/Application Support/MacBolt` are the trust boundary. Anyone who can edit `commands.json` or `settings.json` can decide what a click runs, so protect them like any file that leads to code running as you. MacBolt keeps that folder owner-only (0700) and its files owner-only (0600), and corrects the permissions at every launch.

## Protections

- **Commands run where you can see them.** Every command opens in a terminal window with the command printed first. Nothing is run silently.
- **Blanks cannot become commands.** A value typed into a `<placeholder>` is quoted for the spot it sits in: bare, inside double quotes or inside single quotes, so the shell sees one literal value and `$(...)`, backticks, `;`, globs and newlines stay text. A command with blanks that also uses `$(...)`, backticks, `$'...'`, a here-document or a comment is refused, because quoting cannot be guaranteed there. The tests run hostile values through zsh to prove it.
- **Risky commands ask first.** Commands marked ⚠︎ show the exact command and need Run Anyway.
- **Run scripts are private and delete themselves.** Each is written with a random name and owner-only permissions in an owner-only folder, and removes itself as soon as it starts. The folder is also cleared at every launch.
- **Stopping asks first.** Stopping a server, container or job needs a confirmation. A server is stopped with SIGTERM, only among your own processes, and only after MacBolt checks that the same process still holds the port.
- **System jobs are read-only.** MacBolt starts and stops only your own launch agents, through `launchctl` in your user session. Jobs for all users and system daemons are shown, never changed.
- **Only web pages open.** Workspace pages must be `http` or `https` addresses; others are dropped when the file is read. Remote addresses that carry a user name or password are ignored, so a token in a git remote is never shown.
- **The shortcut keeps nothing.** With the shortcut on, MacBolt compares each key typed in other apps with the shortcut character and drops it. It never stores, logs or sends keys.
- **Network exposure is flagged.** A dev server listening on every interface is marked as open to your network.
- **The installer replaces only MacBolt.** It will not overwrite an app named MacBolt with another bundle identifier. The uninstaller removes only apps carrying MacBolt's bundle identifier, and only Dock tiles with that identifier or at MacBolt's exact install path.
- **Reports stay in the project.** A report is saved only when its folder resolves inside the project and the report file is not a link, so a cloned repository cannot redirect the output into another file.
- **Scans run nothing and read little.** Scanning reads git's own files directly and starts no git process. It skips links, hidden folders, and anything that is not a regular file or is larger than a megabyte.
- **Tools run directly.** System tools (`lsof`, `launchctl`, `ps`, `docker`) are started with argument lists, never through a shell. The one exception is a fixed AppleScript line that opens Mission Control to add a Desktop; it contains no outside values.

## Limits worth knowing

- MacBolt is built and signed ad hoc on your Mac. It is not notarized and is not meant to be copied to another Mac.
- Accessibility, if you grant it, lets MacBolt press keys for you (the Desktop shortcuts) and see keys typed in other apps (the `==` shortcut). A key combination such as ⌥Space does not need it. Leave it off if you use neither.
- Agents in your `runtimes` start with the command you give. Adding an approve-without-asking flag is your choice.
- Reports saved by read-only commands contain whatever the command printed. Check them before committing.
- Project scripts (package.json, Makefile, Procfile and the like) run exactly as written in the project. Running a script from a repository is trusting that repository, as it would be in a terminal.
- The web installer builds a tagged release from GitHub. If you would rather not pipe a script into a shell, clone the repository and run `./scripts/install.sh`.
