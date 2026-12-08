# Contributing

Thank you for helping improve MacBolt. Issues and pull requests are welcome. Open an issue to discuss a large change before writing it, so the effort goes where it will be merged. Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Setup

You need macOS 26 and the Command Line Tools (`xcode-select --install`). There are no packages to fetch.

```sh
git clone https://github.com/klappe-pm/macbolt.git
cd macbolt
./tests/run.sh
```

## Tests

`./tests/run.sh` builds the app, runs the unit tests, installs and uninstalls into a temporary folder without touching your Dock, and scans the tracked files for personal paths and secrets. Run it before every commit.

`make build` builds without installing. `./scripts/install.sh` is the command that changes your machine, so run it only when you mean to.

Screenshots come from `make snapshots`, which renders every section with made-up projects. Never commit screenshots of your own machine.

## Guidelines

- Keep it dependency free: Swift, SwiftUI and tools that ship with macOS.
- Put logic that can be tested in `Core.swift` or `Discovery.swift`, with a test in `tests/main.swift`. New parsing or quoting rules need a case that is accepted and a case that is refused.
- Do not loosen a safety check without explaining why in the pull request. See [SECURITY.md](SECURITY.md).
- Write interface text plainly, in sentence case; links and buttons in Title Case.

## Pull Requests

Keep each pull request to one change, describe what it does and how you tested it, and make sure `./tests/run.sh` passes. Add a line under Unreleased in [CHANGELOG.md](CHANGELOG.md) for any user-visible change.

## License

By contributing, you agree that your contributions are licensed under the MIT license in [LICENSE](LICENSE).
