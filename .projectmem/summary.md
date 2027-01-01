# projectmem - debian-dev-env

_Last updated: 2027-01-01_

## Project purpose
This repository locks in and automates the restoration of a personalized Linux/Cloud Shell terminal environment.

## Recent issues
- [DONE] #0017 mirror_project links in a store lead back to the project: linking dist fails, and a mount could use the home disk as storage [bin/nodetmp] (fixed)
- [DONE] #0016 Boot script: dependency links wait for apt, one bad package blocks all, amd64/noble/php8.3 hardcoded, postgres password statement never works [dotfiles/.customize_environment] (fixed)
- [DONE] #0015 .zshrc runs gcloud at every shell start (about 1.2 s) and overwrites GOOGLE_CLOUD_PROJECT with an empty value when no project is set [dotfiles/.zshrc:28] (fixed)
- [DONE] #0014 install.sh hides failures: always prints "complete"; --force deletes Oh My Zsh custom/; a failed cloudflared download aborts or installs an error page [install.sh] (fixed)
- [DONE] #0013 Store root follows TMPDIR, so a shell with TMPDIR set treats the links made at boot as unmanaged [bin/nodetmp STORE_ROOT] (fixed)
- [DONE] #0012 nodetmp fix runs npm in yarn/pnpm/bun projects and reports a failed virtualenv as restored [bin/nodetmp restore_managed_link] (fixed)
- [DONE] #0011 nodetmp clean ignores its arguments: "clean PATH" and "clean --help" both clean the current project [bin/nodetmp do_clean] (fixed)
- [DONE] #0010 enforce on a renamed project drops its offloaded dependencies and links an empty directory instead [bin/nodetmp link_directory] (fixed)
- [DONE] #0009 npm workspaces break after offloading: ../packages/x links in node_modules resolve inside the /tmp store [bin/nodetmp link_target] (fixed)
- [DONE] #0008 npm install/ci replaces the node_modules symlink with a real directory, so npmi and fix write packages to persistent home [bin/nodetmp do_install] (fixed)
- ...and 10 older fixed issues not shown (`pjm search`, or `get_issue(issue_id)` via MCP)

## Decisions
- Transfer files between Cloud Shell instances with bin/shellsync: rsync over Tailscale SSH, preview by default, no deletes, newer destination files kept [bin/shellsync]
- .customize_environment is the only list of system packages and services; install.sh runs it as root instead of keeping a second list [dotfiles/.customize_environment]
- nodetmp uses bind mounts where sudo and the system permit them, symlinks elsewhere (NODETMP_BACKEND). mirror_project and the npm namespace serve only symlinks; boot restores mounts with fix --no-install; Gemini plugin venvs always stay symlinks [bin/nodetmp]

## Notes
- feat(zsh): restore full setup (p10k instant prompt, autosuggestions, syntax-highlighting)
- feat(storage): enforce ephemeral dependency storage
- feat(nodetmp): add prune, .next offload, and expanded caches
- feat: expand storage pruning and optionalize tool installs
- feat: add cloudshell Claude Code skill and Go build cache redirect
- feat: ensure nodetmp prune --dry-run and wire tokless/codegraph for claude, codex, and antigravity
- New feature: feat: add shellsync for transfers between Cloud Shell instances [install.sh]
- gotcha: git worktree repair in a copied repo follows absolute links and rewrites the ORIGINAL repo's worktrees if the old paths still exist; rewrite .git and gitdir files directly instead [git worktree]
- New feature: feat: copy Claude Code sessions with shellsync --claude-sessions [tests/shellsync_test.sh]
- gotcha: npm 7 and later delete a symlinked node_modules ("Removing non-directory") and create a real directory; only --force skips that. Use nodetmp install, not plain npm install or npm ci [npm]

## Key files
- `install.sh`
- `dotfiles/.customize_environment`
- `bin/nodetmp`
- `README.md`
- `dotfiles/.zshrc`
- `tests/nodetmp_test.sh`
- `claude/skills/cloudshell/scripts/worktrees.sh`
- `tests/install_deploy_test.sh`
- `claude/skills/cloudshell/SKILL.md`
- `bin/shellsync`
- `dotfiles/.tmux.conf`
- `dotfiles/dependency-cache-env.sh`
- `worktrees.sh`
- `tests/worktrees_test.sh`
- `tests/shellsync_test.sh`
- `tests/install_options_test.sh`
- `/.zshrc`
- `/.customize`
- `/.tailscale`
- `/var/log/tailscaled.log`

## Open questions
- None logged yet.
