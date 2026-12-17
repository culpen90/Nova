# Nova

Nova is a local, English-language Mac assistant. Say or type what you want to accomplish in one conversation. Qwen receives your complete message and can answer, ask a question or request Mac actions. It can use the result of one step to decide what to do next. Replies appear in a floating, click-through card and in chat. Nova never speaks replies aloud.

## Install on Mac

**[Download Nova from GitHub Releases](https://github.com/culpen90/Nova/releases/latest)** · Apple silicon · macOS 14 or later

1. Open the **DMG**, drag **Nova** to **Applications**, then eject the disk image. If you prefer the **ZIP**, unzip it and move **Nova.app** to Applications instead.
2. Install and open [Ollama for Mac](https://ollama.com/download/mac) for both conversation and computer control. Nova already includes the English speech models.
3. Open Nova. In **Nova → Settings → Local model**, choose **Download** if Qwen is missing. If Ollama was offline, choose **Reconnect** first. The status reads **On device** when ready.

Nova is ad hoc signed and has no Apple notarization. If macOS says it cannot verify the developer, check the download against the release’s SHA-256 checksum. If you trust the copy, try opening Nova, then go to **System Settings → Privacy & Security → Open Anyway** for Nova. See [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445).

## Start using Nova

Open **Nova.app** in your Applications folder. Click **Start voice** or press **Control–Option–Space**. Allow Microphone access when macOS asks. Pause for about a second and a half between requests. You can still type with voice mode on. Click the mic button or press **Control–Option–Space** to end voice input. **Control–Option–Period** stops voice and cancels pending work immediately. A spoken “stop listening” now goes to Qwen like any other request and can be misunderstood.

Close the chat window to keep Nova in the menu bar. Click the waveform icon or press **Control–Option–N** to get back to it. Turn on **Open Nova at login** in settings if you want it to start after you sign in. The microphone starts off at each launch.

| Shortcut | Effect |
| --- | --- |
| Control–Option–N | Show chat |
| Control–Option–Space | Toggle voice input |
| Control–Option–D | Start or finish freehand drawing |
| Control–Option–K | Dismiss the text, drawings and Nova’s cursor, keep listening |
| Control–Option–Period | Stop listening, cancel pending work and clear the overlay |

### Try it

Try **“Check whether Calculator is open, and if it isn’t, open it.”** Qwen can request a status check, read the result, then propose opening Calculator only when needed. Review each proposed step. You can ask a follow-up such as **“What did you find?”**

These examples describe possible results. Qwen can make mistakes, miss a condition or respond in words alone. Check the activity receipts to see what actually ran. See [natural requests](https://github.com/culpen90/Nova/wiki/Natural-requests) for examples, limits and verification.

| Say or type | Intended result |
| --- | --- |
| “Could you open Calculator for me?” | Opens a local application |
| “Open Calculator and then tell me what time it is” | Runs a short sequence |
| “Open up Chrome then go to GitHub” | Opens github.com in Chrome after approval by default |
| “What apps are running?” | Lists regular apps |
| “Remember that I prefer short answers” | Saves a fact for later recall |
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
- “Where do I click to write a new message?” lets Qwen request the available button labels, then identify one or point at it. Suggestions can be wrong.
- “Click that” after pointing to a pressable control uses the same named button in the same app. An expired, cleared or cross-app reference won’t resolve.
- “Move this window to the left” and “Scroll down” work in supported windows.
- “Type good morning” inserts at the selection in an editable text field. “Press Tab” and “Open a new tab” send supported keys.
- “Summarize my selection” lets Qwen request the selection as a tool result. Choose up to 5,000 characters. Select the text before making the request.

For apps with missing accessibility labels, enable **Find text visually** and allow Screen Recording. This optional fallback uses Apple Vision on one display when you ask to locate a label. OCR is for pointing only. Nova does not save screen images or use them to perform clicks. You can always point at named screen positions and draw without these permissions.

### Use Nova’s cursor

<img src="docs/images/nova-cursor.png" width="372" alt="Nova’s purple cursor hovering over the Blueberry button in a test window">

Say or type **“Move your cursor to 300, 200”**. The purple arrow labeled **Nova** moves to that position, measured in points from the top left of the display under your mouse. You can still move your own pointer and click through Nova’s. **“Circle your cursor”** marks Nova’s position. **“Circle my cursor”** marks yours.

With Accessibility allowed, try **“Move your cursor to the Share button”**, then **“Click there”**. Check the label and app before approving. You can also say **“Hover over Share”** to send a mouse move without pressing, or **“Scroll down”** to scroll where Nova is pointing in the target window. If there is no usable position, scrolling starts at the window center. Hover and scroll support varies by app.

Nova can bring the target app forward. It needs a unique, accessible, pressable control for clicks and hovers. A screen coordinate or visual text match alone cannot authorize one. Use **“Hide your cursor”** or **Control–Option–K** to dismiss the pointer. See [Nova’s cursor](https://github.com/culpen90/Nova/wiki/Nova-cursor) for approvals, troubleshooting and live test instructions.

### Action approvals

By default, Nova asks before Qwen accesses apps or memories, opens a website, draws, points, clicks, types or reads selected text. Checking the time, clearing the overlay, hiding the cursor and turning off voice can run directly. Check every proposed step, target and literal value. **Allow once** covers just the displayed group. A later group can need another approval. **Cancel** discards it. Pending requests expire after 90 seconds, including while you read the warning.

<img src="docs/images/nova-review.png" width="360" alt="Nova showing one review for two proposed memory actions in a sample conversation">

**Always Allow applies to every prompt.** It skips review for all supported actions across apps, including typed and spoken commands, queued requests and follow-up actions. Qwen can misunderstand a request or act on misleading text returned from another app. Nova could send private information, submit an order or confirm a deletion before you can stop it. Voice mode can pick up nearby speech or recordings. Nova cannot verify who is speaking.

Choose **Always Allow…** on a review card or open **Settings → Action approvals**. Read the warning, check the acknowledgment and confirm. If a request is shown, confirming also runs it. The setting stays on after restart and after clearing chat history. It does not grant macOS permissions or change screen-lock, focus or secure-field checks.

To restore reviews, click **Turn Off** in chat, switch it off in Settings or choose **Turn Off Always Allow** in the menu bar. **Control–Option–Period** stops listening and cancels pending work without changing the setting. Neither action can undo completed steps.

## How it works

- Nova uses local [Ollama chat](https://docs.ollama.com/api/chat) on `127.0.0.1:11434`. It prefers an installed `qwen3.5:2b-q4_K_M` or `qwen3.5:2b` for multi-step tasks. The original `qwen3:0.6b` remains supported and is the smaller Settings download. The badge shows the selected model. Reopen Nova after installing a different tag.
- Silero detects speech and pauses. Whisper base.en transcribes a complete turn locally. Keep each recording under 90 seconds including pauses. Sleep, screen lock and device changes stop capture. Optional **Require “Nova”** filters voice input before submission and keeps the name in the transcript. It cannot verify who is speaking.
- Each accepted request reaches Qwen as one user message with its original spacing and line breaks. Nova supplies available tools and up to five completed exchanges from this session separately. It adds no system persona, examples, hidden time, memory dump or yes/no reply check. Ollama and the model still apply their own chat format and context limit.
- Nova only executes validated [tool calls](https://docs.ollama.com/capabilities/tool-calling). It returns observations separately, including approved selections and saved memories. Qwen may quote them in replies. There is no general shell or code execution tool. One request can run up to five actions across rounds. A failure can leave earlier steps in effect.
- Marking and speech recognition are local. Ollama model downloads, opening sites, using networked apps and web searches can use the internet. A browser action can send the search or URL to another service.
- Audio is processed in memory. By default Nova stores the last 250 turns, including accepted voice transcripts, in a user-only, unencrypted JSON file at `~/Library/Application Support/NovaAssistant/conversation.json`. Use **Clear conversation** to remove turns and reset model context. Turning off **Keep chat history** clears saved turns while leaving the current session in memory. Explicit memories have individual **Forget** buttons. Clear history as well to remove a fact from recent messages. Created notes live in the adjacent `Notes` directory.
- If a button is missing, duplicated, unlabeled or not accessible, use the exact control label or perform the step yourself. Text fields and window sizing vary by app. Screen drawings are static and do not track moving content. Long answers remain readable in the chat window.

## Build on Apple silicon

Requires macOS 14 or later, Xcode with Swift 5.10 or later, CMake, Git, curl and [Ollama](https://ollama.com/download/mac). The package uses local static whisper.cpp libraries. Prepare them before opening Package.swift in Xcode.

```sh
./Scripts/prepare.sh
ollama pull qwen3:0.6b
./Scripts/build.sh --install
open ~/Applications/Nova.app
```

For the larger optional model, run `ollama pull qwen3.5:2b-q4_K_M` and reopen Nova. Nova never downloads it automatically.

The first build downloads pinned whisper.cpp source, Whisper base.en and Silero VAD weights. The preparation script checks the source revision and SHA-256 hashes. The build creates `dist/Nova.zip`. The optional install step copies the app to `~/Applications`. Quit Nova before updating. Signing is ad hoc by default. Set `SIGN_IDENTITY` for a stable local signing identity. macOS may ask again about permissions after a rebuild.

## Verify

```sh
swift test -j 4
NOVA_LIVE=1 swift test -j 4
```

Tests synthesize English audio to files without using a microphone. Live tests use local Qwen, briefly display overlays, and exercise a disposable AppKit window if the test runner has Accessibility access. No live test grants permissions. Use `NOVA_RENDER` with an existing output directory to export overlay renders. Speech and VAD license notices ship in the app. The Ollama model is installed separately.

## Contributing

**Every contributor must document changes in depth, both in the code they change and on the [GitHub wiki](https://github.com/culpen90/Nova/wiki).** This rule applies to new and returning contributors, maintainers, and the owner. Every pull request must include a substantive page update in [`wiki/`](wiki/), even for a one-line fix or a documentation-only change. GitHub publishes those pages after merge. Read the [contribution requirements](CONTRIBUTING.md) and the [worked example](wiki/Parsing-literal-text.md) before starting.
