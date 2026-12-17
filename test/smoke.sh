#!/usr/bin/env bash
# Smoke test on a throwaway repo. Needs macOS + APFS. No network, no install.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$ROOT/bin:$PATH" WT_SETUP_NO_INSTALL=1
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
private_mb() { apfs-private-size "$1" | awk '{print int($3 * 1024)}'; }

main="$TMP/main"
mkdir -p "$main/node_modules/big" "$main/packages/a/node_modules/dep"
cd "$main"
git init -q -b main
printf '{"name":"root"}\n' > package.json
touch yarn.lock
printf '{"name":"a"}\n' > packages/a/package.json
printf 'node_modules\n.env\n' > .gitignore
printf '.env\n' > .worktreeinclude
echo 'SECRET=1' > .env
dd if=/dev/urandom of=node_modules/big/blob bs=1m count=64 2>/dev/null
echo dep > packages/a/node_modules/dep/index.js
git add -A && git -c user.email=t@t -c user.name=t commit -qm init

# 1. fresh worktree gets cloned deps + included files
git worktree add -q "$TMP/wt" -b feature
wt-setup-deps --include "$TMP/wt" 2>/dev/null
[ -f "$TMP/wt/node_modules/big/blob" ] || fail "root node_modules not cloned"
[ -f "$TMP/wt/packages/a/node_modules/dep/index.js" ] || fail "nested node_modules not cloned"
[ "$(cat "$TMP/wt/.env")" = 'SECRET=1' ] || fail ".worktreeinclude file not copied"
mb=$(private_mb "$TMP/wt/node_modules")
[ "$mb" -lt 8 ] || fail "clone uses ${mb}MB, expected ~0"
echo "ok - wt-setup-deps clones (private ${mb}MB of 64MB)"

# 2. a full copy gets shrunk by wt-rededupe
rm -rf "$TMP/wt/node_modules"
cp -R "$main/node_modules" "$TMP/wt/node_modules"   # plain copy, no clone
mb=$(private_mb "$TMP/wt/node_modules")
[ "$mb" -gt 56 ] || fail "plain copy should be private, got ${mb}MB"
echo 'local change' >> "$TMP/wt/package.json"
wt-rededupe "$TMP/wt" 2>/dev/null
mb=$(private_mb "$TMP/wt/node_modules")
[ "$mb" -lt 8 ] || fail "after rededupe still ${mb}MB private"
grep -q 'local change' "$TMP/wt/package.json" || fail "rededupe touched source files"
echo "ok - wt-rededupe shrinks a full copy (private ${mb}MB) and keeps edits"

# 3. main checkout is refused
wt-rededupe "$main" 2>/dev/null
[ -f "$main/node_modules/big/blob" ] || fail "rededupe touched the main checkout"
echo "ok - wt-rededupe refuses the main checkout"
echo "all passed"
