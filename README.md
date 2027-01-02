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

To keep the persistent **5 GB `$HOME` disk quota** focused on source code, **`nodetmp`** offloads reproducible dependencies, caches, and Git-ignored output to per-user storage under `/tmp`. On Cloud Shell it bind-mounts that storage at the original project paths. Applications see real directories: Node keeps its normal parent-module lookup, virtualenvs retain their original paths, and Docker source mounts include dependency submounts. Existing managed symlinks are migrated without deleting their contents. Supported storage layouts include Node, PHP/Composer, Python, Rust, Maven/Gradle, Go, Ruby/Bundler, .NET/NuGet, Terraform, Elixir, Dart/Flutter, Swift, Deno, CMake, and common frontend/serverless frameworks. Git worktrees under `.worktrees` are scanned too.

### Usage

- `nodetmp enforce [path]` (or `nmenforce`): Recursively prepares supported projects, including Git worktrees, migrates existing dependencies and ignored outputs, repairs managed paths, and offloads known caches. Use `--dry-run` to preview.
- `nodetmp link [path]` (or `nmlink`): Prepares dependencies and ignored outputs for one project at their original paths. Use `--dry-run` to preview.
- `nodetmp adopt [path]`: Explicitly converts existing user-owned `/tmp` dependency symlinks to managed mounts. Contents are copied; their external source store is retained for other consumers. Normal enforcement preserves these unmanaged links.
- `nodetmp install [npm options]` (or `npmi`): Prepares storage, then runs `npm install`. With bind mounts, plain `npm install` and `npm ci` work too. **With the symlink backend, use this command instead of them:** npm replaces a linked `node_modules` with a real directory in `$HOME`. If that happened, `nodetmp link` moves it back.
- `nodetmp venv` (or `pyvenv`): Creates an offloaded Python virtual environment.
- `nodetmp status [path]` (or `nmstatus`): Displays whether project targets are linked and how much temporary disk space they use.
- `nodetmp fix` (or `nmfix`): Scans for broken managed symlinks after container reboots and restores their targets, then reinstalls dependencies with npm, pnpm, Yarn or Bun (the lockfile decides), Composer, or pip. Add `--no-install` to skip that.
- `nodetmp scan [path]`: Audits all supported dependency locations and disk usage.
- `nodetmp clean [path]`: Unmounts or unlinks the managed paths of one project and removes their temporary data. Stop the project's processes first.
- `nodetmp prune [path]` (or `nmprune`): Offloads real dependency directories and ignored build and test outputs, removes unreferenced temporary dependency stores, prunes every superseded Codex package release, clears the NVM download cache, removes logs and ignored build outputs that could not be offloaded, and prunes Docker images unused by containers plus Docker build cache. Use `--dry-run` to preview local changes and Docker usage, or `--no-docker`, `--no-deps`, and `--no-binaries` to exclude a category. It also offloads the virtualenvs of Gemini plugins (`~/.gemini/config/plugins`, `~/.gemini/extensions`), and removes ignored PHPStan caches and stale Claude Code update downloads. When the disk is at least 80% full, it ends with the largest folders it left alone.
- `nodetmp prune --transcripts`: Also deletes Claude Code session transcripts of 10 MB or more, including their subagents. **This cannot be undone, and those sessions can no longer be resumed**, so write handover notes first and check `--dry-run --transcripts`. Running sessions, sessions used in the last day, tool output, and memory files are kept. Change the limit with `NODETMP_TRANSCRIPT_MIN_MB`.
- `nodetmp auto [path]`: Fast incremental enforcement for the current directory and manifest-bearing parents; it never performs a recursive home scan.
- `nodetmp prepare [path]`: Prepares mounts, restores dependencies when fingerprints or required files change, and runs configured readiness checks.
- `nodetmp run [path] -- command [args...]`: Runs `prepare`, loads the runtime/cache environment, and replaces itself with the service. Signals, arguments, and exit codes are preserved.
- `nodetmp doctor [path]`: Checks mount identity, permissions, dependency presence, and configured checks without installing dependencies.
- `nodetmp compose [args...]`: Prepares host mounts and the root project's optional restore recipe before invoking Docker Compose. Use the project's working directory and normal Compose flags.

`nodetmp` refuses to replace mounts and symlinks it does not manage, except known legacy dependency stores and broken links under `/tmp`. `enforce` leaves the links of other tools unchanged and continues. It never moves a directory that contains Git-tracked files, even force-added ones in an ignored directory. It treats `vendor`, `target` and `deps` as dependencies only next to their manifest, such as `composer.json`, `Cargo.toml` or `mix.exs`. Transfers are copied to a staging directory before the persistent original is removed, and a failed copy or mount stops the operation. Passwordless `sudo` is used for bind mounts and, when necessary, to remove copied files that a container owns. Per-project locks serialize migration, restoration, and cleanup.

