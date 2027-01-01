# Cloud Shell Custom Environment (`cloudshell-env`)

This repository locks in and automates the restoration of a personalized Linux/Cloud Shell terminal environment.

## 🌟 Included Configurations & Tools
- **Shell**: Zsh + Oh My Zsh
- **Theme**: Powerlevel10k (Lean / Pure style with instant prompt)
- **Plugins**: `git`, `zsh-autosuggestions`, `zsh-syntax-highlighting`
- **CLI Tools**: `jq`, `htop`, `fzf`, `ripgrep`, `tree`, `tmux`, `rsync`, `gh` (GitHub CLI)
- **Database**: `postgresql` (PostgreSQL 16 service & `psql` client)
- **Web Server**: `nginx` (Reverse proxy & web server)
- **AI Agent Optimization** (optional, `-n`): `tokless` (Unified token-saving suite for Antigravity `agy`: `rtk`, `caveman`, `codegraph`, `context-mode`)
- **Networking**: `cloudflared` (Cloudflare Tunnel CLI for instant HTTPS tunnels), `tailscale`
- **Python CLI Tools** (optional, `-p`): `uv`, `pipx`, `glances`, `rich-cli`, `httpie`, `llm`, `ruff`, `tldr`, `copier`
- **Environment**: GCP Vertex AI variables (`GOOGLE_GENAI_USE_VERTEXAI`, `GOOGLE_CLOUD_PROJECT`, `GOOGLE_CLOUD_LOCATION`)
- **Aliases**: `dev` -> `agy` (Antigravity Agent)

The Zsh configuration loads syntax highlighting after Powerlevel10k, caps highlighting work for large pasted commands, and uses a Cloud Shell-friendly gray palette. For emergency troubleshooting, start Zsh with highlighting disabled:

```bash
CLOUDSHELL_DISABLE_ZSH_HIGHLIGHTING=1 zsh -l
```

---

## ⚡ Quick Start / Installation

To restore or apply this configuration on any fresh Google Cloud Shell or Debian environment:

```bash
git clone https://github.com/flat-cloud/debian-dev-env.git ~/debian-dev-env
cd ~/debian-dev-env
./install.sh
./install.sh --check  # What is missing, outdated or broken? Changes nothing
```

You can run the installer again at any time; it installs what is missing and updates the shell components. A step that fails does not stop the others, and the last lines list every failure.

If a deployed dotfile or `~/.customize_environment` differs from the repository version, the installer first saves it as `<file>.bak.<timestamp>`. Put your own shell settings in `~/.zshrc.local`: `.zshrc` loads that file, and the installer never changes it.

If `GH_TOKEN` or `GITHUB_TOKEN` is set and `gh` has no login yet, the installer saves that token as its login.

Optional language-tool bundles require explicit flags:

```bash
./install.sh -p       # Include Python CLI tools
./install.sh -n       # Include Node-based tokless tools
./install.sh -p -n    # Include both bundles
```

Use `-f` alongside the desired bundle flags to force a reinstall. It also resets
Oh My Zsh, the theme and the plugins to their latest version, but keeps your own
additions in `~/.oh-my-zsh/custom`. A default run does not install either
optional bundle.

---

## 💡 How Cloud Shell Persistence Works

1. **Persistent `$HOME` vs Ephemeral Container**:
   - In Google Cloud Shell, your `$HOME` directory is mounted on persistent storage and preserved across restarts.
   - However, root system packages installed via `apt-get` outside `$HOME` reset whenever the container is recycled.

2. **Automated Package Restoration (`.customize_environment`)**:
   - Google Cloud Shell automatically executes `~/.customize_environment` as `root` in the background on container boot.
   - The included `.customize_environment` script first repairs the dependency links, then installs core system packages via `apt-get` and starts PostgreSQL, Nginx and Tailscale. `install.sh` runs the same script, so both give the same result. Optional user-space Python and Node bundles remain controlled by `install.sh -p` and `install.sh -n`.

