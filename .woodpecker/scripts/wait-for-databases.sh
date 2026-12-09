#!/usr/bin/env bash
# Woodpecker starts services alongside the steps and does not wait for them. Both images open their TCP port only
# once their initialisation is done (the entrypoints init through a socket or with networking off), so an open
# port means the database accepts connections.
set -euo pipefail
for target in postgres:5432 mariadb:3306; do
  host="${target%%:*}"
  port="${target##*:}"
  ready=""
  for _ in $(seq 1 90); do
    if (exec 3<>"/dev/tcp/$host/$port") 2>/dev/null; then ready=1; break; fi
    sleep 1
  done
  [ -n "$ready" ] || { echo "FATAL: $target did not accept connections within 90 s" >&2; exit 1; }
  echo "$target is up"
done
