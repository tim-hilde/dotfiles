#!/usr/bin/env bash

# Prints every existing integration ref of a repo, one per line: origin/staging, origin/dev, origin/main; HEAD only if none exists.
# All of them are read because a repo can have a stale branch (merlin-web: dev) next to the one that gets the merges.
integration_refs() {
  local d="$1" ref found=0
  for ref in refs/remotes/origin/staging refs/remotes/origin/dev refs/remotes/origin/main; do
    if git -C "$d" rev-parse --verify --quiet "$ref" >/dev/null; then
      echo "$ref"
      found=1
    fi
  done
  (( found )) || echo HEAD
}
