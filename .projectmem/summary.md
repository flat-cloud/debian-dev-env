# projectmem - debian-dev-env

_Last updated: 2026-12-22_

## Project purpose
This repository locks in and automates the restoration of a personalized Linux/Cloud Shell terminal environment.

## Recent issues
- [DONE] #0007 Tailscale SSH disabled: tailscaled started with --state in ~/.tailscale but no --statedir ("no var root for ssh keys") [dotfiles/.customize_environment] (fixed)
- [DONE] #0006 worktrees.sh --apply removes fresh worktrees with no commits, including ignored files such as .env [claude/skills/cloudshell/scripts/worktrees.sh:80] (fixed)
- [DONE] #0005 install.sh overwrites ~/.customize_environment and ~/.zshrc without backup; local additions are lost [install.sh:63] (fixed)
- [DONE] #0004 One unmanaged dependency symlink aborts the whole nodetmp enforce pass and install.sh [bin/nodetmp:329] (fixed)
- [DONE] #0003 copy_then_remove fails on read-only Go module cache; every later enforce and install.sh run aborts [bin/nodetmp:190] (fixed)
- [DONE] #0002 Test suite runs real docker image/builder prune --all before the docker stub is installed [tests/nodetmp_test.sh:199] (fixed)
- [DONE] #0001 nodetmp enforce/link moves Git-tracked vendor/ and target/ source to /tmp; lost on VM recycle [bin/nodetmp:132] (fixed)
- [DONE] #legacy_ec65 Legacy issue: fix(nodetmp): skip read-only project dirs and prune gopath (fixed)
- [DONE] #legacy_d097 Legacy issue: fix(config): disable zsh auto-handoff and tmux mouse mode (fixed)
- [DONE] #legacy_7fd5 Legacy issue: fix(zsh): restore powerlevel10k theme (fixed)

## Decisions
- Transfer files between Cloud Shell instances with bin/shellsync: rsync over Tailscale SSH, preview by default, no deletes, newer destination files kept [bin/shellsync]

## Notes
- feat(install): add --force flag and unattended tokless mode
- feat(zsh): re-enable zsh-autosuggestions with fg=244
- feat(zsh): restore full setup (p10k instant prompt, autosuggestions, syntax-highlighting)
- feat(storage): enforce ephemeral dependency storage
- feat(nodetmp): add prune, .next offload, and expanded caches
- feat: expand storage pruning and optionalize tool installs
- feat: add cloudshell Claude Code skill and Go build cache redirect
- feat: ensure nodetmp prune --dry-run and wire tokless/codegraph for claude, codex, and antigravity
- New feature: feat: add shellsync for transfers between Cloud Shell instances [install.sh]
- gotcha: git worktree repair in a copied repo follows absolute links and rewrites the ORIGINAL repo's worktrees if the old paths still exist; rewrite .git and gitdir files directly instead [git worktree]

## Key files
- `install.sh`
- `dotfiles/.customize_environment`
- `README.md`
- `bin/nodetmp`
- `dotfiles/.zshrc`
- `tests/nodetmp_test.sh`
- `claude/skills/cloudshell/scripts/worktrees.sh`
- `tests/install_deploy_test.sh`
- `claude/skills/cloudshell/SKILL.md`
- `dotfiles/.tmux.conf`
- `dotfiles/dependency-cache-env.sh`
- `worktrees.sh`
- `tests/worktrees_test.sh`
- `bin/shellsync`
- `tests/install_options_test.sh`
- `/.customize`
- `/.zshrc`
- `tests/shellsync_test.sh`
- `/.tailscale`
- `/var/log/tailscaled.log`

## Open questions
- None logged yet.
