# Repository Guidelines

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
