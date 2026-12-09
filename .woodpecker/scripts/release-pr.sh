#!/usr/bin/env bash
# Mode `version`: commits release-version.sh's changes to changeset-release/main, force-pushes that branch and
# opens or updates the "Version Packages" pull request, as changesets/action did. release_token (fine-grained
# PAT: contents, pull requests) is the only secret here; only git and gh run, with hooks off.
# A DRY_RUN run does the commit locally, checks write access with `git push --dry-run` (in either mode: this is
# the release workflow's one check of release_token) and prints the pull request body.
set -euo pipefail
. .woodpecker/scripts/lib.sh
: "${GH_TOKEN:?the release_token secret is empty}"
mode="$(cat .ci/mode)"
branch=changeset-release/main
url="$(authed_url "$GH_TOKEN")"
g() { git -c core.hooksPath=/dev/null -c core.fsmonitor=false -c credential.helper= "$@"; }

if [ "$mode" != version ]; then
  if dry_run; then
    g push --dry-run --force "$url" "HEAD:refs/heads/$branch"
    echo "dry run: release_token can push; mode $mode needs no pull request"
  else
    echo "mode $mode: no pull request"
  fi
  exit 0
fi

g config user.name "woodpecker-ci"
g config user.email "woodpecker@spare-cycles"
g checkout -q -B "$branch"
g add -A
if g diff --cached --quiet; then
  echo "FATAL: changeset version left nothing to commit" >&2
  exit 1
fi
g commit -q -m "Version Packages"

body=.ci/pr-body.md
{
  echo "This pull request was opened by .woodpecker/release.yaml. Merging it publishes the new versions to npm and creates their GitHub releases."
  for dir in packages/*/; do
    [ -f "$dir/CHANGELOG.md" ] || continue
    g diff --quiet "HEAD~1" HEAD -- "$dir/CHANGELOG.md" && continue
    echo
    echo "# $(node -p "require('./$dir/package.json').name")"
    echo
    awk '/^## / { n++ } n == 1' "$dir/CHANGELOG.md"
  done
} > "$body"

if dry_run; then
  g push --dry-run --force "$url" "$branch:refs/heads/$branch"
  echo "dry run: would force-push $branch and open or update the pull request with this body:"
  cat "$body"
  exit 0
fi

g push --force "$url" "$branch:refs/heads/$branch"
command -v gh >/dev/null || { apt-get update -qq && apt-get install -y -qq gh >/dev/null; }
number="$(gh pr list --repo "$CI_REPO" --head "$branch" --base main --state open --json number --jq '.[0].number // empty')"
if [ -n "$number" ]; then
  gh pr edit "$number" --repo "$CI_REPO" --title "Version Packages" --body-file "$body"
  echo "updated pull request #$number"
else
  gh pr create --repo "$CI_REPO" --base main --head "$branch" --title "Version Packages" --body-file "$body"
fi
