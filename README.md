# Cloud Shell Custom Environment (`cloudshell-env`)

This repository locks in and automates the restoration of a personalized Linux/Cloud Shell terminal environment.

## 🌟 Included Configurations & Tools
- **Shell**: Zsh + Oh My Zsh
- **Theme**: Powerlevel10k (Lean / Pure style with instant prompt)
- **Plugins**: `git`, `zsh-autosuggestions`, `zsh-syntax-highlighting`
- **CLI Tools**: `jq`, `htop`, `fzf`, `ripgrep`, `tree`, `tmux`, `gh` (GitHub CLI)
- **Database**: `postgresql` (PostgreSQL 16 service & `psql` client)
- **Web Server**: `nginx` (Reverse proxy & web server)
- **AI Agent Optimization** (optional, `-n`): `tokless` (Unified token-saving suite for Antigravity `agy`: `rtk`, `caveman`, `codegraph`, `context-mode`)
- **Networking**: `cloudflared` (Cloudflare Tunnel CLI for instant HTTPS tunnels)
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
git clone https://github.com/flat-cloud/debian-dev-env.git -b cloudshell-config ~/cloudshell-env
cd ~/cloudshell-env
./install.sh
```

Optional language-tool bundles require explicit flags:

```bash
./install.sh -p       # Include Python CLI tools
./install.sh -n       # Include Node-based tokless tools
./install.sh -p -n    # Include both bundles
```

Use `-f` alongside the desired bundle flags to force a reinstall. A default run
does not install either optional bundle.

---

## 💡 How Cloud Shell Persistence Works

1. **Persistent `$HOME` vs Ephemeral Container**:
   - In Google Cloud Shell, your `$HOME` directory is mounted on persistent storage and preserved across restarts.
   - However, root system packages installed via `apt-get` outside `$HOME` reset whenever the container is recycled.

2. **Automated Package Restoration (`.customize_environment`)**:
   - Google Cloud Shell automatically executes `~/.customize_environment` as `root` in the background on container boot.
   - The included `.customize_environment` script automatically installs core system packages via `apt-get` on every boot. Optional user-space Python and Node bundles remain controlled by `install.sh -p` and `install.sh -n`.

3. **Silent Shell Handoff (`.bashrc`)**:
   - Cloud Shell defaults to launch `bash` on login. `install.sh` configures `~/.bashrc` to silently `exec zsh -l` whenever an interactive TTY session starts, seamlessly transitioning you into Zsh with Powerlevel10k.


---

## 💾 Saving Disk Space: `nodetmp` Utility

To keep the persistent **5 GB `$HOME` disk quota** focused on source code, **`nodetmp`** offloads reproducible dependencies, caches, and Git-ignored output to per-user storage under `/tmp`. On Cloud Shell it bind-mounts that storage at the original project paths. Applications see real directories: Node keeps its normal parent-module lookup, virtualenvs retain their original paths, and Docker source mounts include dependency submounts. Existing managed symlinks are migrated without deleting their contents. Supported storage layouts include Node, PHP/Composer, Python, Rust, Maven/Gradle, Go, Ruby/Bundler, .NET/NuGet, Terraform, Elixir, Dart/Flutter, Swift, Deno, CMake, and common frontend/serverless frameworks. Git worktrees under `.worktrees` are scanned too.

### Usage

- `nodetmp enforce [path]` (or `nmenforce`): Recursively prepares supported projects, including Git worktrees, migrates existing dependencies and ignored outputs, repairs managed paths, and offloads known caches. Use `--dry-run` to preview.
- `nodetmp link [path]` (or `nmlink`): Prepares dependencies and ignored outputs for one project at their original paths.
- `nodetmp adopt [path]`: Explicitly converts existing user-owned `/tmp` dependency symlinks to managed mounts. Contents are copied; their external source store is retained for other consumers. Normal enforcement preserves these unmanaged links.
- `nodetmp install` (or `npmi`): Prepares storage, then runs `npm install`.
- `nodetmp venv` (or `pyvenv`): Creates an offloaded Python virtual environment.
- `nodetmp status` (or `nmstatus`): Displays whether project targets are linked and how much temporary disk space they use.
- `nodetmp fix` (or `nmfix`): Scans for broken managed symlinks after container reboots and restores their targets.
- `nodetmp scan [path]`: Audits all supported dependency locations and disk usage.
- `nodetmp clean`: Unmounts managed project paths and removes their temporary data. Stop the project's processes before intentionally clearing their dependencies.
- `nodetmp prune [path]` (or `nmprune`): Offloads real dependencies and ignored build/test outputs, removes unreferenced temporary stores, prunes every superseded Codex package release, clears the NVM download cache, removes logs, and prunes Docker images unused by containers plus Docker build cache. Use `--dry-run` to preview local changes and Docker usage, or `--no-docker`, `--no-deps`, and `--no-binaries` to exclude a category.
- `nodetmp auto [path]`: Fast incremental enforcement for the current directory and manifest-bearing parents; it never performs a recursive home scan.
- `nodetmp prepare [path]`: Prepares mounts, restores dependencies when fingerprints or required files change, and runs configured readiness checks.
- `nodetmp run [path] -- command [args...]`: Runs `prepare`, loads the runtime/cache environment, and replaces itself with the service. Signals, arguments, and exit codes are preserved.
- `nodetmp doctor [path]`: Checks mount identity, permissions, dependency presence, and configured checks without installing dependencies.
- `nodetmp compose [args...]`: Prepares host mounts and the root project's optional restore recipe before invoking Docker Compose. Use the project's working directory and normal Compose flags.

`nodetmp` refuses to replace unmanaged mounts and symlinks, except known or broken dependency links under `/tmp`. Transfers are staged before persistent originals are removed; copy/mount failures stop preparation. Passwordless `sudo` is used for bind mounts and, when necessary, container-owned copied originals. Tracked files are protected even when force-added inside an ignored directory. Pruning skips mounted output and preserves stores referenced by host mounts or Docker containers. If Docker references cannot be inspected, orphan candidates are retained. Per-project locks serialize migration, dependency restoration, and cleanup.

`NODETMP_BACKEND=auto` selects bind mounts when passwordless root access is available; `NODETMP_BACKEND=bind` requires them. On unprivileged systems `NODETMP_BACKEND=symlink` retains the older, limited mode. Service startup checks require bind mounts. A mount failure never silently reports successful preparation. Set `NODETMP_STORE_DIR` to an absolute, dedicated storage root to override `/tmp/dev_tmp_store/$UID`.

The installer and boot customization run `nodetmp enforce` automatically. Boot restores mounts before starting Nginx/PostgreSQL. Bash and Zsh have a directory-change hook; Bash also prepares paths during `cd`, before an `&&`-chained install runs, unless you already supplied your own `cd` function. Preparation errors are visible and retryable. The hook inspects only the current path and its parents and never installs packages. Set `NODETMP_AUTO_DISABLED=1` to disable it. Upgrade storage tooling alone with `bash scripts/install-storage.sh`; existing shell customizations are preserved.

After a Cloud Shell VM reset, `enforce` recreates empty mounts without downloads. Use `nodetmp run` as the service's startup command to restore dependencies before launch. Default restore adapters cover locked npm/pnpm/Yarn/Bun, Composer, uv, requirements-based Python, Bundler, Go modules, and Cargo fetch. Installed NVM runtimes are selected for noninteractive Node services, honoring `.nvmrc`; missing runtimes produce an error instead of a runtime download. Other stacks and build steps use an explicit project recipe.

For example, a Node application can commit this `.nodetmp.json`:

```json
{
  "version": 1,
  "targets": ["dist-server"],
  "prepare": [["npm", "ci", "--no-audit"], ["npm", "run", "build"]],
  "ready": ["node_modules/.package-lock.json", "dist/index.html", "dist-server/index.js"],
  "check": [["node", "-e", "require.resolve('react')"]]
}
```

`targets` are immediate, Git-ignored directories without tracked files. `prepare` and `check` contain argument arrays, executed only by explicit `prepare`/`run`/`doctor`/`compose` commands, never by merely entering a repository. `ready` lists project-relative files that must be readable. A missing file, failed cached check, changed lockfile/configuration, changed Node runtime, or missing temporary stamp triggers restoration. Checks run at every startup; failure prevents launch. Builds are not automatically rerun for every source edit: run the project's build command or remove a declared ready output when a rebuild is needed.

```bash
nodetmp run ~/my-app -- node dist-server/index.js
nodetmp doctor ~/my-app
```

Use that command in your process manager with the project's owner as the service user and its absolute `nodetmp` path. For PM2, set `script` to `/home/USER/.local/bin/nodetmp`, `interpreter` to `none`, and `args` to `["run", "/home/USER/my-app", "--", "node", "dist-server/index.js"]`. For systemd, use the equivalent `ExecStart` and `User=USER`. Services must be able to traverse the original project path; bind mounts do not widen permissions or bypass `ProtectHome`. For systemd units with `PrivateTmp=yes`, expose just the offload store with `BindPaths=/tmp/dev_tmp_store/UID` after host boot enforcement has created it, so startup checks/cache paths see the same storage while the rest of `/tmp` remains private.

The cache setup is active in both login Bash and Zsh. It covers npm, pnpm, Yarn, Bun, pip/uv/Poetry/PDM, Composer, Go, Bundler, Gradle, Maven, NuGet, Cargo registries, Deno, Dart, Terraform plugins, C/C++ ccache, Playwright, Puppeteer, Cypress, and Docker Buildx client state without moving persistent configuration or credentials.

Docker image layers, BuildKit cache, containers, and named volumes live under this VM's ephemeral `/var/lib/docker`. Image-only services already carry their own dependencies. For development source binds, establish host mounts before container creation (`nodetmp compose up -d`); Docker's default recursive bind behavior includes them at the original container paths without exposing the private store. Containers already running before migration may need recreation to see new submounts. Use a project recipe with container-based install/check commands when native dependencies need the container's OS/ABI, or use image-installed dependencies/named volumes. A host install must not be assumed compatible with a different container OS.

Tools which delete a mounted directory itself (rather than its contents) receive `EBUSY`; use their content-only clean mode, `nodetmp clean` followed by preparation, or build within the container's writable layer. This prevents an installer from silently replacing an offloaded path with a home-disk directory.

### Development checks

Run the dependency-free regression suite before changing `nodetmp`:

```bash
bash -n bin/nodetmp install.sh lib/nodetmp-*.sh scripts/install-storage.sh dotfiles/.customize_environment dotfiles/nodetmp-auto.sh tests/*.sh
sh -n dotfiles/dependency-cache-env.sh
zsh -n dotfiles/.zshrc dotfiles/.p10k.zsh dotfiles/nodetmp-auto.sh
./tests/install_options_test.sh
./tests/nodetmp_test.sh
./tests/nodetmp_auto_test.sh
bash tests/storage_install_test.sh
# Requires passwordless sudo and installed Node/npm/Python. Optional image must
# already exist; the test creates only disposable mounts/containers, no pulls.
NODETMP_TEST_IMAGE=fathom:latest bash tests/nodetmp_mount_test.sh
```
