# zero-cost-worktrees

Git worktrees that cost almost no disk on macOS: `node_modules` cloned with
APFS copy-on-write instead of reinstalled.

Every new worktree of a JavaScript project usually runs a full install:
minutes of waiting and gigabytes of `node_modules` per worktree. Keep ten
worktrees around for parallel branches or AI coding agents, and that's tens of
gigabytes of identical files.

These tools clone `node_modules` from the main checkout with `clonefile(2)`
instead. Files a worktree doesn't change share disk blocks with the main
checkout, so they take no extra space. Then the package manager updates only
the packages that differ on that branch.

Measured on a large Yarn 1 monorepo with about 4.3 GB of `node_modules`:

|                         | full install | zero-cost-worktrees |
| ----------------------- | -----------: | ------------------: |
| time until deps usable  | 10–15 min    | ~25 s clone + short reconcile |
| real disk, `node_modules` only | ~4 GB  | ~0.2 GB |
| real disk, whole worktree      | ~4.5 GB | ~0.5 GB |
| 13 worktrees            | 40.7 GB      | 6.0 GB |

## Quick start

```sh
curl -fsSL https://raw.githubusercontent.com/tonywu0821/zero-cost-worktrees/main/install.sh | bash

cd ~/code/my-app
wt-doctor                     # checks that everything is in place
wt-new ../my-app-feature      # git worktree add + cloned deps
```

Using Claude Code? Add `--claude-code` to register a `WorktreeCreate` hook:

```sh
curl -fsSL https://raw.githubusercontent.com/tonywu0821/zero-cost-worktrees/main/install.sh | bash -s -- --claude-code
```

**[Read the tutorial](docs/tutorial.md)** for a step-by-step walkthrough and
setup for Cursor, Conductor, T3 Code and other tools that create worktrees.

## Commands

| command | what it does |
| --- | --- |
| `wt-new <path> [branch] [start]` | Create a worktree and set up its dependencies. |
| `wt-setup-deps [--include] [dir]` | Set up dependencies in an existing worktree: copy `.worktreeinclude` files, clone `node_modules`, reconcile. Hook this into the tools that create your worktrees. |
| `wt-rededupe [--dry-run] <worktree>...` | Shrink worktrees that already hold a full install. Leaves source files and uncommitted changes alone. |
| `wt-doctor [repo]` | Check macOS, APFS, the main checkout's dependencies and where worktrees live. |
| `apfs-private-size <path>...` | Show how much disk a folder really uses. `du` counts clones at full size. |

`wt-setup-deps` options: `--include` copies gitignored files listed in the main
checkout's `.worktreeinclude` (such as `.env`); `--no-install` or
`WT_SETUP_NO_INSTALL=1` skips the package manager step.

## Supported setups

| | status |
| --- | --- |
| macOS, APFS disk | required |
| Yarn 1, npm | clones `node_modules` (Yarn 1 tested on a large monorepo; npm uses the same path) |
| Yarn 2+ | clones `.yarn/unplugged` and install state, plus `node_modules` with `nodeLinker: node-modules` (not yet tested on a real project) |
| pnpm, bun | skipped: they already share a global store |
| Workspaces / monorepos | every `package.json` with installed deps gets its `node_modules` cloned |
| Linux, Windows | not supported |

Worktrees must be on the same APFS volume as the main checkout. `wt-doctor`
checks this.

## How it works

1. `clonefile(2)` copies a whole folder tree in one system call: about 15
   seconds for 4 GB of `node_modules`, where `cp -cR` takes minutes. If it
   fails, the script falls back to `cp -cRp`.
2. Clones keep each file's size and modification time, so the package manager
   treats unchanged packages as installed and leaves them alone. Only packages
   that differ get rewritten, and only those take new space.
3. A clone shares disk blocks with its source until either copy is written to.
   If the main checkout reinstalls later, the worktrees keep the old blocks to
   themselves. `wt-rededupe` shares them again.

`wt-setup-deps` never fails its caller: problems go to stderr and it exits 0,
so it can't block a worktree from being created.

## Test

```sh
./test/smoke.sh
```

Builds a throwaway repository in a temp folder and checks cloning,
`.worktreeinclude`, `wt-new`, `wt-rededupe`, `wt-doctor` and the installer.
No network needed.

## License

[MIT](LICENSE)
