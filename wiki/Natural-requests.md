# Natural requests

Describe the outcome, constraints and exceptions together. Nova sends the entire accepted message to local Qwen before deciding whether a Mac tool is needed. A question about an action, a request to perform it and a request to type its name all use the same input. There is no mode switch.

## Try a conditional task

Use a [build containing this change](https://github.com/culpen90/Nova#build-on-apple-silicon) on an unlocked Mac with Ollama running. Look for the model name in the chat header. Open **Settings → Action approvals** and turn **Always Allow** off for these checks. Neither a text question nor a check for a running app requires Accessibility.

1. Open Calculator yourself. In Nova type **“Check whether Calculator is open, and if it isn’t, open it.”** Press Return or click Send. Use Shift–Return for a line break.
2. Look for a review to check whether Calculator is running. Read **every** step. For this test, approve just the status check. If the proposed group already includes a launch, cancel it. Qwen can miss the condition.
3. With Calculator running, expect an activity receipt saying it is open. Qwen can use that result to answer without another action. Compare its words with the receipt.
4. Quit Calculator and repeat the request. After a successful check, Qwen can request **Open “Calculator”**. Approving the check gives no permission to open the app. Choose **Cancel** to leave it closed, or **Allow once** to run that step. Look for the launch receipt and the app itself. Quit Calculator afterward if you opened it for the test.
5. Ask **“What did you find?”** in the same session. Switch between typing and speaking as needed. You can also ask **“Actually, just explain how I could open it myself.”** Cancel any suggestion to act when you wanted an explanation.

A small model can answer in words alone, propose the wrong action, miss a condition or say it will do something without issuing a call. Check the review and receipts, especially after long requests. The [sample review](https://github.com/culpen90/Nova/blob/main/docs/images/nova-review.png) uses a synthetic conversation and two memory tools. [Parsing literal text](https://github.com/culpen90/Nova/wiki/Parsing-literal-text) explains how to spot unwanted actions inside dictation.

## What changed for existing users

Earlier builds tried a local command grammar first. Some requests went through a shortened command prompt or a separate yes/no decision about whether to respond. Conversation also included a fixed persona, the time, selected memories and shortened messages. Those routes are gone. Even “thanks”, “cancel”, a request starting with “if”, and familiar commands reach the same chat endpoint. Without Ollama, Nova reports the failure and leaves the desktop alone. Keyboard shortcuts, menu actions and the drawing button remain available.

**Stop with the controls.** Click the mic button or press **Control–Option–Space** to toggle capture. **Control–Option–Period** or **Stop Everything** in the menu bar ends capture, cancels pending work, dismisses reviews, empties the queue and clears the overlay. They work independently of Qwen. A spoken “stop listening” is a request for the model. If it returns `stop_listening`, capture ends. That tool does not cancel the rest of the turn. With a review on screen, use the buttons or shortcuts since Nova ignores new voice input until the decision is resolved.

The existing journal, saved memories and preferences need no migration. In particular, **Always Allow stays enabled if you previously turned it on**. It can now cover several model decisions in one request. Qwen may misinterpret a transcript or follow misleading content in a selection or button label. Turn it off in the banner, menu bar or Settings to restore reviews. No setting undoes completed actions.

## Voice and text boundaries

[ChatView.submit](https://github.com/culpen90/Nova/blob/main/Sources/Nova/ChatView.swift) passes the original draft to [Agent.submit](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Agent.swift). There is no 4,000-character composer limit. Blank input is ignored. Nova checks a trimmed copy for emptiness. The actual string retains spaces, punctuation, Unicode, line endings, names, courtesies and text that resembles markup. The composer clears only when Nova accepts the request. A full queue leaves your draft editable.

[Voice](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Voice.swift) starts with the mic off. Grant Microphone access when prompted. Silero detects speech from mono 16 kHz samples. [SpeechStream.accept](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Speech.swift) waits for three qualifying 32 ms frames to start, retains up to twelve frames of lead-in and ends a turn after 38 quiet frames, about 1.2 seconds. Keep the total including lead-in and trailing silence below 90 seconds. A longer turn is discarded in full and stops capture. Restart with a shorter request. A long thinking pause can start a new turn, so use the text field when every clause must travel together.

[LocalSpeech.c](https://github.com/culpen90/Nova/blob/main/Sources/LocalSpeech/LocalSpeech.c) decodes each utterance locally with Whisper base.en. If every decoded segment looks like silence, the turn is empty. Otherwise it joins all segments in order, including lower-confidence parts that might contain a qualification. The audio queue copies and releases the native text buffer. Voice forwards the complete transcript to the main actor only for the same active capture session. The model receives text, not raw microphone audio. Recognition can introduce spaces, punctuation or wrong words. Check the microphone-marked turn in chat before approving actions.

The optional **Require “Nova”** setting in [Preferences](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Preferences.swift) checks the beginning of a voice turn. It defaults off and persists. A matching “Hey Nova” stays in the message. Typed input never needs a name. This option cannot identify the speaker. Stop capture in shared spaces, especially when reviews are disabled.

## What the local model receives

[Qwen.installedModel](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Qwen.swift) checks Ollama's local tags on launch or reconnect. It prefers `qwen3.5:2b-q4_K_M`, then `qwen3.5:2b`, then `qwen3:0.6b`. The 2B model was more reliable in local checks involving a second tool decision. No request text affects this choice. A submission during startup waits for the current connection check. When it leaves the queue, Nova selects the connected model and keeps that tag for all reviews and tool results in this turn. A reconnect can change the model for the next request. Stopping a waiting turn cancels its submission while the connection check can still update the badge. **Download** in Settings fetches the original compact tag only when no supported tag is present. To install the larger option yourself, run `ollama pull qwen3.5:2b-q4_K_M` and reopen Nova. Check for **Qwen3.5 2B** in the header.

[Qwen.chat](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Qwen.swift) uses [Ollama chat](https://docs.ollama.com/api/chat) at `http://127.0.0.1:11434/api/chat` with redirects disabled. Each submission contributes exactly one new `user` message. For example, the following array shows a possible exchange through the first status observation. Actual API requests also contain the model tag, transport options and the list of [available tools](https://docs.ollama.com/capabilities/tool-calling).

```json
[
  {"role":"user","content":"Check whether Calculator is open, and if it isn’t, open it."},
  {"role":"assistant","content":"","tool_calls":[{"id":"call_0","function":{"name":"is_app_running","arguments":{"app":"Calculator"}}}]},
  {"role":"tool","tool_name":"is_app_running","tool_call_id":"call_0","content":"{\"app\":\"Calculator\",\"running\":false}"}
]
```

The first request contains just the first row in a new session. Later requests for this turn include completed calls and results in order. Qwen can use them to choose more tools or return a final answer. Text generated alongside a call is part of the exchange. Nova displays the proposed steps for review and records the final text response after the tools finish. A claim in a reply cannot execute code. No separate model decides whether a reply is worth showing.

Up to five completed user and assistant exchanges from this session can precede the current turn. Prompts, final answers and observations use separate roles. Nova adds no system instructions, sample conversations, time, automatic memory dump or selection excerpt to your message. Ollama applies its own chat template and tokenizer. Exact preservation refers to the user content Nova delivers to the API. The model has a finite context window shared with tool definitions, replies and earlier turns. Nova sends `truncate: false`. If Ollama explicitly reports context overflow, Nova drops the oldest completed user and assistant pair from this inference and retries. This preserves recent clarifications when they fit. For example, if you say “remember the first one,” Qwen can still see the choices in its last reply even after an older, long exchange falls out of context. Nova can repeat this for each prior pair, up to five times. The original request and any calls and observations in progress remain together on every attempt. If that turn alone cannot fit, Nova reports an error. These retries never edit the journal or repeat a completed operation.

## From a proposal to a result

1. [Agent.begin and ask](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Agent.swift) record the user turn once and send it to the chosen model. Up to four more requests can wait while Nova works. The target app is captured at submission. A queued request picks up completed conversation context when it starts.
2. [Intent.action](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Intent.swift) accepts only known tool names with the required string arguments. It checks finite options, app names and drawing endpoints. Nova validates URLs and resolves [cursor references](https://github.com/culpen90/Nova/wiki/Nova-cursor) before the first step. Unknown tools, missing arguments, unexpected fields, malformed responses and incomplete batches stop the proposal. There is no fallback that runs the original words.
3. **Allow once** covers only the group shown in [the review card](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Transcript.swift). Any reviewed step holds the whole group. Checking the time, dismissing the overlay, hiding the cursor and stopping voice can run without a review. Other model tools, including checking an app, reading memories, drawing and scrolling, request review by default. A fresh group gets a fresh ID and a 90-second deadline. Canceling or timing out discards that proposal. The [Always Allow warning](https://github.com/culpen90/Nova/blob/main/Sources/Nova/AlwaysAllow.swift) requires acknowledgment and does not extend the timer.
4. [Desktop.run](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Desktop.swift) checks the unlocked session and the applicable permissions and target. Its running-app check resolves the bundle, reads its running state and returns a boolean without launching anything. A missing bundle is an error. For controls, the [Accessibility layer](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Accessibility.swift) still checks fields and verified targets. A position or an OCR result alone cannot authorize a click. No shell tool is available.
5. Results return to Qwen in call order. App launches can update the target for subsequent steps. A failed action ends the turn. Inspect the target before retrying because a timeout can follow a successful press. A proposed group matching the end of the completed sequence is rejected to limit repeated effects. A turn can execute up to five actions across all rounds. Review the receipts before continuing with another message.

## Privacy and troubleshooting

[Journal.record](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/History.swift) keeps up to 250 whole entries without the former 8,000-character cutoff. By default they persist unencrypted at `~/Library/Application Support/NovaAssistant/conversation.json`. Older truncated entries cannot be reconstructed. **Keep chat history** controls saved turns. **Clear conversation** stops work, removes turns and resets the session context. Relaunching also resets model context but can display the saved transcript. Use **Forget** to remove a saved memory independently. Remove any generated notes separately.

Qwen can request selected text, up to 5,000 characters, or explicitly saved facts. The read receipt omits the raw result. User messages, automatic action descriptions, responses and saved facts can still contain that information. A model reply can quote a selection. Audio stays in memory. Model downloads, browser actions and networked apps can access the internet. Use invented data when reproducing a problem.

| Symptom | Check and recover |
| --- | --- |
| No response or offline status | Run `ollama list`, open Ollama and choose **Reconnect**. Check the badge. Retry a harmless text question before retrying any action. |
| Voice missed the first words or stopped | Check the transcript, input device, permission, wake preference and duration. Restart capture after a device change or error. Type the whole request if the transcript remains inaccurate. |
| The proposal misses a condition | Cancel. Check the original message in chat and the tool arguments. Ask for a check first and make a separate decision after seeing the receipt. Never accept an incorrect plan just to get a response. |
| The context window is full | Shorten the combined task or increase Ollama’s context length if memory allows. Tool definitions and results also consume tokens. Clear conversation only if you intend to remove its history. |
| Qwen claims success without a receipt | Check the target directly. Text is a model response. A missing tool call cannot change the app. Stop before retrying anything with external effects. |
| A later action fails or repeats | Earlier effects remain. Review the activity log, current focus, target and permissions. Stop and inspect the app before asking again. |

## Verify and safely extend the implementation

From the repository root on an Apple silicon Mac, follow the [build requirements](https://github.com/culpen90/Nova#build-on-apple-silicon). Use a signed-in session. The default suite uses invented input and synthetic audio. The live suite also needs Ollama. The disposable control test briefly activates its fixture and needs Accessibility for the test runner. No test grants rights.

```sh
./Scripts/prepare.sh
swift test -j 4 --filter PromptTests
swift test -j 4 --filter SpeechTests
swift test -j 4
NOVA_LIVE=1 swift test -j 4
```

- [PromptTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/PromptTests.swift) captures the serialized HTTP body through [ModelFixture](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/ModelFixture.swift). It compares UTF-8 for long, multi-line, queued, command-like and simulated voice prompts. It verifies separate observations, ordered IDs, fresh consent, canceled callbacks and malformed batches. The connection test starts a probe while a turn is waiting and changes the available tag during review. Both chat calls must use the first tag. The overflow tests force an explicit rejection, then compare all remaining messages including the already completed memory write. Check the activity log for a single write receipt. To reproduce the review image, set `NOVA_RENDER` to an existing directory and run `swift test -j 4 --filter PromptTests/testReviewPresentationAndOrderedResults`. Remove the generated `nova-review.png` after inspection.
- [SpeechTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/SpeechTests.swift) checks short separated turns and one synthetic request longer than 30 seconds. [ModelTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/ModelTests.swift) exercises stereo conversion and, with live tests enabled, a real reply and a Calculator proposal without dispatch. These checks cannot establish recognition accuracy for a particular room or guarantee the model will follow every condition.
- [AlwaysAllowTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/AlwaysAllowTests.swift), [CursorTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/CursorTests.swift) and [ControlTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/ControlTests.swift) cover consent, expiration, target binding, a real read-only Finder status check and the disposable window. Inspect skipped cases separately.

To add a capability, define a tool and its validated fields together in Intent. Classify review, targets and visible labels on Action. Add an executor that checks live state and a result that communicates only what the model needs. Include invalid arguments, mixed batches and cancellation in tests. Keep role construction independent of user phrasing. To roll back, quit Nova and restore the previous bundle. Verify permissions after replacing it. A rollback cannot undo desktop actions.
