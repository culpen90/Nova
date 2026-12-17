# Nova

Nova is a local macOS assistant. It accepts typed and spoken requests, can answer in a floating card, and can control supported apps. Start with the [installation guide](https://github.com/culpen90/Nova#install-on-mac) and [sample requests](https://github.com/culpen90/Nova#try-it). Before allowing actions, read [what approval covers](https://github.com/culpen90/Nova#action-approvals).

## Understand a command

[Nova’s cursor](https://github.com/culpen90/Nova/wiki/Nova-cursor) shows how to move Nova’s pointer independently of yours, use it to hover, click and scroll in a supported app, and verify where input actually went.

[Parsing literal text](https://github.com/culpen90/Nova/wiki/Parsing-literal-text) follows a request from its original words to the list of actions Nova can review. It explains why a message containing “click Send” can be safe to parse as text, when a sequence becomes ambiguous, and how to check the rule without typing into another app.

## Contribute to Nova

**From December 17, 2026, everyone must contribute detailed documentation with every change.** This includes returning contributors, maintainers, the owner, and automated contributions. Document every changed implementation in the source itself and explain the same work here on the wiki in as much detail as possible. Even a small correction, test, removal, or documentation-only pull request must improve the wiki.

1. Read [Contributing to Nova](https://github.com/culpen90/Nova/blob/main/CONTRIBUTING.md) for the required steps, then [the documentation standard](https://github.com/culpen90/Nova/wiki/Documentation-standard) for what to write and how to review it.
2. Edit [the wiki source](https://github.com/culpen90/Nova/tree/main/wiki) on your branch alongside your changes. Forks work the same way. Direct edits in the wiki browser bypass review and can stop publication.
3. Use [Documentation checks](https://github.com/culpen90/Nova/wiki/Documentation-checks) to run the check locally, understand a failure, or recover an interrupted publication. After merge, open the affected page here and verify the published result against the reviewed change.
