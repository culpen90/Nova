# Nova

Nova is a local, English-language Mac assistant. You can talk while using another app or type into the same conversation. Nova asks Qwen whether a text response is useful. Answers appear in a floating, click-through card and in the conversation. Simple actions can complete quietly. Nova never speaks replies aloud.

## Install on Mac

**[Download Nova from GitHub Releases](https://github.com/culpen90/Nova/releases/latest)** · Apple silicon · macOS 14 or later

1. Open the **DMG**, drag **Nova** to **Applications**, then eject the disk image. If you prefer the **ZIP**, unzip it and move **Nova.app** to Applications instead.
2. Install and open [Ollama for Mac](https://ollama.com/download/mac) for local chat and suggestions. Nova already includes the English speech models.
3. Open Nova. In **Nova → Settings → Local model**, choose **Download** if Qwen is missing. If Ollama was offline, choose **Reconnect** first. The status reads **On device** when ready.

Nova is ad hoc signed and has no Apple notarization. If macOS says it cannot verify the developer, check the download against the release’s SHA-256 checksum. If you trust the copy, try opening Nova, then go to **System Settings → Privacy & Security → Open Anyway** for Nova. See [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445).

## Start using Nova

Open **Nova.app** in your Applications folder. Click **Start voice** or press **Control–Option–Space**. Allow Microphone access when macOS asks. Pause briefly between requests. You can still type into chat with voice mode on. Say **“stop listening”** to stop the microphone and cancel pending work.

Close the chat window to keep Nova in the menu bar. Click the waveform icon or press **Control–Option–N** to get back to it. Turn on **Open Nova at login** in settings if you want it to start after you sign in. The microphone starts off at each launch.

| Shortcut | Effect |
| --- | --- |
| Control–Option–N | Show chat |
| Control–Option–Space | Toggle voice input |
| Control–Option–D | Start or finish freehand drawing |
| Control–Option–K | Dismiss the text, drawings and Nova’s cursor, keep listening |
| Control–Option–Period | Stop listening, cancel pending work and clear the overlay |

### Try it

| Say or type | What happens |
| --- | --- |
| “Could you open Calculator for me?” | Opens a local application |
| “Open Calculator and then tell me what time it is” | Runs a short sequence |
| “Open up Chrome then go to GitHub” | Opens github.com in Chrome after approval by default |
| “What apps are running?” | Lists regular apps |
| “Remember that I prefer short answers” | Saves an explicit memory |
| “What do you remember about me?” | Retrieves saved memories |
| “Point to the microphone button” | Outlines Nova’s voice control when chat is active |
| “Move your cursor to the top right” | Moves Nova’s pointer independently of yours |
| “Hide your cursor” | Removes Nova’s pointer and leaves drawings in place |
| “Draw an arrow from the top left to the center” | Draws across the display under the pointer |
| “Draw a line from 120, 200 to 600, 300” | Uses screen points from the display’s top left |
| “Circle the cursor” | Marks the current pointer position |
| “Clear the overlay” | Removes marks and text |
| “Open Downloads” | Opens a Finder folder |
| “Search the web for picnic recipes” | Searches Google in your browser |
| “Make a note saying Pick up basil” | Creates a new text file in Nova’s Notes folder and opens it in TextEdit |

### Control another app

Allow **Nova** under **System Settings → Privacy & Security → Accessibility** for window control and named controls. Use the gear in Nova to reach the permission settings. Switch to the app you want to work with. Speak directly, or reopen chat with Control–Option–N. Nova remembers the last regular app you used while its own chat is in front.

- “List the buttons” shows labeled controls in that app.
- “Highlight the Share button” or “Underline Search” marks a visible label.
- “Where do I click to write a new message?” asks Qwen to suggest one of the available control labels and point at it. Suggestions can be wrong.
- “Click that” after pointing to a pressable control uses the same named button in the same app. An expired, cleared or cross-app reference won’t resolve.
- “Move this window to the left” and “Scroll down” work in supported windows.
- “Type good morning” inserts at the selection in an editable text field. “Press Tab” and “Open a new tab” send supported keys.
- “Summarize my selection” uses up to 5,000 selected characters. Select the text before making the request.

For apps with missing accessibility labels, enable **Find text visually** and allow Screen Recording. This optional fallback uses Apple Vision on one display when you ask to locate a label. OCR is for pointing only. Nova does not save screen images or use them to perform clicks. You can always point at named screen positions and draw without these permissions.

### Use Nova’s cursor

<img src="docs/images/nova-cursor.png" width="372" alt="Nova’s purple cursor hovering over the Blueberry button in a test window">

Say or type **“Move your cursor to 300, 200”**. The purple arrow labeled **Nova** moves to that position, measured in points from the top left of the display under your mouse. You can still move your own pointer and click through Nova’s. **“Circle your cursor”** marks Nova’s position. **“Circle my cursor”** marks yours.

With Accessibility allowed, try **“Move your cursor to the Share button”**, then **“Click there”**. Check the label and app before approving. You can also say **“Hover over Share”** to send a mouse move without pressing, or **“Scroll down”** to scroll where Nova is pointing in the target window. If there is no usable position, scrolling starts at the window center. Hover and scroll support varies by app.

Nova can bring the target app forward. It needs a unique, accessible, pressable control for clicks and hovers. A screen coordinate or visual text match alone cannot authorize one. Use **“Hide your cursor”** or **Control–Option–K** to dismiss the pointer. See [Nova’s cursor](https://github.com/culpen90/Nova/wiki/Nova-cursor) for approvals, troubleshooting and live test instructions.

### Action approvals

By default, Nova asks before clicks, hovers, key presses, typing, web navigation, searches, reading selections, creating notes and acting on Qwen suggestions. Check the steps, target app and destination. **Allow once** approves only the current request. **Cancel** discards it. Pending requests expire after 90 seconds, including while you read the warning.

**Always Allow applies to every prompt.** It skips review for all supported actions across apps, including typed and spoken commands, queued requests and Qwen suggestions. Nova could send private information, submit an order or confirm a deletion before you can stop it. Voice mode can pick up nearby speech or recordings. Nova cannot verify who is speaking.

Choose **Always Allow…** on a review card or open **Settings → Action approvals**. Read the warning, check the acknowledgment and confirm. If a request is shown, confirming also runs it. The setting stays on after restart and after clearing chat history. It does not grant macOS permissions or change screen-lock, focus or secure-field checks.

To restore reviews, click **Turn Off** in chat, switch it off in Settings or choose **Turn Off Always Allow** in the menu bar. **Control–Option–Period** stops listening and cancels pending work without changing the setting. Neither action can undo completed steps.

## How it works

- The text model is [Qwen3 0.6B](https://qwenlm.github.io/blog/qwen3/), the smallest official Qwen3 dense release. Nova uses the local Ollama tag `qwen3:0.6b` on `127.0.0.1:11434`. Nova tries to open Ollama if it is installed. If the model is missing, choose **Download** in Nova settings.
- Silero VAD detects speech and pauses, then Whisper base.en transcribes each turn locally through whisper.cpp. Voice mode stays on until stopped, interrupted by a device change or suspended by sleep or screen lock. Keep each turn under 26 seconds. In a shared space, enable **Require “Nova”** to filter background speech. The wake name is not speaker authentication.
- Explicit commands use a limited action vocabulary and support sequences of up to five steps. Less literal commands can go to Qwen for a suggestion. There is no general-purpose shell or code execution tool. Short, concrete requests work best.
- A separate Qwen decision controls whether to display a reply. Chat uses recent turns and saved memories. Activity receipts, errors, mic state and approval controls remain available even when there is no reply. Model decisions can misclassify speech or skip a useful response. Rephrase or use a direct question if that happens.
- Marking and speech recognition are local. Ollama model downloads, opening sites, using networked apps and web searches can use the internet. A browser action can send the search or URL to another service.
- Audio is processed in memory. By default Nova stores the last 250 turns, including accepted voice transcripts, in a user-only, unencrypted JSON file at `~/Library/Application Support/NovaAssistant/conversation.json`. Use **Clear conversation** or turn off **Keep chat history**. Explicit memories have individual **Forget** buttons. Clear history as well to remove a fact from recent messages. Created notes live in the adjacent `Notes` directory.
- If a button is missing, duplicated, unlabeled or not accessible, use the exact control label or perform the step yourself. Text fields and window sizing vary by app. Screen drawings are static and do not track moving content. Long answers remain readable in the chat window.

## Build on Apple silicon

Requires macOS 14 or later, Xcode with Swift 5.10 or later, CMake, Git, curl and [Ollama](https://ollama.com/download/mac). The package uses local static whisper.cpp libraries. Prepare them before opening Package.swift in Xcode.

```sh
./Scripts/prepare.sh
ollama pull qwen3:0.6b
./Scripts/build.sh --install
open ~/Applications/Nova.app
```

The first build downloads pinned whisper.cpp source, Whisper base.en and Silero VAD weights. The preparation script checks the source revision and SHA-256 hashes. The build creates `dist/Nova.zip`. The optional install step copies the app to `~/Applications`. Quit Nova before updating. Signing is ad hoc by default. Set `SIGN_IDENTITY` for a stable local signing identity. macOS may ask again about permissions after a rebuild.

## Verify

```sh
swift test -j 4
NOVA_LIVE=1 swift test -j 4
```

Tests synthesize English audio to files without using a microphone. Live tests use local Qwen, briefly display overlays, and exercise a disposable AppKit window if the test runner has Accessibility access. No live test grants permissions. Use `NOVA_RENDER` with an existing output directory to export overlay renders. Speech and VAD license notices ship in the app. The Ollama model is installed separately.

## Contributing

**Every contributor must document changes in depth, both in the code they change and on the [GitHub wiki](https://github.com/culpen90/Nova/wiki).** This rule applies to new and returning contributors, maintainers, and the owner. Every pull request must include a substantive page update in [`wiki/`](wiki/), even for a one-line fix or a documentation-only change. GitHub publishes those pages after merge. Read the [contribution requirements](CONTRIBUTING.md) and the [worked example](wiki/Parsing-literal-text.md) before starting.
