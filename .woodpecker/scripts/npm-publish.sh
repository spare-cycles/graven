#!/usr/bin/env bash
# Uploads the tarballs of .ci/publish.list (written by npm-pack.sh) with `bun publish`, each with a one-time
# password generated immediately before it: the account requires 2FA and npm accepts a code for 30 seconds only,
# and once, so every package waits for the next 30-second window. NPM_TOKEN and NPM_TOTP_URI come from Woodpecker
# secrets held by this step alone; nothing here prints them and `set -x` is never on. Nothing to publish (mode
# `version`, or every version already on the registry): nothing to do, credentials included.
# Both credentials are checked before anything is uploaded: `npm whoami` proves npm_token, and `npm token list`
# with a fresh code proves the 2FA seed in npm_totp_uri (it needs a valid code and changes nothing). A bad
# credential fails here, naming the secret, instead of halfway through a release.
# bun reads the token from the .npmrc of its working directory, and wants a package.json there even to publish a
# tarball: both are written into a scratch directory, so the repository's own .npmrc (which names NPM_TOKEN) and
# its scripts never come into play.
#   npm-publish.sh [--dry-run]    `bun publish --dry-run`: the registry is not written to.
set -euo pipefail
. "$CI_WORKSPACE/.woodpecker/scripts/lib.sh"
: "${NPM_TOKEN:?NPM_TOKEN is empty}"
: "${NPM_TOTP_URI:?NPM_TOTP_URI is empty}"
list="$CI_WORKSPACE/.ci/publish.list"
[ -s "$list" ] || { echo "no .ci/publish.list entry: nothing to publish"; exit 0; }
dry=()
[ "${1:-}" != --dry-run ] || dry=(--dry-run)

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
umask 077
printf '//registry.npmjs.org/:_authToken=%s\n' "$NPM_TOKEN" > "$work/.npmrc"
printf '{"name":"publish-scratch","version":"0.0.0","private":true}\n' > "$work/package.json"
cd "$work"
totp() { printf '%s' "$NPM_TOTP_URI" | python3 "$CI_WORKSPACE/.woodpecker/scripts/totp.py"; }
if ! npm whoami --userconfig "$work/.npmrc" >/dev/null 2>&1; then
  echo "FATAL: npm rejected the npm_token secret (npm whoami failed): it is expired, revoked or wrong" >&2
  exit 1
fi
if ! npm token list --userconfig "$work/.npmrc" --otp "$(totp)" >/dev/null 2>&1; then
  echo "FATAL: npm rejected the one-time code made from the npm_totp_uri secret (npm token list failed): the seed is wrong or the token cannot list tokens" >&2
  exit 1
fi

while IFS=$'\t' read -r spec tarball tag; do
  # npm accepts a one-time code once: the check above, or the previous package, used this window's.
  sleep "$((30 - $(date +%s) % 30 + 1))"
  otp="$(totp)"
  bun publish "$tarball" --otp "$otp" --access public --tag "$tag" "${dry[@]}" < /dev/null
  echo "published $spec${dry[*]:+ (dry run)}"
done < "$list"
