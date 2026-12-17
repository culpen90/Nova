# Repository Guidelines

## Mandatory documentation for every contribution

Effective December 17, 2026, everyone must follow [CONTRIBUTING.md](CONTRIBUTING.md), including returning contributors, maintainers, the owner, and anyone using automation. There are no grandfathered contributors or small-change exemptions. Apply this to work being submitted or merged now, including work started earlier. Leave completed history intact.

- Document every new or changed declaration and behavior **in the code** in as much useful detail as possible. Cover private helpers, tests, scripts, and workflows. Explain intent, inputs, results, invariants, side effects, safety, failure paths, and the reasons behind decisions beside the implementation. Correct stale comments as you go.
- Every contribution must also create or substantively improve a [Nova GitHub wiki](https://github.com/culpen90/Nova/wiki) page in `wiki/` in the same pull request, with the same depth. This includes documentation, configuration, deletions, and one-line fixes. Explain how to use, verify, diagnose, and safely change the affected behavior. There is no length limit on either explanation.
- Run `python3 Scripts/check_documentation.py origin/main HEAD` after committing on an up-to-date branch. Review the actual explanations against the [documentation standard](wiki/Documentation-standard.md). Never merge with missing, superficial, or stale documentation, even if the automated minimums pass. After merge, verify publication on the live wiki.

## Project Structure

Nova is a macOS assistant built with Swift Package Manager. `Package.swift` defines three production targets.

- `Sources/Nova/` contains the SwiftUI and AppKit interface, request handling, action approvals, and desktop controls.
- `Sources/NovaCore/` handles command parsing, geometry, conversation history, Qwen requests, and speech processing.
- `Sources/LocalSpeech/` bridges Swift to whisper.cpp through a C API declared in `include/LocalSpeech.h`.

`Resources/` holds the app’s `Info.plist` and license notices. `Scripts/Icon.swift` generates the icon. Keep generated files in `.build/`, `.vendor/`, `.models/`, `.scratch/`, and `dist/` out of Git.

## Build and Run

Use an Apple silicon Mac running macOS 14+ with Xcode, Swift 5.10+, CMake, Git, and curl. Run commands from the repository root.

- Run `./Scripts/prepare.sh` before opening the package in Xcode. It builds pinned whisper.cpp libraries and verifies the Whisper and Silero model checksums.
- With Ollama running, use `ollama pull qwen3:0.6b` for local chat and live model tests.
- Run `./Scripts/build.sh` to build and sign the release app, then package it in `dist/Nova.zip`.
- For local development, quit Nova, run `./Scripts/build.sh --debug --install`, then launch with `open ~/Applications/Nova.app`.

## Coding Style

Indent Swift and C with four spaces and shell scripts with two. Use UpperCamelCase for Swift types, lowerCamelCase for members, and `nova_` prefixes for exported C functions. Keep UI state on `@MainActor`. Match nearby code since the repository has no configured formatter or linter.

## Desktop Action Safety

When adding an `Action.Verb`, check `review` and `targetsApp` in `Sources/NovaCore/Intent.swift`. Preserve screen-lock, focus, and secure-field checks even when Always Allow is enabled. Use OCR results only for pointing, never for clicks.

## Testing

Run `swift test -j 4` for the default XCTest suite. Add regression cases in `Tests/NovaCoreTests/`. Name files `<Feature>Tests.swift` and methods after behavior, as in `testBrowserPlanWaitsForApproval()`. No coverage percentage is enforced.

Run `NOVA_LIVE=1 swift test -j 4` to include local Qwen and desktop control tests. The disposable window in `Tests/Fixtures/ControlWindow.swift` requires an unlocked session and Accessibility access for the test runner.

## Commit and Pull Request Guidelines

Use short, imperative commit subjects like `Prepare Nova 1.0.0 for macOS distribution`. In pull requests, describe the behavior change, link related issues, and report tests run or skipped. Include screenshots for visible changes and flag changes to permissions or action approvals.
