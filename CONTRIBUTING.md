# Contributing

Thanks for helping. Bug reports, ideas and pull requests are welcome.

## Before you start

- For a bug, open an issue with the bug template. Attach the app logs (Settings > Advanced > Copy logs).
- For a new feature, open an issue first, so we can agree on the idea before you write code.

## Build

Requirements: Xcode 26 or later (for the `.icon` app icon), macOS 14 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate
open Wakeful.xcodeproj
```

The Xcode project is generated from `project.yml` and is not committed. Run `xcodegen generate` again after you pull changes to `project.yml`.

Debug builds are "Wakeful Dev" (`dev.duongdev.Wakeful.debug`, URL scheme `wakeful-dev://`) with updates off, so they can run next to an installed copy. Both copies write to the same log folder. The Debug `wakeful` tool (`Wakeful.app/Contents/Helpers/wakeful`) controls the Debug app only.

Shortcuts actions do not run on the ad-hoc signed Debug build ("couldn't communicate with the app"), because macOS needs a team ID. To test them, sign the build with your own certificate:

```bash
codesign --force --deep --options runtime --sign "Apple Development" build/DerivedData/Build/Products/Debug/Wakeful.app
```

## Lid-closed mode

Lid-closed mode needs a build signed with your own certificate, because macOS does not keep the fail-safe helper working in an ad-hoc build. In other builds, the mode stays off.

```bash
xcodebuild -project Wakeful.xcodeproj -scheme Wakeful -configuration Debug -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM=YOUR_TEAM_ID build
```

To test it, unplug external displays, turn the mode on and run `scripts/lid-test.sh`. Close the lid for about 1 minute, then open it. A gap in `scripts/lid-test.log` means the Mac slept. Read [the decision record](docs/adr/0001-lid-closed-mode-uses-clamshell-call.md) before you change this code.

## Releases

Maintainers release with `TEAM_ID=… scripts/release.sh`. It signs, notarizes and builds the DMG and appcast. With `--publish`, it also creates the GitHub release.

## Translations

UI text is in `App/Localizable.xcstrings`, and Siri phrases are in `App/AppShortcuts.xcstrings`. Open them in Xcode to edit. Translations other than English and Vietnamese are new and not yet checked by native speakers, so corrections are welcome. To add a language, add it in Xcode's String Catalog editor and translate every string.

## Tests

Run the core tests without Xcode:

```bash
swift test --package-path WakefulCore
```

## Pull requests

- Keep each pull request to one change.
- Add or update tests for logic in `WakefulCore`.
- Put all user-facing text in the String Catalog.
- Use [Conventional Commits](https://www.conventionalcommits.org/) for commit titles, for example `feat(menu): add custom duration` or `fix(power): stop session on unplug`.
- Add a line to the `Unreleased` section of [CHANGELOG.md](CHANGELOG.md) for user-visible changes.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).

## Code of conduct

This project follows the [Contributor Covenant](CODE_OF_CONDUCT.md).
