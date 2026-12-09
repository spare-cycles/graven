#!/usr/bin/env bash
# `bun run version` (changeset version, then bun install) in mode `version`. No secret: this runs the changesets
# CLI and bun's install, i.e. dependency code. release-pr.sh commits what it leaves in the working tree.
set -euo pipefail
. .woodpecker/scripts/lib.sh
[ "$(cat .ci/mode)" = version ] || { echo "mode $(cat .ci/mode): no version step"; exit 0; }
bun run version
git status --short
