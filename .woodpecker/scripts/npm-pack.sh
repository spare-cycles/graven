#!/usr/bin/env bash
# Mode `publish` (or any mode on DRY_RUN): builds, and packs every package whose version npm lacks into .ci/tarballs/, with no secret in
# reach: npm-publish.sh then uploads the tarballs as they are, so no package or dependency code ever runs next to
# the npm token and the 2FA seed. `bun pm pack`, like `bun publish`, replaces `workspace:*` with the sibling's
# version, which a plain `npm publish` would ship verbatim.
#   .ci/publish.list   one line per tarball to publish, in dependency order (scripts/packages.ts):
#                      <name@version> TAB <tarball> TAB <dist-tag>
#   .ci/packages.list  one line per workspace package, published or not: <name@version> TAB <directory>
#   DRY_RUN            every package under a throwaway version 0.0.0-dryrun.<pipeline>, whatever the registry
#                      says, so a dry-run publish can never collide with, or stand in for, a real version.
set -euo pipefail
. .woodpecker/scripts/lib.sh
out="$CI_WORKSPACE/.ci"
rm -rf "$out/tarballs" "$out/publish.list" "$out/packages.list"
mkdir -p "$out/tarballs"
: > "$out/publish.list"
: > "$out/packages.list"
if [ "$(cat "$out/mode")" != publish ] && ! dry_run; then echo "mode $(cat "$out/mode"): nothing to pack"; exit 0; fi

mapfile -t dirs < <(bun -e 'import { packages } from "./scripts/packages.ts"; for (const { name } of packages) console.log(`packages/${name}`);')
[ "${#dirs[@]}" -gt 0 ] || { echo "scripts/packages.ts lists no package" >&2; exit 1; }

pkg() { node -p "require('./$1/package.json').$2"; }
todo=()
for dir in "${dirs[@]}"; do
  name="$(pkg "$dir" name)"
  version="$(pkg "$dir" version)"
  printf '%s@%s\t%s\n' "$name" "$version" "$dir" >> "$out/packages.list"
  if dry_run; then todo+=("$dir"); continue; fi
  status="$(curl -s -o /dev/null -w '%{http_code}' --retry 3 "https://registry.npmjs.org/${name/\//%2F}/$version")"
  case "$status" in
    200) echo "$name@$version already published" ;;
    404) echo "$name@$version is not on the registry"; todo+=("$dir") ;;
    *) echo "FATAL: the npm registry answered $status for $name@$version" >&2; exit 1 ;;
  esac
done
[ "${#todo[@]}" -gt 0 ] || { echo "every version is on the registry: nothing to publish"; exit 0; }

if dry_run; then
  dry_version="0.0.0-dryrun.${CI_PIPELINE_NUMBER:-0}"
  for dir in "${dirs[@]}"; do
    node -e 'const fs = require("fs"); const f = process.argv[1] + "/package.json"; const j = JSON.parse(fs.readFileSync(f, "utf8")); j.version = process.argv[2]; fs.writeFileSync(f, JSON.stringify(j, null, 2) + "\n");' "$dir" "$dry_version"
  done
fi

bun run build
for dir in "${todo[@]}"; do
  name="$(pkg "$dir" name)"
  version="$(pkg "$dir" version)"
  tarball="$out/tarballs/$(basename "$dir").tgz"
  (cd "$dir" && bun pm pack --filename "$tarball" --quiet >/dev/null)
  if dry_run; then tag=dryrun; else tag=latest; fi
  printf '%s@%s\t%s\t%s\n' "$name" "$version" "$tarball" "$tag" >> "$out/publish.list"
  echo "packed $name@$version into ${tarball#"$CI_WORKSPACE"/} (dist-tag $tag)"
done
