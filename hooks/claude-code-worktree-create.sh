#!/usr/bin/env bash
# Claude Code WorktreeCreate hook for zero-cost-worktrees.
# Install: ./install.sh --claude-code
# A WorktreeCreate hook REPLACES Claude's default `git worktree add`, so this
# re-implements it (<repo>/.claude/worktrees/<name>, branch worktree-<name>,
# based on origin/<default branch> like worktree.baseRef=fresh), then runs
# wt-setup-deps (honours .worktreeinclude + APFS-clones node_modules).
# Contract: last non-empty stdout line = worktree path; everything else -> stderr.
set -euo pipefail
exec 3>&1 1>&2

input=$(cat)
NAME=$(jq -r '.name' <<<"$input")
CWD=$(jq -r '.cwd' <<<"$input")

MAIN=$(dirname "$(git -C "$CWD" rev-parse --path-format=absolute --git-common-dir)")
DIR="$MAIN/.claude/worktrees/$NAME"
BRANCH="worktree-$NAME"

if [ -e "$DIR" ]; then
  echo "worktree dir already exists: $DIR"
else
  base=$(git -C "$MAIN" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
  if [ -z "$base" ]; then
    for b in origin/develop origin/main origin/master; do
      git -C "$MAIN" rev-parse --verify --quiet "$b" >/dev/null && { base=$b; break; }
    done
  fi
  if [ -n "$base" ]; then
    to=(); command -v timeout >/dev/null && to=(timeout 30)
    "${to[@]}" git -C "$MAIN" fetch --quiet origin "${base#origin/}" || echo "fetch failed, using local $base"
  else
    base=HEAD
  fi

  mkdir -p "$(dirname "$DIR")"
  if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$BRANCH"; then
    git -C "$MAIN" worktree add "$DIR" "$BRANCH"
  else
    git -C "$MAIN" worktree add --no-track -b "$BRANCH" "$DIR" "$base"
  fi
fi

setup=$(command -v wt-setup-deps || echo "$HOME/.local/bin/wt-setup-deps")
"$setup" --include "$DIR" || true

echo "$DIR" >&3
