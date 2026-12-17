# Tutorial

This walks you from install to your first near-free worktree, then shows how to
hook it into the tool that creates your worktrees. About 10 minutes.

You need macOS, a JavaScript repository that uses npm or Yarn, and its
dependencies already installed in the main checkout.

## 1. Install

```sh
curl -fsSL https://raw.githubusercontent.com/tonywu0821/zero-cost-worktrees/main/install.sh | bash
```

This links five commands into `~/.local/bin`. If the installer says
`~/.local/bin` isn't on your `PATH`, add the line it prints to `~/.zshrc` and
open a new terminal.

Prefer to read the code first? Clone the repo and run `./install.sh` from it.

## 2. Check your repository

```sh
cd ~/code/my-app
wt-doctor
```

```text
system
  ok    macOS 15.5
  ok    /usr/bin/python3 can call clonefile(2)
  ok    wt-setup-deps is on PATH

repository /Users/me/code/my-app
  ok    on APFS
  ok    (root): yarn 1, node_modules installed in main checkout
  info  no linked worktrees yet

all good
```

Fix anything marked `warn` or `fail` before going on. The usual one is
"no node_modules in main checkout": run `yarn install` (or `npm install`) in
the main checkout. That copy is what every worktree clones from.

## 3. Create a worktree

```sh
wt-new ../my-app-feature
```

That runs `git worktree add -b my-app-feature ../my-app-feature`, then
`wt-setup-deps`, which:

1. copies files listed in `.worktreeinclude` (see step 5),
2. clones every `node_modules` folder from the main checkout (~15–30 s),
3. runs `yarn install` / `npm install` to bring over any packages that differ
   on this branch. Packages that didn't change are skipped.

The worktree is ready to run, test and build.

## 4. See what it really costs

`du` says the worktree is as big as a full install:

```sh
$ du -sh ../my-app-feature/node_modules
4.3G    ../my-app-feature/node_modules
```

That's because `du` counts cloned files at full size. Ask APFS instead:

```sh
$ apfs-private-size ../my-app-feature/node_modules
   4.35G logical     0.21G private  ../my-app-feature/node_modules
```

"Private" is the disk only this worktree uses, and what deleting it would
free. The rest is shared with the main checkout.

## 5. Bring along `.env` and other ignored files

A new worktree only has files tracked by git. List the ignored files it also
needs in `.worktreeinclude` at the root of the main checkout, in gitignore
syntax:

```gitignore
.env
apps/web/.env.local
**/generated-schema.json
```

`wt-setup-deps --include` copies them (as clones) into each new worktree, and
never overwrites a file that's already there. Claude Code uses the same file
name and format, so you may already have one.

## 6. Hook it into your tools

Creating worktrees by hand with `wt-new` works anywhere. If an app or agent
creates them for you, tell it to run `wt-setup-deps`. Otherwise it will run a
full install, and you're back to gigabytes per worktree.

The command is the same everywhere, because it works on the current folder:

```sh
wt-setup-deps --include
```

### Claude Code

```sh
curl -fsSL https://raw.githubusercontent.com/tonywu0821/zero-cost-worktrees/main/install.sh | bash -s -- --claude-code
```

This registers a `WorktreeCreate` hook in `~/.claude/settings.json` (a backup
is kept as `settings.json.bak`). The hook replaces Claude Code's own
`git worktree add`: it creates `<repo>/.claude/worktrees/<name>` on branch
`worktree-<name>`, based on a freshly fetched default branch, then runs
`wt-setup-deps`. It applies to `claude --worktree` and to subagents with
`isolation: "worktree"`.

If you already have a `WorktreeCreate` hook, the installer leaves it alone;
add a `wt-setup-deps --include "<new worktree path>"` line to your own hook.

### Cursor

Create `.cursor/worktrees.json` in the repository:

```json
{
  "setup-worktree": ["wt-setup-deps --include"]
}
```

### Conductor

In `conductor.json` at the repository root:

```json
{
  "scripts": {
    "setup": "wt-setup-deps --include"
  }
}
```

Newer Conductor versions also read `scripts.setup` from
`.conductor/settings.toml`.

### T3 Code

Open the project's settings, add a script with the command
`wt-setup-deps --include`, and turn on **run on worktree create**.

### Anything else

Run `wt-setup-deps --include <path>` right after the tool creates the
worktree, or from inside it with no path. It exits 0 even when something goes
wrong (and logs why to stderr), so it can't break worktree creation.

If the app's PATH doesn't include `~/.local/bin`, use the full path:
`~/.local/bin/wt-setup-deps --include`.

## 7. Shrink worktrees you already have

Worktrees created before you set this up hold a full copy of everything.
Convert them:

```sh
wt-rededupe --dry-run ../my-app-*     # shows which folders would be reset
wt-rededupe ../my-app-*
```

For each worktree it deletes the `node_modules` folders and runs
`wt-setup-deps` again. Source files and uncommitted changes stay as they are.
It skips the main checkout and any worktree a process is running in, but stop
dev servers, test watchers and agents first: each worktree has no
`node_modules` for the minute it takes.

## Troubleshooting

**The disk didn't get any emptier after I deleted a worktree.**
Expected, if it was cloned: its files were shared, so there was little to
free. `apfs-private-size` tells you beforehand.

**My worktrees slowly got bigger again.**
Clones share blocks only while both copies stay the same. Reinstalling in
the main checkout (after pulling a new lockfile, say) gives it new files, and
the worktrees keep the old ones to themselves. Run `wt-rededupe` on them now
and then.

**A tracked file shows up as modified after setup.**
The install step runs your project's `postinstall` scripts, as any install
does. Some regenerate tracked files (for example MSW rewriting
`mockServiceWorker.js`). That isn't caused by cloning, and a plain
`yarn install` produces the same change. Revert it with `git checkout -- <file>`,
or skip the install with `--no-install` if the branch's lockfile matches the
main checkout.

**`wt-doctor` says a worktree is on another volume.**
Clones can't cross APFS volumes. Keep worktrees on the same disk as the main
checkout. An external drive, or a separate APFS volume, falls back to full
copies.

**I use pnpm or bun.**
Nothing to do: they already link packages from a shared store, so
`wt-setup-deps` skips them and the package manager's install is quick.

**Does it work on Linux?**
No. Linux filesystems with reflinks (btrfs, XFS) could do the same with
`cp --reflink`, but this project only supports macOS.

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/tonywu0821/zero-cost-worktrees/main/install.sh | bash -s -- --uninstall
```

Removes the commands and the Claude Code hook. Your worktrees are left as
they are.
