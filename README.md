# Grand Blade

A creator camera for iPhone: a real selfie light made from the screen itself, tap-to-record
segments with no time limit, front-camera videos saved the right way round, and no forced posting.

Native Swift, SwiftUI and AVFoundation, no third-party dependencies. Minimum iOS 17.

## Status

Early development. See [PROGRESS.md](PROGRESS.md) for what is built and tested, and
[docs/PLAN.md](docs/PLAN.md) for the full plan.

## Layout

| Path | What |
|---|---|
| `Packages/GrandBladeCore` | Pure Swift logic (recording state machine, light math, file rules). Builds and tests on any platform with a Swift toolchain. |
| `App/` | The iOS app: SwiftUI screens and AVFoundation services. |
| `Tests/` | App unit tests and UI tests (run on the iOS simulator in CI, with screenshots). |
| `project.yml` | XcodeGen definition; CI generates the Xcode project from it. |
| `.github/workflows/` | `ci.yml` builds and tests every push; `release.yml` uploads to TestFlight. |

## Building

The Xcode project is generated, not committed:

```sh
brew install xcodegen
xcodegen generate
open GrandBlade.xcodeproj
```

Core logic alone: `swift test --package-path Packages/GrandBladeCore`.
