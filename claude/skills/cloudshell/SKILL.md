---
name: cloudshell
description: Manage the limited Google Cloud Shell environment — a 4.8 GB persistent /home and a large /tmp that is wiped whenever the VM is recycled. Use whenever the user mentions disk space, "home is full", storage, cleanup, pruning, decluttering, node_modules/vendor/.venv bloat, caches, reinstalling tools after a Cloud Shell restart, broken dependency symlinks, stale or merged git worktrees, or syncing worktrees with the staging/main branch, even if they don't say "Cloud Shell".
---

# Cloud Shell storage management

Only `$HOME` (4.8 GB) persists. `/` and `/tmp` (~49 GB free) are recycled with
the VM. The strategy: keep source code and git data in home. Put everything
reproducible (dependencies, caches, build output) in `/tmp`. Reinstall it when
it disappears.

Existing tools do most of this. Reuse them and don't write new cleanup code:

| Tool | Does |
|------|------|
| `nodetmp` (`~/.local/bin/nodetmp`) | Moves `node_modules`, `vendor`, `.venv`, `target`, `.next` and package caches to `/tmp/dev_tmp_store/$UID` and leaves symlinks. Also repairs broken links and prunes builds and old binaries. Run `nodetmp help` for details. |
| `~/.customize_environment` | Cloud Shell runs this as root at each VM boot. It runs `nodetmp fix --no-install`, which recreates the `/tmp` targets of every managed project and cache link, and then reinstalls system packages (zsh, tailscale). Put new `apt` tools here. Do not install them by hand: a manual install is lost on the next VM recycle. Log: `/var/log/customize_environment`. |
| `scripts/worktrees.sh` (this skill) | Fetches, fast-forwards the local base branch, and removes clean worktrees whose work is already in the base branch. |

## Workflow

Run each step as a dry run first. Show the user what will go. Then apply.

1. **Measure.**
   `df -h ~ /tmp; du -xsh ~/.[!.]* ~/* 2>/dev/null | sort -rh | head -15`
   Use bash or `setopt nullglob` for the glob. In zsh, a glob with no match
   aborts the whole command.
2. **Offload dependencies.** Run `nodetmp enforce --dry-run`, then
   `nodetmp enforce`. `enforce` skips hidden directories except `.worktrees/`.
   For a worktree elsewhere, run `nodetmp enforce <worktree-path>` right after
   you create it, before `npmi` / `composer install`. Where `nodetmp status` shows
   links instead of mounts, do not use plain `npm install` or `npm ci`: npm
   replaces the link with a real directory in the persistent home. Use
   `nodetmp install [npm options]` (`npmi`). If it already happened, run
   `nodetmp link`. Ignored build output and `logs` directories are offloaded
   too, so they do not survive a VM reset.
3. **Prune.** Run `nodetmp prune --dry-run`, then `nodetmp prune`. The prune
   removes superseded Codex releases and old Claude Code versions (it keeps
   the target of `~/.local/bin/claude`), offloads real dependency dirs and
   caches that tools recreated in home, removes Python caches (`__pycache__`,
   `.pytest_cache`, `.mypy_cache`, `.ruff_cache`) and git-ignored `dist`,
   `build`, `coverage`, `.turbo`, `.parcel-cache` and PHPStan caches. It also
   offloads the `.venv` of Gemini plugins. Claude Code versions that are running
   or still downloading are kept. At 80% disk use or more, the prune ends with
   the largest folders it left alone: start there if little was reclaimed.
   The prune does not handle these:
   - Claude Code transcripts (`~/.claude*/projects`) are often the largest item.
     Only `nodetmp prune --transcripts` deletes them (10 MB or more per session,
     subagents included; running and recent sessions are kept). It cannot be
     undone. Ask first, show `nodetmp prune --dry-run --transcripts`, and write
     what is unfinished to a `handover-note.md` in each project's memory folder
     before you delete. Leave passwords and tokens out of the notes.
   - Ask before you delete these:
     - `~/.cache/huggingface`: models that the headroom proxy loads.
     - `~/.local/share/tokless`: the proxy runtime.
     - Tool binaries in `~/.local/bin` and `~/.gemini/bin`.
     - `.codegraph` indexes: they can be rebuilt, but not automatically.
4. **Declutter worktrees.**
   `~/.claude/skills/cloudshell/scripts/worktrees.sh [repo...]` (dry run)
   `~/.claude/skills/cloudshell/scripts/worktrees.sh --apply [repo...]`
   - The default repos are the git repos directly under `~/work`.
   - The default base is the first that exists of staging, develop, main and
     master, with `origin/` preferred. Override with `BASE=origin/staging`.
   - The script detects merge, rebase and squash merges.
   - The script never removes these worktrees: dirty, locked, outside `$HOME`
     (for example, another session's scratchpad), holding the base branch, or
     on a branch with no local commits of its own (fresh, or only checked out).
   - The script lists ignored files (such as `.env`) that go with a worktree.
     Show that list to the user before you run `--apply`.
   - The script prints the SHA of each deleted branch so the user can recover
     the branch.
   - For an unmerged worktree that is far behind base, suggest a rebase. Do not
     rebase it yourself.
5. **Verify.** Run `df -h ~` again. Report before and after.

For a quick overview of the whole setup, run `./install.sh --check` in
`~/debian-dev-env`. It changes nothing.

## After a VM recycle

Symptoms: `node_modules` and similar links point at missing `/tmp` paths, and
`npm`/`php`/`python` fail. The boot script normally repairs the links. If not,
run `nodetmp fix --no-install` (plain `nodetmp fix` also reinstalls), then reinstall in each project
(`npmi`, `composer install`, `pyvenv` / `uv sync`).

## Cache redirects

`~/.zshrc` and `~/.profile` source
`~/.config/cloudshell-env/dependency-cache-env.sh`. That file points the npm,
yarn, bun, pip, uv, composer, go-build, playwright, puppeteer and cypress caches
at `/tmp/dev_tmp_store/$UID/cache`. The source of truth is
`dotfiles/dependency-cache-env.sh` in `~/debian-dev-env`. If a new tool's cache
grows in `~/.cache`, add its cache-dir env var there and rerun `install.sh`.

Do not set `XDG_CACHE_HOME` in that file. The p10k instant prompt at the top of
`~/.zshrc` reads from the XDG cache before the file is sourced, so redirecting
it breaks instant prompt. `~/.cache/huggingface` stays in home on purpose: the
headroom proxy loads those models.
