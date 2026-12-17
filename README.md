# zero-cost-worktrees

Git worktrees that cost almost no disk on macOS: `node_modules` cloned with
APFS copy-on-write instead of reinstalled.

Every new worktree of a JavaScript monorepo usually runs a full `yarn install`:
minutes of waiting and gigabytes of `node_modules` per worktree. If you (or your
AI coding agents) keep ten worktrees around, that is tens of gigabytes of the
same files.

`wt-setup-deps` clones `node_modules` from the main checkout with APFS
copy-on-write (`clonefile(2)`) instead. Files the worktree never changes share
disk blocks with the main checkout, so they cost nothing. The package manager
then reconciles the few packages that differ.

On a large monorepo (about 4.3 GB of `node_modules`):

|                        | full install | wt-setup-deps |
| ---------------------- | -----------: | ------------: |
| time to usable deps    | 10–15 min    | ~25 s clone, then a short reconcile |
| real disk per worktree | ~4 GB        | ~0.2 GB       |

## What's in here

| tool | what it does |
| --- | --- |
| [`bin/wt-setup-deps`](bin/wt-setup-deps) | Prepares a fresh worktree: copies files listed in `.worktreeinclude`, clones every `node_modules` from the main checkout, then runs the package manager to reconcile. |
| [`bin/wt-rededupe`](bin/wt-rededupe) | Shrinks worktrees that already have a full install: deletes their `node_modules` and re-runs `wt-setup-deps`. Leaves source files and uncommitted changes alone. |
| [`bin/apfs-private-size`](bin/apfs-private-size) | Shows how much disk a folder really uses. `du` counts clones at full size; this tool doesn't. |
| [`hooks/claude-code-worktree-create.sh`](hooks/claude-code-worktree-create.sh) | A Claude Code `WorktreeCreate` hook that creates the worktree and runs `wt-setup-deps`. |

Requirements: macOS with an APFS disk (the default), git, bash, and the
system `/usr/bin/python3`. Worktrees must be on the same APFS volume as the
main checkout, since clones can't cross volumes.

## Install

```sh
git clone https://github.com/tonywu0821/zero-cost-worktrees.git
cd zero-cost-worktrees
./install.sh            # links bin/* into ~/.local/bin
```

Make sure `~/.local/bin` is on your `PATH`.

## Usage

### By hand

```sh
git worktree add ../my-feature -b my-feature
wt-setup-deps --include ../my-feature
```

Options:

- `--include` also copies gitignored files listed in the main checkout's
  `.worktreeinclude` (gitignore syntax), such as `.env`. Existing files are
  never overwritten.
- `--no-install` (or `WT_SETUP_NO_INSTALL=1`) skips the package manager step.

What gets cloned, per package manager:

| lockfile | cloned |
| --- | --- |
| `yarn.lock` (Yarn 1) or `package-lock.json` | `node_modules` |
| `yarn.lock` + `.yarnrc.yml` (Yarn 2+) | `.yarn/unplugged`, `.yarn/install-state.gz`, and `node_modules` if `nodeLinker: node-modules` |
| `pnpm-lock.yaml`, `bun.lock` | nothing: these already share a global store |

Workspace packages (any tracked `package.json`) are handled too, so nested
`node_modules` folders in a monorepo get cloned as well.

### Claude Code

Claude Code runs a `WorktreeCreate` hook in place of its own
`git worktree add`. Copy the hook and register it in `~/.claude/settings.json`:

```sh
cp hooks/claude-code-worktree-create.sh ~/.claude/hooks/worktree-create.sh
```

```json
{
  "hooks": {
    "WorktreeCreate": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "~/.claude/hooks/worktree-create.sh",
            "timeout": 900
          }
        ]
      }
    ]
  }
}
```

The hook creates `<repo>/.claude/worktrees/<name>` on branch `worktree-<name>`,
based on a fresh `origin/<default branch>`.

### Other tools that create worktrees (T3 Code, Conductor, scripts, ...)

A Claude Code hook only runs when Claude Code itself creates the worktree.
Apps that create worktrees on their own skip it, and the agent then often runs
a full `yarn install` in the new worktree. Hook `wt-setup-deps` into the app's
own "on worktree create" setting instead. The script works on the current
directory, so the command is just:

```sh
"$HOME/.local/bin/wt-setup-deps" --include
```

In T3 Code: add a project script with that command and turn on
**Run on worktree create**.

### Shrink worktrees you already have

```sh
wt-rededupe --dry-run ~/worktrees/*     # list what would be reset
wt-rededupe ~/worktrees/*
```

Stop dev servers, test runners and agents in those worktrees first. Each one
has no `node_modules` for the minute or so it takes. `wt-rededupe` skips the
main checkout and any worktree a process is running in.

### Measure

```sh
$ apfs-private-size my-feature/node_modules
   4.35G logical     0.21G private  my-feature/node_modules
```

"Private" is what deleting the folder would free. It comes from
`ATTR_CMNEXT_PRIVATESIZE` in `getattrlist(2)`. `df` also shows real usage.

## How it works

1. `clonefile(2)` clones a whole directory tree in one system call: about 15
   seconds for 4 GB of `node_modules`, where `cp -cR` takes minutes. If it
   fails, the script falls back to `cp -cRp`.
2. Clones keep the files' size and modification time, so the package manager
   sees unchanged packages as already installed and leaves them alone. Only
   packages that differ between the branches are rewritten, and only those
   take new disk space.
3. A cloned file shares disk blocks with the original until one of them is
   written to. If the main checkout later reinstalls its `node_modules`, the
   worktree keeps the old blocks, which then count as its own. Run
   `wt-rededupe` again to share with the new ones.

`wt-setup-deps` never fails its caller. Problems are logged to stderr and it
exits 0, so a broken step can't stop a worktree from being created.

## Test

```sh
./test/smoke.sh
```

Builds a throwaway repo in a temp folder and checks cloning, `.worktreeinclude`,
`wt-rededupe`, and that the main checkout is never touched. No network needed.

## License

MIT
