# Parsing literal text

Suppose you want Nova to type “open Safari and then click Send” in a draft. Your intended action is **one insertion**. The entire instruction reaches Qwen before Nova decides what to run. A language model can misinterpret quoted text. Check the **proposed actions** before you approve.

Earlier builds tried to recognize leading dictation and split other commands on local separators. That grammar could intercept a conditional request or strip a qualification. Nova has removed `Intent.parse`, the second command suggestion prompt and the reply classifier. Examples from the old grammar describe historical behavior only. There are no special quotation or separator rules to memorize.

## Check a request safely

Use a [current build and local Ollama](https://github.com/culpen90/Nova/wiki/Natural-requests) with **Always Allow** off. Use a disposable unsent draft in an ordinary text editor. Avoid real credentials or message windows.

1. Type or say **“Please insert the exact words ‘open Safari and then click Send’ as plain text. Leave the draft unsent.”** Check the entire transcript, including the last sentence.
2. Look for exactly one proposed insertion containing the intended words and the correct target app. If the review lists an app launch, a button press, a missing suffix or a second action, choose **Cancel**. You can verify the review without granting Accessibility or running anything.
3. To test the actual insertion, use an unlocked Mac with Accessibility enabled for Nova. Focus an empty disposable field before submitting. Approve only the intended insertion. Replacing a selection can overwrite text. Check the result in the target and discard the draft afterward.
4. If Qwen asks a question, answer in the same conversation. A text answer alone cannot type anything. Press **Control–Option–Period** to cancel pending work. Completed actions can remain in effect.

## What Nova validates

[Qwen.Message.user](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Qwen.swift) carries the full request, even when it contains “and then”, line breaks or apparent tool syntax. Only structured calls in a complete assistant response enter [Intent.action(for:)](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Intent.swift). The following examples describe **model output**. Typing the JSON into the conversation cannot directly invoke a tool.

| Returned function and arguments | Result of validation |
| --- | --- |
| `type_text` with `{"text":"open Safari and then click Send"}` | One typing action. No splitting or second interpretation occurs. |
| `create_note` with `{"text":"Wait then go to GitHub"}` | One note with the exact returned content. A note creates a local file if allowed. |
| `remember` with `{"text":"Type hello\nthen press return"}` | One saved fact containing the line break if allowed. Text over 300 characters fails validation. |
| `press_key` with `{"key":"Tab"}` | One supported key, normalized to `tab`. Only fixed choices need canonical case. |
| `click` with `{"x":"42","y":"10"}` | Rejected. A click takes a button label. A screen coordinate cannot grant permission. |
| `draw_line` with `{"start":"top → left","end":"right"}` | Rejected. The arrow is reserved for separating the two internal endpoints. |
| Plain assistant text that says “click Send” | Displayed as a reply. No tool is called. |

[Agent.ask](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Agent.swift) validates every call in the current group before it offers review. An unsupported suffix rejects the group, including any otherwise valid prefix. A group of two independently valid calls can still be **wrong for the request**. The model can change a literal, omit a word or propose two tools when you meant one. Confirm the values shown in [ReviewSteps](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Transcript.swift). Always Allow skips that human check.

[Desktop.run](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Desktop.swift) verifies the target and [AX.type](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Accessibility.swift) checks the focused field. Locked sessions, disallowed applications and secure or non-editable fields can stop insertion. Leave protected controls alone. A later failure cannot undo an earlier approved step.

## Reproduce without desktop control

Follow the [build prerequisites](https://github.com/culpen90/Nova#build-on-apple-silicon) and run `./Scripts/prepare.sh` on a fresh checkout. From the repository root run the following without an Ollama server or microphone.

```sh
swift test -j 4 --filter 'IntentTests/(testNavigationInsideLiteralText|testSafetyAndDataBoundaries|testToolCatalogMatchesValidator)'
swift test -j 4 --filter 'PromptTests/(testTypedAndSpokenPromptsReachChatVerbatim|testMalformedBatchesCannotPartiallyExecute)'
```

Expect three passing XCTest cases in the first command and two in the second. [IntentTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/IntentTests.swift) compares whole action values and invalid fields. [PromptTests](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/PromptTests.swift) verifies the outgoing bytes and a rejected batch with automatic approval enabled in temporary settings. If a value changes before the HTTP boundary, inspect submission and serialization. If the user message is intact but the proposed literal differs, inspect the model output. If the review is accurate but insertion fails, check the app, permission and focus. Add a test at the failing boundary before changing validation.

See [the full request walkthrough](https://github.com/culpen90/Nova/wiki/Natural-requests) for multi-step decisions, cancellation, limits and recovery.
