#!/bin/bash
# Publish the wiki/ tree of a reviewed main checkout. Run from the repository
# root with full main history and GitHub CLI authentication for the wiki.
# Only Git objects are read. Local edits, ignored files, links on disk and
# credentials in environment variables never become part of the page tree.
set -euo pipefail

# Running the script in an ordinary checkout must never use a maintainer's
# saved GitHub CLI login to publish an unreviewed branch by accident. Actions
# supplies a temporary token only to the main-branch job. The offline tests
# supply a dummy value and disallow all network protocols.
if [[ "${GITHUB_REPOSITORY:-}" != culpen90/Nova || "${GITHUB_REF:-}" != refs/heads/main || -z "${GH_TOKEN:-}" ]]; then
  echo 'Run the Publish Nova wiki workflow on main.' >&2
  exit 1
fi

# Use the runner's short-lived GH_TOKEN through the GitHub CLI. Keep it out of
# the remote URL, command arguments and persistent Git configuration. Limit
# credential handling to these network calls, leaving the user's helpers alone.
wiki=https://github.com/culpen90/Nova.wiki.git
wiki_git() {
  git -c credential.helper= -c 'credential.helper=!gh auth git-credential' "$@"
}

source_commit=$(git rev-parse HEAD)
pages=$(git rev-parse "$source_commit:wiki")
wiki_git fetch --no-tags "$wiki" refs/heads/master
published=$(git rev-parse FETCH_HEAD)
published_pages=$(git rev-parse "$published^{tree}")

# Nova's initial one-line Home page predates the source directory. Bootstrap
# only from that exact commit. Subsequently the last publication must identify
# an ancestor of this checkout AND match its page tree byte for byte. This
# allows multiple merges to queue while refusing to silently overwrite a web
# edit, an added page, or pages published from a newer main.
initial=da77ae57164d0d4e85eaf2f8e3d8e75c6ee65b60
previous=$(git show -s --format='%(trailers:key=Nova-Source,valueonly)' "$published")
if [[ "$previous" =~ ^[0-9a-f]{40}$ ]] &&
  git merge-base --is-ancestor "$previous" "$source_commit" &&
  [[ "$(git rev-parse "$previous:wiki")" == "$published_pages" ]]; then
  # A retry after a successful push should not create a second publication.
  if [[ "$published_pages" == "$pages" ]]; then
    echo "The wiki already matches $source_commit."
    exit 0
  fi
elif [[ "$published" != "$initial" && "$published_pages" != "$pages" ]]; then
  echo 'Wiki history diverged. Preserve the live edits and follow wiki/Documentation-checks.md.' >&2
  exit 1
fi

# Reuse the exact reviewed tree, with the previous wiki commit as the sole
# parent. The source link takes readers to the merged contribution and its
# authors without mixing Nova's application history into the wiki repository.
# If a maintainer has reconciled both trees after a direct edit, this records
# a fresh source reference without changing any of the reconciled page bytes.
# A non-fast-forward rejection is intentional if master moved since the fetch.
commit=$(git -c user.name='github-actions[bot]' \
  -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
  commit-tree "$pages" -p "$published" \
  -m "Publish Nova wiki from ${source_commit:0:12}" \
  -m "https://github.com/culpen90/Nova/commit/$source_commit" \
  -m "Nova-Source: $source_commit")
wiki_git push "$wiki" "$commit:refs/heads/master"
