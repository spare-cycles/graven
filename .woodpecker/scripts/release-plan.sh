#!/usr/bin/env bash
# Decides what the release workflow does, with no secret in reach: writes .ci/mode.
#   version  changesets are pending: open or update the "Version Packages" pull request.
#   publish  none are pending (or PUBLISH_ONLY): publish the versions npm lacks, then tag and release them.
set -euo pipefail
. .woodpecker/scripts/lib.sh
mkdir -p .ci

if [ "$CI_PIPELINE_EVENT" = manual ] && ! dry_run && ! publish_only; then
  echo "FATAL: a manual run needs DRY_RUN=1 or PUBLISH_ONLY=1" >&2
  exit 1
fi
if ! dry_run && [ "$CI_COMMIT_BRANCH" != main ]; then
  echo "FATAL: a real release runs on branch main (this is $CI_COMMIT_BRANCH); use DRY_RUN=1 elsewhere" >&2
  exit 1
fi

pending="$(find .changeset -maxdepth 1 -name '*.md' ! -name README.md | wc -l | tr -d ' ')"
echo "pending changesets: $pending"
if publish_only || [ "$pending" -eq 0 ]; then
  mode=publish
else
  mode=version
fi
printf '%s' "$mode" > .ci/mode
echo "mode: $mode"
