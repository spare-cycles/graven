#!/usr/bin/env bash
# Tags and releases what changesets/action tagged and released from CHANGESETS_OUTPUT: for every workspace package,
# the git tag <name>@<version> and a GitHub release of that name whose notes are the CHANGELOG.md section of the
# version, unless the release exists. The tag goes on the commit that set the version on main's first-parent
# history (the merged Version Packages pull request), so a recovery run tags it rather than the current head.
# Runs when something was just published or on PUBLISH_ONLY (which repairs a publish that never got tagged), and
# only the release_token secret is in reach: nothing but git, gh and awk runs. A DRY_RUN run creates nothing.
set -euo pipefail
. .woodpecker/scripts/lib.sh
: "${GH_TOKEN:?the release_token secret is empty}"
[ "$(cat .ci/mode)" = publish ] || { echo "mode $(cat .ci/mode): no release"; exit 0; }
if dry_run; then echo "dry run: no tag and no release"; exit 0; fi
if [ ! -s .ci/publish.list ] && ! publish_only; then echo "nothing was published: no release to create"; exit 0; fi

command -v gh >/dev/null || { apt-get update -qq && apt-get install -y -qq gh >/dev/null; }
while IFS=$'\t' read -r spec dir; do
  version="${spec##*@}"
  if gh release view "$spec" --repo "$CI_REPO" </dev/null >/dev/null 2>&1; then
    echo "release $spec already exists"
    continue
  fi
  target="$(git log -1 --first-parent --format=%H -S"\"version\": \"$version\"" -- "$dir/package.json")"
  : "${target:=$CI_COMMIT_SHA}"
  awk -v v="$version" '$0 == "## " v { p = 1; next } /^## / { p = 0 } p' "$dir/CHANGELOG.md" > .ci/notes.md
  [ -s .ci/notes.md ] || echo "WARNING: $dir/CHANGELOG.md has no '## $version' section: empty notes" >&2
  gh release create "$spec" --repo "$CI_REPO" --target "$target" --title "$spec" --notes-file .ci/notes.md < /dev/null
  echo "released $spec at $target"
done < .ci/packages.list