Pruning keeps mounted output, dependency stores in use by projects, host mounts or Docker containers, current Codex releases, Claude Code versions that are running or still being installed, installed NVM runtimes, Docker images referenced by containers, and build directories not confirmed ignored by Git. If Docker cannot say which directories its containers use, unreferenced stores are kept.

`NODETMP_BACKEND=auto` selects bind mounts when passwordless root access is available and the system permits mounts; `NODETMP_BACKEND=bind` requires them. Elsewhere, symlinks are used; `NODETMP_BACKEND=symlink` selects them explicitly. Service startup checks require bind mounts. A mount failure never silently reports successful preparation. Set `NODETMP_STORE_DIR` to an absolute, dedicated storage root to override `/tmp/dev_tmp_store/$UID`.

The installer runs `nodetmp enforce`, and each boot runs `nodetmp fix --no-install` before Nginx and PostgreSQL start. Bash and Zsh have a directory-change hook; Bash also prepares paths during `cd`, before an `&&`-chained install runs, unless you already supplied your own `cd` function. Preparation errors are visible and retryable. The hook inspects only the current path and its parents and never installs packages. Set `NODETMP_AUTO_DISABLED=1` to disable it. Upgrade storage tooling alone with `bash scripts/install-storage.sh`; existing shell customizations are preserved.

**Offloaded directories do not survive a VM reset.** This includes ignored `logs`, `bin`, `obj` and `out` directories next to a project manifest. Keep files that you cannot rebuild elsewhere, or track them in Git.

A renamed project keeps its offloaded dependencies at the next `enforce` or `link`. With the symlink backend, npm workspaces and Composer autoloading keep working because the temporary store links back to the project's own files. Gemini plugin virtualenvs are always symlinks; after a reset they get an empty virtualenv, which their launchers fill.

After a Cloud Shell VM reset, `fix --no-install` and `enforce` recreate empty mounts or link targets without downloads. Run the install command (`npm ci`, `composer install`, `uv sync`, and so on) when you first need a project in the new session, or run `nmfix` to restore and install everything. For services, use `nodetmp run` as the service's startup command to restore dependencies before launch. Default restore adapters cover locked npm/pnpm/Yarn/Bun, Composer, uv, requirements-based Python, Bundler, Go modules, and Cargo fetch. Installed NVM runtimes are selected for noninteractive Node services, honoring `.nvmrc`; missing runtimes produce an error instead of a runtime download. Other stacks and build steps use an explicit project recipe.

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

### Claude Code `cloudshell` skill

`install.sh` copies `claude/skills/cloudshell` to `~/.claude/skills/cloudshell`. The skill tells Claude Code how to reclaim home storage with `nodetmp`, prune old Claude Code versions, and declutter Git worktrees. Its `scripts/worktrees.sh [--apply] [repo...]` fetches each repo under `~/work`, fast-forwards the local base branch (staging, develop, main, or master; override with `BASE=`), and removes clean worktrees already merged, rebased, or squash-merged into it. It runs as a dry run unless `--apply` is given.

### Transfers between instances: `shellsync`

`shellsync` connects Cloud Shell instances with rsync over Tailscale SSH. Both instances must be awake and on the same tailnet.

#### Continue on a new instance

On the new instance, install this environment and log in to Tailscale with a name of your choice. Open the link that it prints:

```bash
git clone https://github.com/flat-cloud/debian-dev-env.git ~/debian-dev-env
~/debian-dev-env/bin/shellsync join shell-two -n    # -n: also install the agent tools
```

The last line of its output is the command for the old instance. Run it there, first as a preview:

```bash
shellsync setup USER@shell-two            # Preview: sizes, projects, logins left out
shellsync setup --apply USER@shell-two    # Copy
```

Then close the programs on the old instance and run the second command again. It sends only the last changes, and you continue on the new one: `/resume` in Claude Code finds your sessions. To go back, run `shellsync setup` from the new instance.

| What | How it arrives |
| --- | --- |
| Settings of Claude Code (`~/.claude`, `~/.claude1`, `~/.claude2`), Codex, Gemini, Antigravity, Copilot, Git, `gh` and `htop`, with skills, plugins and memory | Newer files win. JSON settings are merged, and paths are changed to the other home directory. |
| Claude Code sessions, Codex and Gemini chats, Antigravity conversations | Newer files win. Databases are copied correctly while a program uses them. |
| Shell and prompt history | Merged by time. |
| Programs in `~/.local/bin` | Copied where they are missing. |
| Projects: directories in your home, or one level below, such as `~/work/app` | Copied with Git history, worktrees, uncommitted work and `.env` files. Install dependencies again there. |
| Logins and SSH keys | Only with `--logins`, and only where they are missing. |

