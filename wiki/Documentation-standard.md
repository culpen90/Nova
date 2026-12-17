# Documentation standard

**Every contributor must explain every contribution in as much useful detail as possible.** This applies to people who wrote Nova before December 17, 2026, just as it applies to someone opening a first pull request today. It covers the owner, maintainers, coauthors, automated changes, and previously started work awaiting merge. No one needs to rewrite an old release simply because they contributed to it. When you change an existing path, bring its documentation up to date with the new behavior.

Write for two readers. The person editing a method needs to know which guarantees would break if they changed a line. The person reading the wiki needs to be able to use, verify, and troubleshoot the feature without reconstructing the implementation from a diff. Give both readers the full explanation they need. There is no maximum length.

## At the point where the decision is made

Put a contract directly above every new or changed type, method, function, property, and interface, including private helpers. Use Swift documentation comments such as `///`, C header comments such as `/** … */`, and the language's native comments or docstrings in tooling. Place explanations of decisions next to the relevant branch, calculation, cleanup, or state transition. If several lines implement one invariant, describe that invariant once where it governs the group.

| Question a maintainer will ask | What the source must tell them |
| --- | --- |
| Why does this exist? | Name the user need, the caller, the previous failure or constraint, and the reason for this design. Include a counterexample that breaks a tempting simplification. |
| What can I pass in? | Describe parameter meanings, defaults, valid ranges, units, normalization, empty values, ordering, and any permission or thread assumptions. Explain which layer checks each precondition. |
| What can come back? | List result variants, errors, sentinel values, and the difference between an empty result, cancellation, partial success, and a genuine failure. State what callers must do next. |
| What can change? | Trace mutable state, events, persistence, I/O, user-visible effects, data leaving the device, and which operations are irreversible. State what must stay unchanged on failure. |
| Who owns the work? | Identify the actor or queue, lifetimes of callbacks and buffers, responsibility for release, cancellation boundaries, timeouts, and how stale operations are prevented from acting. |
| What keeps it safe? | Explain each relevant trust boundary and guard, what is rechecked, when it can fail, and which dangerous outcome it prevents. Link the test that would catch its removal. |
| How do I know it works? | Give concrete input, expected output or state, a boundary case, and the shortest reliable way to reproduce the failure. Explain limits, trade-offs, and conditions a test double cannot cover. |

For example, “validate the command” leaves the most important question unanswered. [Intent.action(for:)](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Intent.swift) explains which tool arguments must stay literal, why an unknown window mode is rejected and how a hidden endpoint delimiter could change a drawing. The [worked example](https://github.com/culpen90/Nova/wiki/Parsing-literal-text) follows a request containing “click Send” and tests the distinction between text and actions.

## Apply the standard to Nova's different layers

- **Desktop actions.** Trace a request from the full model message through tool validation, review and execution. State how `Action.review` and `targetsApp` classify it, which application receives it, what happens if focus moves, and what a rejected operation leaves behind. Explain Always Allow separately from macOS permissions. Preserve screen-lock, focus, and secure-field checks. OCR may guide pointing only and must never authorize a click.
- **Speech and native code.** State the audio format, units, frame size, queue, buffer ownership, and failure signals on both sides of the Swift/C boundary. For example, [nova_detect](https://github.com/culpen90/Nova/blob/main/Sources/LocalSpeech/LocalSpeech.c) consumes 512 samples. At 16 kHz that is 32 ms. A negative result means detection failed. [SpeechStream.accept](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Speech.swift) treats that differently from a frame of silence. Explain how to release results even on error.
- **Interfaces and settings.** Name the control, initial state, keyboard path, persistence across launch, accessibility behavior, and cancellation path. Document how to reverse a setting and any effects that reversal cannot undo.
- **Tests and fixtures.** Explain the regression, initial conditions, what is real and what is simulated, the assertion that detects the bug, timing assumptions, cleanup, and skip conditions. A passing mock cannot establish that a real app granted Accessibility access.
- **Scripts and workflows.** Identify the trigger, required tools, working directory, inputs, privileges, downloads, created or overwritten paths, exit conditions, retry behavior, and recovery if interrupted. Explain why each write permission is required and how untrusted data stays separate from executable instructions.

## On the GitHub wiki

Edit [the tracked pages](https://github.com/culpen90/Nova/tree/main/wiki) in the same pull request. Start with the page a reader would already visit. Create a separate page if the topic deserves its own walkthrough. Add a descriptive link from Home or the relevant topic, and update incoming links when moving a page. Use full GitHub links for code, tests, and other wiki pages so the destination works from both repositories.

A thorough page answers the following questions in an order that fits the subject.

1. **Who needs this, and what changed?** Describe the original problem in the reader's terms, the new behavior, compatibility with earlier versions, and any migration step. Make it clear when a change affects development only.
2. **How do I try it safely?** Give exact prerequisites, permissions, settings, commands, paths, and sample input. Tell readers what they will see after each significant step and when to stop. Use invented data and a disposable target for examples with side effects.
3. **Why does it behave that way?** Walk through the data and control flow. Link directly to the relevant files, name the symbols and tests, and explain the alternatives considered, constraints, and remaining limitations.
4. **What can go wrong?** Cover ordinary mistakes, missing access, invalid input, edge cases, interruption, and partial effects. Connect each symptom to a diagnostic check, a safe recovery step, and a way to confirm recovery.
5. **How do I verify the change?** Give reproducible commands and expected results for success, failure, and a boundary condition. Distinguish tests actually run from checks that need a different machine, model, permission, or input device. Include cleanup and rollback steps where relevant.

A documentation-only contribution can explain why an instruction was misleading, which release or environment it applies to, how to recognize the original error, and how to confirm the corrected step. For a removal, explain which path disappeared, where users should go instead, and whether existing data needs migration. For a credits change, describe the contribution accurately, link the relevant work, and explain how to verify attribution without exposing private contact details.

## Review before accepting the contribution

Read the diff by behavior, including failure paths. For each change, locate its in-code explanation and the corresponding wiki passage. For a joint contribution, each author identifies the parts they documented in the PR. If there is no surviving code to annotate, identify why and check the documentation where the material actually lives. The wiki requirement remains.

Follow the instructions from a clean starting state. Check each link, example, expected result, and failure description against the implementation. Ask what would happen if a guard were removed or an assumption stopped holding. If the answer depends on the author's private knowledge, request a more complete explanation. Apply the same test to your own work before merging.

A checked box, a word count, a summary in the PR, or a link to an unchanged page is insufficient. Reject filler, stale or contradictory text, copied explanations for unrelated code, and instructions that expose secrets, private transcripts, screen contents, or personal data. The [automated checks](https://github.com/culpen90/Nova/wiki/Documentation-checks) catch only part of this work.
