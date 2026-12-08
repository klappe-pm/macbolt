# Contributing

Issues and pull requests are welcome.

## Working on the code

You need macOS 26 and the Command Line Tools (`xcode-select --install`). There are no packages to fetch.

```sh
git clone https://github.com/klappe-pm/macbolt.git
cd bolt
./tests/run.sh
```

The tests build the app, run the unit tests, install and uninstall into a temporary folder without touching your Dock, and scan the tracked files for personal paths and secrets. `make build` builds without installing; `./scripts/install.sh` is the command that changes your machine.

Screenshots come from `make snapshots`, which renders every section with made-up projects. Never commit screenshots of your own machine.

## Guidelines

- Keep it dependency free: Swift, SwiftUI and tools that ship with macOS.
- Put logic that can be tested in `Core.swift` or `Discovery.swift`, with a test in `tests/main.swift`. New parsing or quoting rules need a case that is accepted and a case that is refused.
- Do not loosen a safety check without explaining why in the pull request. See [SECURITY.md](SECURITY.md).
- Write interface text plainly, in sentence case; links and buttons in Title Case.
