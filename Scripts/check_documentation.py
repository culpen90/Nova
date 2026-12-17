"""Check the documentation supplied by one proposed change to Nova.

Run from the repository root with the base and proposed Git revisions. Only
committed blobs participate, so local build products, untracked drafts and
the runner's checkout filters cannot supply evidence for a pull request.
This program never imports or runs a contributor's source files.

The thresholds catch missing or token edits. Only a reader can judge whether
a comment covers each changed decision and the wiki actually explains it.
See wiki/Documentation-standard.md for that part of the review.
"""

import ast
from collections import Counter
from pathlib import PurePosixPath
import re
import subprocess
import sys

# Keep these minimums visible in CONTRIBUTING.md and the wiki. A distinct word
# counts once if it occurs more often after the change. Reflowing a paragraph,
# moving it around a file or repeating a single word cannot meet a minimum.
CODE_MINIMUM = 15
WIKI_MINIMUM = 60
SLASH_COMMENTS = {".swift", ".c", ".h", ".m", ".mm", ".cc", ".cpp", ".hpp",
                  ".js", ".ts", ".jsx", ".tsx", ".rs", ".go", ".java", ".kt"}
HASH_COMMENTS = {".sh", ".bash", ".zsh", ".py", ".rb", ".yaml", ".yml"}


def git(*args):
    """Read Git's byte output and fail the check on any missing revision or object.

    Run commands directly with a separate argument for each value. In particular,
    a path in a proposed tree is never interpreted as a shell command or a ref.
    """
    return subprocess.check_output(["git", *args])


def tree(revision):
    """Map each tracked path to its mode and object ID without following links.

    Resolve the revision once to a tree. Git's NUL separator preserves spaces,
    tabs and line breaks in paths. Retain the mode so a symbolic link cannot
    masquerade as a page, and a mode-only change can be distinguished from edits.
    """
    oid = git("rev-parse", "--verify", "--end-of-options", revision + "^{tree}").strip()
    entries = {}
    for record in git("ls-tree", "-rz", oid).split(b"\0"):
        if record:
            metadata, path = record.split(b"\t", 1)
            mode, _, blob = metadata.split()
            entries[path.decode("utf-8", "surrogateescape")] = (mode, blob)
    return entries


def words(text):
    """Fold case and ignore punctuation, numbers and isolated single letters.

    Count occurrences before subtracting the two versions. A new explanation
    can reuse the project's vocabulary without needing sixty never-used terms.
    """
    return Counter(re.findall(r"[^\W\d_]{2,}", text.casefold()))


def wiki_words(text):
    """Extract visible prose from the Markdown forms used by Nova's wiki.

    Ignore hidden notes, fenced examples, headings and links' destinations.
    Readers need an explanation of the example as well as the example itself.
    Review the rendered page separately for relevance and unusual Markdown.
    """
    text = re.sub(r"<!--.*?(?:-->|\Z)", "", text, flags=re.S)
    text = re.sub(r"^ {0,3}(```|~~~).*?^ {0,3}\1.*?$", "", text, flags=re.M | re.S)
    text = re.sub(r"^\s*#.*$", "", text, flags=re.M)
    return words(re.sub(r"https?://\S+", "", text))


def comments(suffix, text):
    """Collect standalone documentation in Nova's source languages.

    Count full comment lines so a URL or a trailing flag on a statement cannot
    carry the file. In C and Swift, keep the interior of multiline comments
    even when the author omitted leading stars. This lightweight scanner
    cannot distinguish every comment-like string or nested language construct.
    """
    if suffix in SLASH_COMMENTS:
        blocks = re.findall(r"^[ \t]*(?://[^\n]*|/\*.*?\*/)", text, re.M | re.S)
    else:
        # Exclude the interpreter directive. Python's AST also identifies real
        # docstrings without counting test data or executing top-level code.
        blocks = re.findall(r"^[ \t]*#(?!!).*$", text, re.M)
        if suffix == ".py":
            for node in ast.walk(ast.parse(text)):
                if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
                    blocks.append(ast.get_docstring(node, clean=False) or "")
    return words("\n".join(blocks))


def check(base, proposed):
    """Return all documentation failures for the net change between two trees.

    Every submission has to improve the wiki, even when it deletes the last
    line of a file. Aggregate all pages before comparing them so a renamed
    page cannot serve as the update. Check each surviving code file separately
    to keep a well-documented helper from covering an undocumented caller.
    """
    before, after = tree(base), tree(proposed)
    errors = []
    old_wiki, new_wiki = Counter(), Counter()
    titles = set()
    if "wiki/Home.md" not in after:
        errors.append("Keep wiki/Home.md as the GitHub wiki landing page.")

    for path in sorted(before.keys() | after.keys()):
        old_mode, old = before.get(path, (None, None))
        mode, new = after.get(path, (None, None))
        if old == new and not path.startswith("wiki/"):
            continue

        # The publisher takes the entire wiki tree. Validate every entry in it
        # and reject duplicate page names even on case-sensitive Linux runners.
        if path.startswith("wiki/"):
            if new:
                if (mode != b"100644" or path.lower() in titles
                        or not re.fullmatch(r"wiki/[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*\.md", path)):
                    errors.append(f"{path!r}: use a unique, regular wiki/Page-name.md file.")
                    continue
                titles.add(path.lower())
            if old == new:
                continue
            if old:
                old_wiki.update(wiki_words(git("cat-file", "blob", old).decode()))
            if new:
                new_wiki.update(wiki_words(git("cat-file", "blob", new).decode()))
            continue

        # Deleted files have no surviving location for comments. Their callers,
        # replacements and wiki migration guidance still need documentation.
        if not new:
            continue
        suffix = PurePosixPath(path).suffix.lower()
        if suffix not in SLASH_COMMENTS | HASH_COMMENTS:
            if not (mode == b"100755" and git("cat-file", "blob", new).startswith(b"#!")):
                continue
        if mode not in (b"100644", b"100755"):
            errors.append(f"{path!r}: document the implementation in a regular source file.")
            continue
        previous = git("cat-file", "blob", old).decode() if old_mode in (b"100644", b"100755") else ""
        current = git("cat-file", "blob", new).decode()
        added = len(comments(suffix, current) - comments(suffix, previous))
        if added < CODE_MINIMUM:
            errors.append(f"{path!r}: {added}/{CODE_MINIMUM} distinct additional comment words. "
                          "Explain the changed contract, decisions and failure cases in this file.")

    added = len(new_wiki - old_wiki)
    if added < WIKI_MINIMUM:
        errors.append(f"wiki/: {added}/{WIKI_MINIMUM} distinct additional prose words. "
                      "Document the change, examples, verification and recovery in a wiki page.")
    return errors


if __name__ == "__main__":
    # An unreadable file or a partial checkout is a failed check. A successful
    # exit only indicates that Git contained enough documentation to review.
    if len(sys.argv) != 3:
        sys.exit("Usage: python3 Scripts/check_documentation.py BASE PROPOSED")
    problems = check(*sys.argv[1:])
    if problems:
        sys.exit("\n".join(problems + ["Read CONTRIBUTING.md and wiki/Documentation-standard.md."]))
    print("Documentation minimums passed. Review accuracy and completeness before merging.")
