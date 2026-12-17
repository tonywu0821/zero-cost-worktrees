#!/usr/bin/env bash
# zero-cost-worktrees installer (macOS).
#
#   curl -fsSL https://raw.githubusercontent.com/tonywu0821/zero-cost-worktrees/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- --claude-code
#
# Options:
#   --claude-code  also register the Claude Code WorktreeCreate hook
#   --uninstall    remove the commands and the hook
#
# Commands are linked into ~/.local/bin (or $PREFIX/bin). Run from a clone, it
# links that clone; piped from curl, it keeps a clone in
# ~/.local/share/zero-cost-worktrees and updates it on every run.

set -euo pipefail

REPO_URL=https://github.com/tonywu0821/zero-cost-worktrees.git
SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/zero-cost-worktrees"
BIN="${PREFIX:-$HOME/.local}/bin"
HOOK="$HOME/.claude/hooks/zero-cost-worktree-create.sh"
SETTINGS="$HOME/.claude/settings.json"
TOOLS="wt-setup-deps wt-new wt-rededupe wt-doctor apfs-private-size"

claude=0
uninstall=0
for a in "$@"; do
  case "$a" in
    --claude-code) claude=1 ;;
    --uninstall) uninstall=1 ;;
    -h|--help) sed -n '2,14p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

[ "$(uname -s)" = Darwin ] || { echo "zero-cost-worktrees needs macOS (APFS)" >&2; exit 1; }

# Add or remove our entry in hooks.WorktreeCreate of ~/.claude/settings.json.
# Never touches another WorktreeCreate hook; keeps a .bak of the old file.
settings_hook() {
  /usr/bin/python3 -I - "$1" "$SETTINGS" "$HOOK" <<'PY'
import json, os, shutil, sys
action, path, hook = sys.argv[1:]
data = {}
if os.path.exists(path):
    with open(path) as f:
        data = json.load(f)
hooks = data.setdefault("hooks", {})
groups = hooks.setdefault("WorktreeCreate", [])
def mine(group):
    return any(h.get("command") == hook for h in group.get("hooks", []))
others = [g for g in groups if not mine(g)]
if action == "add":
    if len(others) < len(groups):
        print("Claude Code hook already registered")
        sys.exit(0)
    if others:
        print(f"{path} already has another WorktreeCreate hook, left it alone.\n"
              "Two hooks would both try to create the worktree; add this line to yours instead:\n"
              '  wt-setup-deps --include "<path of the new worktree>"')
        sys.exit(0)
    groups.append({"hooks": [{"type": "command", "command": hook, "timeout": 900}]})
else:
    if len(others) == len(groups):
        sys.exit(0)
    if others:
        hooks["WorktreeCreate"] = others
    else:
        del hooks["WorktreeCreate"]
    if not hooks:
        del data["hooks"]
if os.path.exists(path):
    shutil.copy2(path, path + ".bak")
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path + ".tmp", "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
os.replace(path + ".tmp", path)
print(("registered" if action == "add" else "removed") + f" Claude Code hook in {path} (backup: {path}.bak)")
PY
}

if [ "$uninstall" = 1 ]; then
  for t in $TOOLS; do
    if [ -L "$BIN/$t" ]; then rm "$BIN/$t"; echo "removed $BIN/$t"; fi
  done
  [ -f "$SETTINGS" ] && settings_hook remove
  rm -f "$HOOK"
  [ -d "$SHARE" ] && echo "left $SHARE in place; delete it if you like"
  exit 0
fi

# Where the files come from: the clone this script sits in, or a managed clone.
here=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fi
if [ -n "$here" ] && [ -x "$here/bin/wt-setup-deps" ]; then
  src=$here
else
  if [ -d "$SHARE/.git" ]; then
    git -C "$SHARE" pull --ff-only --quiet
  else
    git clone --quiet --depth 1 "$REPO_URL" "$SHARE"
  fi
  src=$SHARE
fi

mkdir -p "$BIN"
for t in $TOOLS; do
  ln -sfn "$src/bin/$t" "$BIN/$t"
  echo "linked $BIN/$t"
done

if [ "$claude" = 1 ]; then
  mkdir -p "$(dirname "$HOOK")"
  cp "$src/hooks/claude-code-worktree-create.sh" "$HOOK"
  chmod +x "$HOOK"
  settings_hook add
fi

case ":$PATH:" in
  *":$BIN:"*) ;;
  *) echo; echo "add $BIN to your PATH, e.g. in ~/.zshrc:"; echo "  export PATH=\"$BIN:\$PATH\"" ;;
esac

echo
echo "next: cd into a repository and run  wt-doctor"
