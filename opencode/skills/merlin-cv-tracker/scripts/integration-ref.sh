#!/usr/bin/env bash

# Prints the first existing integration ref of a repo: origin/staging, origin/dev, origin/main, else HEAD.
integration_ref() {
  local d="$1" ref
  for ref in refs/remotes/origin/staging refs/remotes/origin/dev refs/remotes/origin/main; do
    if git -C "$d" rev-parse --verify --quiet "$ref" >/dev/null; then
      echo "$ref"
      return
    fi
  done
  echo HEAD
}