- **Projects that exist on both sides** are updated, including deletions, only if the copy there came from `shellsync setup` and nothing changed in it since. Otherwise the project stays as it is, and the output names it. To replace such a copy, move it away there first.
- **Do not continue the same session or conversation on both sides.** The newer file wins as a whole.
- **Logins**: without `--logins`, files such as `~/.claude/.credentials.json`, `~/.config/gh/hosts.yml` and `~/.ssh` stay here, and so do keys in the `env` and `headers` of JSON settings. The output lists them. Keys at other places are copied: in `.env` files and Git remotes of projects, in command arguments and URLs of MCP servers, in `~/.codex/config.toml`, in shell history and in transcripts. Use `setup` only between instances that you control. Some programs renew their login from time to time, which can end the copy on the other side; log in there again.
- **Not copied**: caches, logs, dependencies, other hidden directories, and files directly in your home. Add more at the end of the command: `shellsync setup USER@shell-two ~/.config/nvim`. `~/.tailscale` is never copied, because it holds the machine's private identity.
- Text inside transcripts and Antigravity databases keeps the old paths. This matters only if the home directories differ.

#### Copy single directories

Without `join`, run `sudo tailscale up --ssh` once per instance to log in, then `tailscale set --hostname=<unique-name>`, and install `rsync`.

```bash
shellsync ~/work/app/ USER@shell-two:work/app/            # Preview
shellsync --apply ~/work/app/ USER@shell-two:work/app/    # Copy
shellsync --apply ~/work/ USER@shell-two:work/ --include=.git    # Copy with Git history
shellsync --apply --claude-sessions USER@shell-two        # Copy only Claude Code sessions
```

These commands never delete files or overwrite newer ones at the destination. They skip `.git`, `node_modules`, `.venv`, `.next`, and links that point outside the source, such as `nodetmp` links. `--claude-sessions` copies sessions and project memory and renames the session folders for the other home directory. It does not copy logins, but transcripts contain everything that was pasted or printed in a session. Run `shellsync --help` for details.

If a connection fails:

- **It prints "Tailscale SSH requires an additional check".** Open the printed link and approve it while the command is still waiting. By default, Tailscale asks again after 12 hours. To stop the prompts, change `"action": "check"` to `"action": "accept"` in the SSH rule of your tailnet policy; every device that rule covers can then log in without a browser check.
- **Tailscale SSH is off, or `/var/log/tailscaled.log` says "no var root for ssh keys".** `tailscaled` was started without `--statedir`. On the affected instance, deploy the current `~/.customize_environment` with `install.sh`, then restart the daemon through it. This drops active Tailscale connections and also reruns the package setup:

  ```bash
  sudo pkill -x tailscaled; while pgrep -x tailscaled >/dev/null; do sleep 0.2; done
  sudo bash ~/.customize_environment
  sudo tailscale set --ssh
  ```

  Do not start it with `sudo tailscaled >/var/log/tailscaled.log`: your own shell opens the log file, not root, so it fails with "Permission denied".

### Database and volume backups: `dbbackup`

`dbbackup` backs up PostgreSQL, MySQL/MariaDB, SQLite, mounted volumes, or anything with a dump command. It stores the backups in Amazon S3, Cloudflare R2, Google Cloud Storage, Google Drive, any S3-compatible address, or any other rclone remote or path. It needs `rclone` and the client tools of the database.

```bash
sudo ~/.local/bin/dbbackup init app       # Create /etc/dbbackup/app.conf; every setting is explained in it
sudo ~/.local/bin/dbbackup install app    # Copy the tool to /usr/local/bin and schedule it with systemd
sudo systemctl start dbbackup-app         # Back up now
sudo dbbackup list app
sudo dbbackup restore app                 # Preview
sudo dbbackup restore --apply app         # Restore the latest backup, or add a name from the list
```

One job covers one database or one set of volumes. Create more jobs for more sources or destinations. Cloud Shell has no systemd: there, use the tool without `sudo` and start `dbbackup backup app` yourself.

A volume that is not mounted looks like an empty directory. List the volumes of the source and the destination in `MOUNTS`, and the job fails instead of storing an empty backup. `ENGINE=files` is not safe for the files of a running database; use the engine of that database.

**Restore behind a load balancer.** The backup is downloaded and tested first, so a damaged one never takes the node out. Then the node is drained, a safety copy of the current data goes to `pre-restore/`, the backup is restored, and the node returns after `CHECK_COMMAND` succeeds. If you stop it before the restore itself starts, the node returns unchanged. If the restore or the check fails, the node stays drained and its scheduled backups fail on purpose, so that broken data never replaces good backups. Restore again, or repair it and run `sudo dbbackup ready app`.