3. **Starting Zsh**:
   - Cloud Shell starts `bash` on login, and the installer does not change that. Run `zsh`, or add this line to the end of `~/.bashrc` to switch every interactive terminal:

     ```bash
     [[ $- == *i* && -t 0 ]] && command -v zsh >/dev/null && exec zsh -l
     ```

4. **Local PostgreSQL**:
   - `psqldev` opens the `dev` database. Programs can connect to `postgresql://postgres:postgres@localhost/dev`. This password is set only on a server that the script has just installed, which listens on localhost. A server that already exists keeps its own logins.

---

## 💾 Saving Disk Space: `nodetmp` Utility

To prevent reproducible dependencies from consuming your persistent **5 GB `$HOME` disk quota**, this environment includes **`nodetmp`**. It offloads Node `node_modules`, Composer `vendor`, Python `.venv`, Rust `target`, and known package/browser caches to per-user storage under `/tmp`, then leaves symlinks in the project.

### Usage

- `nodetmp enforce [path]` (or `nmenforce`): Recursively finds supported projects and dependency links, safely moves dependency directories, repairs managed broken links, adopts known legacy ephemeral links, and migrates known caches. Use `--dry-run` to preview.
- `nodetmp link [path]` (or `nmlink`): Safely moves supported dependency directories for one project and replaces them with symlinks. Use `--dry-run` to preview.
- `nodetmp install [npm options]` (or `npmi`): Creates the `/tmp` symlink if missing, then runs `npm install`. **Use it instead of plain `npm install` and `npm ci`:** npm replaces a linked `node_modules` with a real directory in `$HOME`. If that happened, `nodetmp link` moves it back.
- `nodetmp venv` (or `pyvenv`): Creates an offloaded Python virtual environment.
- `nodetmp status [path]` (or `nmstatus`): Displays whether project targets are linked and how much temporary disk space they use.
- `nodetmp fix` (or `nmfix`): Scans for broken managed symlinks after container reboots and restores their targets, then reinstalls dependencies with npm, pnpm, Yarn or Bun (the lockfile decides), Composer, or pip. Add `--no-install` to skip that.
- `nodetmp scan [path]`: Audits all supported dependency locations and disk usage.
- `nodetmp clean [path]`: Removes only `nodetmp`-managed links and temporary data for one project.
- `nodetmp prune [path]` (or `nmprune`): Offloads real dependency directories, removes unreferenced temporary dependency stores, prunes every superseded Codex package release, clears the NVM download cache, removes logs and ignored `dist` builds, and prunes Docker images unused by containers plus Docker build cache. Use `--dry-run` to preview local changes and Docker usage, or `--no-docker`, `--no-deps`, and `--no-binaries` to exclude a category. It also offloads the virtualenvs of Gemini plugins (`~/.gemini/config/plugins`, `~/.gemini/extensions`), and removes ignored PHPStan caches and stale Claude Code update downloads. When the disk is at least 80% full, it ends with the largest folders it left alone.
- `nodetmp prune --transcripts`: Also deletes Claude Code session transcripts of 10 MB or more, including their subagents. **This cannot be undone, and those sessions can no longer be resumed**, so write handover notes first and check `--dry-run --transcripts`. Running sessions, sessions used in the last day, tool output, and memory files are kept. Change the limit with `NODETMP_TRANSCRIPT_MIN_MB`.

`nodetmp` refuses to replace or remove symlinks it does not manage, except known legacy dependency stores under `/tmp`, which enforcement safely migrates. It never moves a directory that contains Git-tracked files, and it treats `vendor` and `target` as dependencies only next to a `composer.json` or `Cargo.toml`. Transfers are copied to a staging directory before the persistent original is removed. Pruning keeps active dependency stores, current Codex releases, Claude Code versions that are running or still being installed, installed NVM runtimes, Docker images referenced by containers, and `dist` directories not confirmed ignored by Git. Set `NODETMP_STORE_DIR` to override its temporary storage root.

