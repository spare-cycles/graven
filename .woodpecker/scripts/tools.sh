#!/usr/bin/env bash
# Installs bun at package.json's `packageManager` pin into the workspace's .ci/, which every later step of the
# workflow shares: the node image ships npm (the registry checks and the credential checks need it) but no bun,
# and each step is a fresh container. Also keeps .ci/ out of every commit the workflow makes.
set -euo pipefail
pin="$(node -p 'require("./package.json").packageManager')"
case "$pin" in
  bun@*) bun_version="${pin#bun@}" ;;
  *) echo "package.json has no bun packageManager pin (got '$pin')" >&2; exit 1 ;;
esac
npm install --global --prefix "$CI_WORKSPACE/.ci" "bun@$bun_version"
mkdir -p .git/info && touch .git/info/exclude
grep -qx '/.ci/' .git/info/exclude || echo '/.ci/' >> .git/info/exclude
node --version
npm --version
"$CI_WORKSPACE/.ci/bin/bun" --version