While the node is drained, the file `/var/lib/dbbackup/app/drain` exists. Let the health check of your load balancer read it. With Nginx:

```nginx
location = /healthz {
    if (-f /var/lib/dbbackup/app/drain) { return 503; }
    return 200;
}
```

Set `DRAIN_SECONDS` longer than the load balancer needs to notice this. For a load balancer with an API, such as HAProxy, set `DRAIN_COMMAND` and `READY_COMMAND`. To add a new node, drain it before it joins: `sudo dbbackup drain app`, then `sudo dbbackup restore --apply --no-safety-copy app`. If several nodes share one database, `DRAIN_COMMAND` must drain all of them, and only one node needs the schedule.

Limits:

- The database itself must exist before a restore. PostgreSQL roles are not in the backup; create them first, or set `RESTORE_OPTIONS=(--no-owner --no-privileges)`.
- MySQL triggers, views and routines keep their owner (`DEFINER`). Restore them as that account or as an administrator; any other account fails halfway.
- Links in `DIRECTORIES` are stored as links, without the data that they point to.
- Tables and files that were created after the backup stay. Foreign keys and views that depend on a restored PostgreSQL table are removed from them.
- A failed PostgreSQL restore changes nothing. MySQL and `files` restores can stop halfway; the safety copy is the way back.
- Each run needs free space for one compressed backup in `/var/tmp`, or in `TMPDIR` if the config sets it.

### Serverless standby on AWS: `standby`

`standby` keeps a second copy of a web app on AWS for when its primary server fails. Amazon Route 53 checks the primary server and sends visitors to the copy during an outage, then back again when the server recovers. The primary server can be at any provider.

The app must keep its state in DynamoDB, or in another service that both copies can reach. The standby has no disk that lasts, and the database on a failed server is out of reach.

You need the [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) with a login, Docker, and a domain whose DNS is in Route 53. A delegated subdomain is enough.

```bash
standby init app                # Create ~/.config/standby/app.conf; every setting is explained in it
standby deploy app              # Build the standby and send it a test request; no traffic moves
standby activate app            # Preview the DNS changes
standby activate --apply app    # Turn on DNS failover
standby failover app            # Test it: move the visitors to the standby
standby failback app            # And return them
standby status app
```

`deploy` takes your image or Dockerfile as it is and adds the [Lambda Web Adapter](https://github.com/awslabs/aws-lambda-web-adapter). It finds the DNS zone, and creates the certificate, the health check, and the rights to your tables. Run it again after each release of the app; otherwise an outage shows visitors the old version. `deactivate --apply` restores the earlier DNS records, and `remove --apply` then deletes everything that `deploy` created.

| | `MODE=lambda` | `MODE=fargate` |
|---|---|---|
| Runs on | Lambda behind API Gateway | ECS, waiting at 0 tasks |
| Ready after the failure is found | In seconds | In minutes, while the tasks start |
| Cost while idle | Health check and a few hundred MB of images | The same, and a load balancer |
| Use it for | Most web apps | WebSockets, requests over 30 seconds or 6 MB, background work |

Route 53 finds a failure after three failed checks: 90 seconds, or 30 with `HEALTH_INTERVAL=10`. DNS caches add up to a minute. An HTTPS health check costs about $1 a month for a server on AWS and $2.75 elsewhere; the shorter interval adds $1 or $2 ([prices](https://aws.amazon.com/route53/pricing/), January 2027).

**With `dbbackup`.** Set `HEALTH_PATH` to the path that returns 503 while the node is drained. A restore then sends the visitors to the standby by itself. Set `DRAIN_SECONDS=180`, so that they have moved before the restore starts. With `MODE=fargate`, run `standby failover app` before the restore and `standby failback app` after it, because the tasks need minutes to start.

Limits:

- If the firewall of the server limits who can connect, allow the [Route 53 health checkers](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/route-53-ip-addresses.html). `activate` refuses to continue while they cannot reach the server.
- On Lambda, only `/tmp` is writable, and plain `http://` addresses do not work during an outage.
- The standby has no IPv6 address, so `activate` removes an IPv6 record of the domain.
- If the domain has CAA records, they must allow `amazon.com`, or the certificate is never issued.

### Development checks

Run the syntax checks and all tests, in parallel, before you commit. They need no network and never touch your real home directory or Docker:

```bash
./tests/run.sh
# The real mount test is skipped without passwordless sudo or npm. An image that
# already exists also tests Docker:
NODETMP_TEST_IMAGE=<image with node> bash tests/nodetmp_mount_test.sh
```
