# Parsing literal text

Suppose you want Nova to insert the words “open Safari and then click Send” into a draft. The words describe two actions, but the request is to **type one message**. A parser that splits on “and then” before recognizing dictation could turn the last words of the draft into a click. The same problem occurs when someone creates a note or asks Nova to remember a phrase.

This walkthrough documents existing behavior. The documentation requirement did not change how Nova interprets commands, its permissions, or its approval settings. You can verify the examples with the parser tests below without sending text, opening a browser, or granting Accessibility access.

## Expected plans

The left column is the complete string passed to `Intent.parse(_:)`. The right column shows what the explicit parser returns before the agent considers review, a model suggestion, or execution.

| Request | Expected result and reason |
| --- | --- |
| `type open Safari and then click Send` | One `.type` action with value `open Safari and then click Send`. The phrase “click Send” remains text. |
| `Make a note saying open up chrome then go to github` | One `.note` action containing `open up chrome then go to github`. No navigation action appears in the plan. |
| `Remember that open up chrome then go to github` | One `.remember` action containing the same phrase. Parsing alone writes nothing to the journal. |
| `Open Notes then type “Wait then go to GitHub”` | Two actions in order, `.app("Notes")` followed by `.type("Wait then go to GitHub")` in shorthand. The quotation marks protect the internal separator and are removed from the payload. |
| `open Notes and then type foo and press return` | `nil`. After splitting the sequence, the parser finds a literal before the final step. It cannot tell whether “press return” belongs in the text. It discards the whole explicit plan, including the opening step. |
| `Open Chrome then go to GitHub then press Tab` | Three distinct actions, opening Chrome, navigating to `github.com`, and sending Tab. None of the three starts a literal payload. |

If the intended message includes a command-like phrase in a sequence, put the dictation last and quote the complete message. If a separate action should follow dictation, submit it as a new request after checking the inserted text. Use ordinary sample data and an unsent draft. An editable field in a real app can have side effects.

## Follow the decision through the source

1. [Intent.swift](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Intent.swift) removes an optional wake phrase and leading courtesies. Voice mode with a required wake name has its own earlier check in `voiceInput(_:requireName:)`. The parser also accepts typed requests, so parsing alone cannot establish that a speaker used the wake name.
2. `parse(_:)` declines empty input and certain negative or conditional prefixes. It tries `literal(_:)` on the whole remaining input before looking for separators. A match returns a single action immediately. Putting the step limit or boundary scan ahead of this decision could turn a long message into multiple actions.
3. For a sequence, `stepTokens` matches a whole quoted span or a separator introducing a recognized step verb. Only a separator populates capture group 1. The loop leaves its starting index alone for a quoted match so that the final slice still contains the quotes. Swift converts each matched range against the original string because regular expression offsets use UTF-16 and may differ from a character count.
4. The parser permits at most five parts. It rejects a literal in a non-final part of a split sequence and rejects any step it cannot parse. The local array of already recognized actions never escapes on those failures. Matching outer quotes are removed from a literal payload before it becomes an action value.
5. [Agent.begin](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Agent.swift) examines the plan as a whole. If one step requires review, the entire plan goes through `reviewOrRun`. A `nil` result means only that the explicit parser declined the request. The agent can still consider a checked Qwen suggestion for eligible input or return a conversational response. Never treat this parser return value as a promise that the entire assistant is idle.

## What a valid plan permits

Typing normally requires approval. With Always Allow enabled, the review card can be skipped. The execution path still needs a valid target, macOS authorization, and an appropriate field. [Desktop.swift](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Desktop.swift) resolves the app and checks the action. [Accessibility.swift](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Accessibility.swift) checks the focused element and rejects secure fields before setting selected text. Replacing an existing selection can overwrite text.

Rejecting an ambiguous plan during parsing is different from canceling work after execution begins. Earlier completed steps can remain in effect if a later action fails. Cancel an unexpected review before allowing any steps. If necessary, press Control–Option–Period to stop pending work, inspect the target app, and undo any completed change there if the app supports it.

## Reproduce without desktop control

Use the [Apple silicon build prerequisites](https://github.com/culpen90/Nova#build-on-apple-silicon). On a fresh checkout run `./Scripts/prepare.sh` from the repository root to build the speech libraries the package links. These focused tests do not need a running Ollama server.

```sh
swift test -j 4 --filter 'IntentTests/(testNavigationInsideLiteralText|testSafetyAndDataBoundaries|testBrowserThenWebsite)'
```

Expect three passing XCTest cases and zero failures. In [IntentTests.swift](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/IntentTests.swift), `testNavigationInsideLiteralText` compares action arrays and complete payloads. `testSafetyAndDataBoundaries` checks the ambiguous sequence, leading dictation, and approval classifications. `testBrowserThenWebsite` checks ordinary navigation and the exact plan-size boundary of five accepted steps and six rejected steps.

| Symptom | What to examine | How to confirm recovery |
| --- | --- | --- |
| A message unexpectedly produces more than one action | Check the order of the leading literal match and the separator scan. Verify the text includes a supported dictation, note, or memory prefix. | Re-run the literal test. Compare the entire payload, including the words after “then”. |
| A quoted sequence fails or loses a character | Check matching quote characters, capture group 1, and range conversion. A missing closing quote cannot protect the intended span. | Repeat the quoted example and add a regression case for the exact boundary that failed. |
| A valid typing plan reaches an error | Inspect the selected app, Accessibility setting, and focused field. Leave password fields and restricted apps alone. | Test in a disposable, ordinary editable field with harmless text and reviews enabled. Remove the sample afterward. |
| The test command reports no matches | Check the working directory, test names, and shell quoting. A build alone does not demonstrate these assertions. | Confirm that all three named XCTest cases ran. A separate Swift Testing footer can report zero tests because these cases use XCTest. |

Return to [the documentation standard](https://github.com/culpen90/Nova/wiki/Documentation-standard) to see how to provide the same depth for another change.
