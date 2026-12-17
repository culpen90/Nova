# Documentation checks and wiki publication

Every pull request into `main` must pass **Code and wiki documentation**, including changes by the owner, maintainers, previous contributors, and bots. There is no bypass list. A second person is not required to approve the sole maintainer's work. Whoever merges must still check the [full documentation standard](https://github.com/culpen90/Nova/wiki/Documentation-standard) against each change. A program cannot establish whether an explanation is true, complete, or written by the right contributor.

## Prepare a contribution

1. Create a branch from the current `main`. If you work in a fork, use your upstream Nova remote when comparing with `main`. The examples assume `origin` points to [culpen90/Nova](https://github.com/culpen90/Nova).
2. Write the in-code documentation next to the changed behavior. For a concrete example, compare [the tool validation contract](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Intent.swift) with [the walkthrough](https://github.com/culpen90/Nova/wiki/Parsing-literal-text).
3. Edit one or more files in [`wiki/`](https://github.com/culpen90/Nova/tree/main/wiki) on the same branch. Use ordinary, non-executable UTF-8 Markdown files directly inside that directory. Use ASCII letters and digits with single hyphens between words, for example `wiki/Voice-input.md`. Keep `wiki/Home.md`. Choose a unique name even when ignoring case. Link new pages from a relevant existing page.
4. Commit the code and the page changes. One PR can contain several commits. Later revisions must keep both explanations accurate. Avoid editing the wiki directly on github.com because a separate edit can conflict with publication.

Use Git and Python 3.9 or later from the root of the working copy. These checks read committed Git objects and leave your files untouched.

```sh
git fetch origin main
git status --short
git merge-base --is-ancestor origin/main HEAD
python3 Scripts/check_documentation.py origin/main HEAD
git diff --check origin/main...HEAD
```

Inspect any paths printed by `git status`. Uncommitted changes will be missing from the comparison. The ancestry command returns zero when your branch includes the fetched base. If it fails, incorporate the latest upstream changes and resolve conflicts before comparing again. The checker compares two complete trees. In CI, GitHub supplies a simulated merge and its first parent, which isolates the proposal from unrelated changes already on the target branch.

A successful run prints `Documentation minimums passed` followed by a reminder to review the content. Whitespace checks normally print nothing. Include results and the documented paths in the PR, alongside the applicable [Nova test commands](https://github.com/culpen90/Nova/blob/main/AGENTS.md). A first-time fork contributor may need a maintainer to allow the read-only workflow to run.

## Understand the automated minimums

[The checker](https://github.com/culpen90/Nova/blob/main/Scripts/check_documentation.py) reads the old and new text, folds case, and counts sequences of two or more letters. For each word, it compares the new occurrence count with the old one. A word contributes one point if its count increased, regardless of how many times it was repeated. A word already present in the file can count if you use it in a new explanation. Rewrapping a paragraph or changing capitalization alone adds nothing.

| Surface | Minimum increase | Where to write |
| --- | --- | --- |
| Each added or edited code file | 15 distinct additional words per file | Standalone `///`, `//`, or block comments for Swift, C, headers, and similar languages. Use standalone `#` comments in shell scripts and workflows. Python docstrings count too. |
| Wiki across the whole PR | 60 distinct additional words | Visible prose in the tracked page bodies. Write a walkthrough around examples. Headings, ordinary fenced code blocks, HTML comments, and URLs do not supply that explanation. |

For example, a Swift change and a test change with 40 comment words in the Swift file and none in the test still fail. Document what the test protects, how its fixture isolates the behavior, and what a failed assertion means. Deleting an entire source file leaves nothing in that file to annotate. Explain the removal, callers, and migration on the wiki. README and credit edits still need a wiki change. A wiki-only contribution can pass by itself.

The file extensions recognized by the checker are listed in `SLASH_COMMENTS` and `HASH_COMMENTS`. It also inspects executable scripts with a shebang. Its lightweight text matching can miss unusual syntax or mistake a marker in a string for a comment. Document **all** code, including languages it does not yet recognize. When introducing a language, extend the check and its tests. No amount of repeated text, unrelated prose, or copied boilerplate satisfies the human standard.

## Diagnose a failed check

| What you see | Likely cause and next step |
| --- | --- |
| `wiki/: 0/60` | A page was left uncommitted, only moved, only reformatted, edited directly online, or filled with examples without prose. Inspect `git diff origin/main...HEAD -- wiki`. Put the explanation in the same PR. |
| A path followed by `0/15` | The file changed without an increase in recognized comments. Put the contract above the declaration and the rationale beside the affected branch. A trailing comment after executable code does not count. |
| A page name or mode error | Check `git ls-files --stage wiki`. Use mode `100644`, a unique title, and a plain file. Move nested pages to the top level, fix links, and remove any symbolic link from the proposed pages. |
| Missing Git object, unreadable text, or syntax error | Fetch both revisions and confirm the affected file is valid UTF-8. Python docstrings require syntactically valid Python. Check that the interpreter supports the syntax in both revisions. |
| Green check but an outdated explanation | Stop the merge. Correct both surfaces and verify the affected examples. A count has no understanding of ownership, safety, or user intent. |

When changing the checker or publisher, run the following regression suite. It creates private temporary repositories, restricts Git transport to local files, and cleans them up after each test. It exercises failures as well as success, including direct wiki edits and repeat publication. It requires Bash and Git in addition to Python. No live wiki token is needed.

```sh
python3 -B -m unittest discover -s Tests/Documentation -v
```

## What happens after merge

[Documentation review](https://github.com/culpen90/Nova/blob/main/.github/workflows/documentation.yml) runs with read access. It uses the base branch's checker once installed. A proposed change to the checker must meet the existing rule too. Verify workflow changes carefully before merging because they control how future checks run.

[Publish Nova wiki](https://github.com/culpen90/Nova/actions/workflows/publish-wiki.yml) has a separate write token for publication from `main`. It reads the current main branch when the job starts, so a queued publication includes changes from earlier merges. It never needs a personal access token from a contributor. [The publishing script](https://github.com/culpen90/Nova/blob/main/Scripts/publish-wiki.sh) uses the exact `wiki/` Git tree as the root of a new commit in Nova's separate wiki repository. Its parent is the previous wiki commit. A link and a `Nova-Source` trailer identify the merged source revision. The PR and source commits preserve individual contributions.

After merging, open the workflow run and the [live wiki](https://github.com/culpen90/Nova/wiki). Check the affected text, examples, and navigation. To compare all page bytes and paths, run these read-only comparisons from your local Nova clone. The fetch commands update Git's local references and do not change your working files.

```sh
git fetch origin main
git fetch --no-tags https://github.com/culpen90/Nova.wiki.git refs/heads/master
git diff --exit-code origin/main:wiki 'FETCH_HEAD^{tree}'
git show -s --format=%B FETCH_HEAD
```

A matching snapshot gives an empty diff and exit status zero. Run the final two commands before fetching anything else because the next fetch can overwrite `FETCH_HEAD`. The first publication replaces the original welcome page while preserving its history. Subsequent runs verify the last source revision and its page tree before updating the wiki. Repeating an already successful publish leaves history unchanged.

## Recover a stopped publication

A successful merge and a successful publication are separate events. The contribution remains incomplete until the reviewed text is visible on the wiki.

- **Network or permission failure.** Inspect the failed step. Check that the wiki is enabled, the job ran from `main`, and the publishing job has `contents: write`. Resolve the cause, then rerun [Publish Nova wiki](https://github.com/culpen90/Nova/actions/workflows/publish-wiki.yml) on `main`. Leave the PR checker read-only.
- **Wiki history diverged.** Stop and inspect the diff above. Save the current wiki commit ID with `git rev-parse FETCH_HEAD`. Preserve every independent edit. Incorporate the intended content into the tracked pages in a normal documented PR. If the two sides still differ after review, a maintainer must reconcile the live pages to the agreed version in a regular wiki commit, preserving the previous parent. Check the diff again before retrying. An exact match allows the publisher to record a fresh source reference without replacing page text.
- **Another update won the race.** A normal push rejects a moved wiki branch. Fetch both sides again and inspect the newer history. If the changes are already present, verify them. Otherwise follow the divergence procedure. Never force-push over an independent edit.
- **An error made it into the published page.** Correct the tracked source in another PR with a detailed explanation and verification. Check the new publication. Editing only the live page leaves the next contributor with stale source.
