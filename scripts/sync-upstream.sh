#!/usr/bin/env bash
# Upstream ships only package-lock.json, so a merged dependency change leaves bun.lock stale for CI's frozen install.
set -euo pipefail

upstream_url="${UPSTREAM_URL:-https://github.com/elidickinson/pi-claude-bridge.git}"
root="$(git rev-parse --show-toplevel)"

usage() {
  cat <<'EOF'
usage: scripts/sync-upstream.sh [<upstream-branch-or-tag>]
         merge the upstream ref (default: main) with a merge commit, then refresh and commit bun.lock
       scripts/sync-upstream.sh --lock
         refresh and commit bun.lock only, after committing a merge whose conflicts you resolved
UPSTREAM_URL overrides the repository the ref is fetched from.
EOF
}

fail() {
  echo "sync-upstream: $*" >&2
  exit 1
}

require_clean_tree() {
  if [ -e "$(git -C "$root" rev-parse --git-path MERGE_HEAD)" ]; then
    fail "a merge is in progress; resolve and commit it, then run: scripts/sync-upstream.sh --lock"
  fi
  if [ -n "$(git -C "$root" status --porcelain --untracked-files=no)" ]; then
    fail "the working tree has uncommitted changes; commit or discard them first"
  fi
}

# Another Bun version can write a lockfile the CI's pinned Bun rejects as changed.
use_pinned_bun() {
  local version
  version="$(tr -d '[:space:]' < "$root/.bun-version")"
  version="${version#v}"
  if command -v bun > /dev/null && [ "$(bun --version)" = "$version" ]; then
    bun=(bun)
  elif command -v npx > /dev/null; then
    bun=(npx --yes "bun@$version")
  else
    fail "found neither Bun $version nor npx to fetch it"
  fi
}

refresh_lock() {
  use_pinned_bun
  (cd "$root" && "${bun[@]}" install)
  (cd "$root" && "${bun[@]}" install --frozen-lockfile)
  if [ -z "$(git -C "$root" status --porcelain -- bun.lock)" ]; then
    echo "sync-upstream: bun.lock already matches package.json"
    return
  fi
  git -C "$root" commit -m "chore: refresh bun.lock for the upstream merge" -- bun.lock
  echo "sync-upstream: committed the refreshed bun.lock"
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
  --lock)
    require_clean_tree
    refresh_lock
    exit 0
    ;;
esac

ref="${1:-main}"
require_clean_tree
git -C "$root" fetch --no-tags "$upstream_url" "$ref"
if ! git -C "$root" merge --no-ff -m "chore: merge upstream $ref" FETCH_HEAD; then
  fail "the merge stopped on conflicts; resolve and commit them, then run: scripts/sync-upstream.sh --lock"
fi
refresh_lock
