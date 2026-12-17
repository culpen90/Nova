# Contributing to Nova

**Effective December 17, 2026, every contributor must document their work as thoroughly as possible in the code they change and on the [Nova GitHub wiki](https://github.com/culpen90/Nova/wiki).** Both are required. There is no upper length limit. Give readers enough detail to understand, reproduce, troubleshoot, and safely change the behavior without having to ask the author.

This applies equally to first-time and returning contributors, past authors, maintainers, the owner, bots, and people using coding assistants. Neither prior work nor repository permissions confer an exemption. It covers every contribution submitted or merged from now on, including work started earlier. Previously merged work stays in history. Bring the parts you touch up to this standard.

## What to include in every pull request

1. **Document the implementation where it lives.** Explain every new or changed declaration, behavior, and non-obvious decision, including private helpers, tests, scripts, and workflows. Describe the problem, design rationale, assumptions, inputs and units, outputs, invariants, state and data flow, ownership, concurrency, side effects, failure paths, recovery, and verification wherever applicable. Place the contract above the declaration and reasoning beside the decision. Update stale explanations in the same change.
2. **Write an equally detailed wiki contribution.** Create or improve a relevant Markdown page in [`wiki/`](wiki/) in the same PR. Explain who is affected, what changed and why, prerequisites, exact steps, expected results, internals, limitations, risks, troubleshooting, and how to verify success and failure. Link the relevant code and tests. Connect a new page to [Home](wiki/Home.md) or a related page. GitHub publishes the reviewed pages after merge. Fork contributors use the same process and need no separate wiki access.
3. **Show your work.** In the PR, identify each contributor's documented files, symbols, wiki pages, and sections. Everyone who contributes must help write the corresponding documentation. Report tests and results, skipped checks and reasons, linked issues, screenshots for visible changes, and any changes to permissions or action approvals. Recheck the explanations after each revision.

A contribution is the complete change proposed in a PR. You can refine it over several commits. A single wiki edit cannot cover unrelated work or future PRs. Every part of a multi-part change needs its own explanation.

| Change | What to document |
| --- | --- |
| One-line fix, refactor, or dependency change | Explain the triggering case, the decision in the affected code, how to detect a regression, and what stays compatible. Update the wiki even when the interface stays the same. |
| Tests, scripts, or CI | Document setup, inputs, isolation, expected results, failure diagnostics, cleanup, and any privileges. Give a reproducible wiki walkthrough. |
| Removal or rename | Explain the reason and migration path on the wiki. Update surviving callers, replacements, comments, examples, and links. |
| Docs, credits, assets, or data only | Document the affected material in its natural location and expand the relevant wiki guidance. If there is no code to annotate, say so in the PR. Leave unrelated source alone. |
| Wiki only | The substantive page edit is itself the wiki contribution. Check its instructions, examples, links, and discoverability. |

## Before merge

Read the [full standard](wiki/Documentation-standard.md), the [worked tool validation example](wiki/Parsing-literal-text.md), and the [build and test guidelines](AGENTS.md). Use a pull request targeting `main`. Direct updates to `main` cannot substitute for a reviewed contribution.

From the repository root on an up-to-date branch, commit your changes and run the following with Git and Python 3.9 or later. In a fork, substitute the upstream remote for `origin`.

```sh
git fetch origin main
python3 Scripts/check_documentation.py origin/main HEAD
git diff --check origin/main...HEAD
swift test -j 4
```

The **Code and wiki documentation** check requires at least **15 distinct additional comment words in each changed code file** and **60 distinct additional prose words across the wiki**. These are automated minimums only. A passing count cannot establish accuracy or completeness. See [how the check counts and publishes](wiki/Documentation-checks.md).

**Do not merge** if a reader would still have to guess how a changed path works, why a guard exists, what a failure looks like, or how to verify the result. Reject padding, copied boilerplate, stale comments, placeholders, and unrelated page edits. Use headings, examples, and cross-links to make long explanations easy to navigate. After merge, confirm that [Publish Nova wiki](https://github.com/culpen90/Nova/actions/workflows/publish-wiki.yml) succeeded and inspect the live page.