A renamed project keeps its offloaded dependencies at the next `enforce` or `link`. npm workspaces and Composer autoloading keep working, because the temporary store links back to the project's own files.

The installer runs `nodetmp enforce`, and each boot runs `nodetmp fix --no-install`. Existing real dependency directories are moved to `/tmp`; after a Cloud Shell VM reset, broken managed links are recreated with empty targets (Gemini plugins get an empty virtualenv, which their launchers fill). Enforcement never downloads packages. Run the install command (`npmi`, `composer install`, `uv sync`, and so on) when you first need a project in the new session. `nmfix` remains available when you explicitly want broken links restored and dependencies installed.

The cache setup is active in both login Bash and Zsh. It covers npm, pnpm, Yarn, Bun, pip, uv, Composer, Go build, Playwright, Puppeteer, and Cypress caches without moving persistent configuration or credentials.

### Claude Code `cloudshell` skill

`install.sh` copies `claude/skills/cloudshell` to `~/.claude/skills/cloudshell`. The skill tells Claude Code how to reclaim home storage with `nodetmp`, prune old Claude Code versions, and declutter Git worktrees. Its `scripts/worktrees.sh [--apply] [repo...]` fetches each repo under `~/work`, fast-forwards the local base branch (staging, develop, main, or master; override with `BASE=`), and removes clean worktrees already merged, rebased, or squash-merged into it. It runs as a dry run unless `--apply` is given.

### Transfers between instances: `shellsync`

`shellsync` copies files between Cloud Shell instances with rsync over Tailscale SSH. Both instances must be awake, on the same tailnet, and have `rsync` installed. Once per instance, run `sudo tailscale up --ssh` to log in, then `tailscale set --hostname=<unique-name>`.

```bash
shellsync ~/work/app/ USER@shell-two:work/app/            # Preview
shellsync --apply ~/work/app/ USER@shell-two:work/app/    # Copy
shellsync --apply ~/work/ USER@shell-two:work/ --include=.git    # Copy with Git history
shellsync --apply --claude-sessions USER@shell-two        # Copy Claude Code sessions
```

`--claude-sessions` copies sessions and project memory from `~/.claude`, `~/.claude1` and `~/.claude2`, and renames the session folders for the other home directory so `/resume` finds them. It does not copy logins, but transcripts contain everything that was pasted or printed in a session. To check a finished copy, run the same command without `--apply`: it lists only what is missing or older at the destination.

It never deletes files or overwrites newer ones at the destination. It skips `.git`, `node_modules`, `.venv`, `.next`, and links that point outside the source, such as `nodetmp` links. Run `shellsync --help` for details. Never copy `~/.tailscale` between instances; it holds the machine's private identity.

If a connection fails:

- **It prints "Tailscale SSH requires an additional check".** Open the printed link and approve it while the command is still waiting. By default, Tailscale asks again after 12 hours. To stop the prompts, change `"action": "check"` to `"action": "accept"` in the SSH rule of your tailnet policy; every device that rule covers can then log in without a browser check.
- **Tailscale SSH is off, or `/var/log/tailscaled.log` says "no var root for ssh keys".** `tailscaled` was started without `--statedir`. On the affected instance, deploy the current `~/.customize_environment` with `install.sh`, then restart the daemon through it. This drops active Tailscale connections and also reruns the package setup:

  ```bash
  sudo pkill -x tailscaled; while pgrep -x tailscaled >/dev/null; do sleep 0.2; done
  sudo bash ~/.customize_environment
  sudo tailscale set --ssh
  ```

  Do not start it with `sudo tailscaled >/var/log/tailscaled.log`: your own shell opens the log file, not root, so it fails with "Permission denied".

### Development checks

Run the syntax checks and all tests, in parallel, before you commit. They need no network and never touch your real home directory or Docker:

```bash
./tests/run.sh
```
