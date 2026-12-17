"""Exercise the contributor check and the publishing script with real Git trees.

Run with python3 -B -m unittest discover -s Tests/Documentation -v. Each test
owns its repository and home directory. File-only Git transport prevents even a
misconfigured publisher test from pushing a fixture to Nova's public wiki.
"""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[2] / "Scripts"

# Use a realistic explanation with enough varied vocabulary to pass the
# automated floor. Tests that need a failure remove evidence from one surface
# at a time so a broken check cannot hide behind a different failed condition.
PAGE = """
A dictated message can name an action without asking Nova to perform it.
For instance, type “Open Safari and then click Send” in the parser test and
inspect the resulting plan. A single typing action must retain those words
in their original order. An independent click could send a private draft.
If the assertion fails, check that literal recognition runs before splitting
the request into steps. Run the navigation and safety cases together to verify
that quoting preserves text inside longer sequences. Use the parser directly
to investigate failures without granting Accessibility or opening a browser.
"""
COMMENT = """Keep the entire message in one action because splitting on command
words inside dictation could turn part of the user's draft into a desktop click."""


class DocumentationTests(unittest.TestCase):
    def setUp(self):
        """Create a small base commit with code and an existing wiki page.

        Do not inherit a developer's author identity, hooks, credential helpers,
        remote rewrites or local Git directory. Production scripts still see the
        same repository layout and Git executables as in the contributor check.
        """
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.env = dict(PATH=os.environ["PATH"], HOME=str(self.root),
                        GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
                        GIT_ALLOW_PROTOCOL="file", GIT_TERMINAL_PROMPT="0")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", "Documentation tests")
        self.git("config", "user.email", "test@example.invalid")
        self.put("wiki/Home.md", "# Nova\n")
        self.put("Sources/Intent.swift", "let limit = 5\n")
        self.base = self.commit()

    def command(self, *args, success=True):
        """Run a black-box command and include its diagnostics in assertion failures.

        Negative tests must fail with the expected message as well as a nonzero
        exit. A missing executable or unrelated Git error must never count as a
        correctly rejected pull request.
        """
        result = subprocess.run(args, cwd=self.root, env=self.env, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(result.returncode == 0, success, result.stdout)
        return result.stdout.strip()

    def git(self, *args):
        """Return Git's output from the disposable repository, failing on any error."""
        return self.command("git", *args)

    def put(self, path, text):
        """Replace a fixture file, creating its parent directories on first use."""
        file = self.root / path
        file.parent.mkdir(exist_ok=True, parents=True)
        file.write_text(text, encoding="utf-8")

    def commit(self):
        """Stage only fixture changes and return a stable revision for comparison."""
        self.git("add", "--all")
        self.git("commit", "-qm", "Update fixture")
        return self.git("rev-parse", "HEAD")

    def check(self, success=True):
        """Validate the full proposal against its original parent across fixups."""
        return self.command(sys.executable, "-I", SCRIPTS / "check_documentation.py",
                            self.base, self.commit(), success=success)

    def test_readme_only_still_requires_a_wiki_update(self):
        """A returning author and a first-time author see the same diff rules."""
        self.put("README.md", PAGE)
        self.assertIn("wiki/: 0/60", self.check(False))
        self.put("wiki/Parsing.md", PAGE)
        self.check()

    def test_each_changed_file_needs_its_own_explanation(self):
        """A documented C header cannot cover a Swift file or a short script comment."""
        self.put("wiki/Home.md", PAGE)
        self.put("Sources/Intent.swift", "let limit = 4\n")
        self.put("Sources/Parser.h", "/* " + COMMENT + " */\nint parse(void);\n")
        self.put("Scripts/check.sh", "#!/bin/bash\n# TODO\nexit 0\n")
        output = self.check(False)
        self.assertIn("Sources/Intent.swift", output)
        self.assertIn("Scripts/check.sh", output)
        self.assertNotIn("Sources/Parser.h", output)

    def test_code_and_wiki_can_arrive_in_separate_commits(self):
        """Only the final tree matters. Include a space in a path and Python source
        that would fail if the checker tried to execute it instead of reading it.
        """
        self.put("Tests/Intent Tests.swift", "/// " + COMMENT.replace("\n", "\n/// "))
        self.put("Scripts/test.py", '"""' + COMMENT + '"""\nraise RuntimeError()\n')
        self.put(".github/workflows/test.yml", "# " + COMMENT.replace("\n", "\n# "))
        self.assertIn("wiki/: 0/60", self.check(False))
        self.put("wiki/Parsing.md", PAGE)
        self.check()

    def test_unchanged_comments_do_not_count(self):
        """Changing behavior under an old comment still requires fresh explanation."""
        previous = "// " + COMMENT.replace("\n", "\n// ")
        self.put("Sources/Intent.swift", previous + "\nlet limit = 4\n")
        self.base = self.commit()
        self.put("Sources/Intent.swift", previous.upper() + "\nlet limit = 2\n")
        self.put("wiki/Home.md", PAGE)
        self.assertIn("0/15", self.check(False))

    def test_reformatting_renaming_and_hidden_text_do_not_supply_prose(self):
        """Keep the vocabulary constant across a page move and hide additional
        text in a comment and a code block. None should appear as new guidance.
        """
        self.put("wiki/First.md", PAGE)
        self.base = self.commit()
        (self.root / "wiki/First.md").unlink()
        self.put("wiki/Second.md", " ".join(PAGE.upper().split()) +
                 "\n<!--" + PAGE + "-->\n```text\n" + PAGE + "```\n")
        self.assertIn("wiki/: 0/60", self.check(False))

    def test_repeating_a_placeholder_fails(self):
        """Repetition must not meet the minimum even if the raw word count is large."""
        self.put("wiki/Home.md", "Later " * 500)
        self.assertIn("wiki/: 1/60", self.check(False))

    def test_wiki_only_and_file_removal_are_valid_with_detailed_pages(self):
        """Deleting code leaves no place to attach a comment. Wiki work is still required."""
        self.put("wiki/Home.md", PAGE)
        self.check()
        (self.root / "Sources/Intent.swift").unlink()
        self.check()

    def test_unsafe_and_ambiguous_pages_are_rejected(self):
        """Reject unexpected paths, case collisions and links before publication."""
        self.put("wiki/Parsing.md", PAGE)
        self.put("wiki/home.md", PAGE)
        self.put("wiki/sub/Other.md", PAGE)
        (self.root / "wiki/Link.md").symlink_to("../Sources/Intent.swift")
        # Case-insensitive macOS filesystems cannot create both variants on
        # disk. Exercise the collision assertion where Git can track both.
        output = self.check(False)
        self.assertIn("sub/Other.md", output)
        self.assertIn("Link.md", output)
        if "wiki/home.md" in self.git("ls-files").splitlines():
            self.assertIn("home.md", output)

    def prepare_wiki(self):
        """Redirect the publisher to a bare, file-only wiki under the test's .git.

        Start with a manually reconciled tree. The first publication should
        record the main revision while keeping this wiki commit as its parent.
        This also exercises recovery without needing Nova's real initial wiki.
        """
        url = "https://github.com/culpen90/Nova.wiki.git"
        local = (self.root / ".git" / "local.wiki.git").as_uri()
        self.env.update(GITHUB_REPOSITORY="culpen90/Nova", GITHUB_REF="refs/heads/main",
                        GH_TOKEN="offline-placeholder")
        self.git("init", "-q", "--bare", "-b", "master", ".git/local.wiki.git")
        self.git("config", f"url.{local}.insteadOf", url)
        initial = self.git("commit-tree", "HEAD:wiki", "-m", "Import wiki")
        self.git("push", "-q", url, initial + ":refs/heads/master")
        self.publish()
        self.assertEqual(self.git("rev-parse", self.live() + "^"), initial)

    def live(self):
        """Read the published commit ID directly from the isolated wiki remote."""
        return self.git("--git-dir=.git/local.wiki.git", "rev-parse", "master")

    def publish(self, success=True):
        """Invoke the production script with network access prohibited by Git."""
        return self.command("bash", SCRIPTS / "publish-wiki.sh", success=success)

    def test_local_and_unmerged_branches_cannot_publish(self):
        """Refuse to contact the wiki outside the intended publishing job.
        A token in a non-main workflow must not be sufficient to publish.
        """
        self.assertIn("on main", self.publish(False))
        self.prepare_wiki()
        self.env["GITHUB_REF"] = "refs/heads/unreviewed"
        self.assertIn("on main", self.publish(False))

    def test_publishing_preserves_history_and_retries_are_idempotent(self):
        """A queued run may see several merges. Publish the latest whole tree
        exactly once, without pulling unrelated files or app history into the wiki.
        """
        self.prepare_wiki()
        previous = self.live()
        self.put("wiki/Parsing.md", PAGE)
        self.commit()
        self.put("wiki/Home.md", "Read the parsing guide.\n")
        current = self.commit()
        self.publish()
        published = self.live()
        self.assertEqual(self.git("rev-parse", published + "^"), previous)
        self.assertEqual(self.git("rev-parse", published + "^{tree}"),
                         self.git("rev-parse", "HEAD:wiki"))
        self.assertIn("Nova-Source: " + current, self.git("show", "-s", "--format=%B", published))
        self.publish()
        self.assertEqual(self.live(), published)

    def test_direct_wiki_edits_survive_until_reconciled(self):
        """An independent live edit must stop publication even when someone copied
        the previous source trailer. Once both trees match, refresh the reference
        and confirm a subsequent ordinary merge can be published.
        """
        self.prepare_wiki()
        self.put("wiki/Home.md", "Preserve this web edit.\n")
        self.git("add", "wiki/Home.md")
        web = self.git("commit-tree", self.git("write-tree", "--prefix=wiki/"),
                       "-p", self.live(), "-m", "Nova-Source: " + self.base)
        self.git("push", "-q", ".git/local.wiki.git", web + ":refs/heads/master")
        self.assertIn("Wiki history diverged", self.publish(False))
        self.assertEqual(self.live(), web)
        self.commit()
        self.publish()
        self.put("wiki/Parsing.md", PAGE)
        self.commit()
        self.publish()
        self.assertEqual(self.git("rev-parse", self.live() + "^^"), web)
