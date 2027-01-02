#!/usr/bin/env bash
set -euo pipefail

# Cloud Shell Environment Bootstrap Script
# Restores zsh, Oh My Zsh, Powerlevel10k, plugins, and custom dotfiles.

FORCE=false
INSTALL_PYTHON_TOOLS=false
INSTALL_NODE_TOOLS=false
CHECK_ONLY=false
WARNINGS=()

show_help() {
    cat <<'EOF'
Usage: ./install.sh [options]

Options:
  -p, --python-tools  Install optional Python CLI tools
  -n, --node-tools    Install optional Node-based tokless tools
  -f, --force         Force reinstall selected tools and shell components
  -c, --check         Report what is missing, outdated or broken; change nothing
  -h, --help          Show this help text

Python and Node tools are skipped unless their explicit flags are present.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -f|--force)
            FORCE=true
            ;;
        -p|--python-tools)
            INSTALL_PYTHON_TOOLS=true
            ;;
        -n|--node-tools)
            INSTALL_NODE_TOOLS=true
            ;;
        -c|--check)
            CHECK_ONLY=true
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            show_help >&2
            exit 2
            ;;
    esac
    shift
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOME_DIR="$HOME"

OMZ_DIR="$HOME_DIR/.oh-my-zsh"
CUSTOM_DIR="${ZSH_CUSTOM:-$OMZ_DIR/custom}"
P10K_DIR="$CUSTOM_DIR/themes/powerlevel10k"
AUTOSUGGEST_DIR="$CUSTOM_DIR/plugins/zsh-autosuggestions"
SYNTAX_DIR="$CUSTOM_DIR/plugins/zsh-syntax-highlighting"

# Report a problem now and again at the end, where it is not scrolled away.
warn() {
    WARNINGS+=("$1")
    echo "⚠️ $1" >&2
}

# Copy a config file, keeping a timestamped backup of a version that differs.
deploy_file() {
    local source="$1"
    local destination="$2"
    local backup
    if [ -e "$destination" ] && ! cmp -s "$source" "$destination"; then
        backup="$destination.bak.$(date +%Y%m%d%H%M%S)"
        cp -p "$destination" "$backup"
        echo "   -> Backed up existing $(basename "$destination") to $backup"
    fi
    cp "$source" "$destination"
}

# sync_repo <name> <GitHub repository> <directory>
sync_repo() {
    local name="$1"
    local url="https://github.com/$2.git"
    local directory="$3"
    if [ -d "$directory/.git" ] && [ "$FORCE" = true ]; then
        # Reset, not delete: Oh My Zsh keeps the user's own plugins in custom/.
        echo "🔄 Resetting $name..."
        git -C "$directory" fetch --quiet --depth=1 "$url" HEAD &&
            git -C "$directory" reset --quiet --hard FETCH_HEAD
    elif [ -d "$directory/.git" ]; then
        echo "🔄 Updating $name..."
        git -C "$directory" pull --quiet --ff-only
    else
        if [ -e "$directory" ] && [ "$FORCE" = true ]; then
            mv "$directory" "$directory.bak.$(date +%Y%m%d%H%M%S)"
        fi
        echo "✨ Cloning $name..."
        git clone --quiet --depth=1 "$url" "$directory"
    fi
}

check_result() {
    if [ "$1" = ok ]; then
        echo "  ✅ $2"
    else
        echo "  ❌ $2"
        WARNINGS+=("$2")
    fi
}

# Read-only health check.
run_check() {
    local used name path scan broken real
    local missing=()
    # Debian keeps nginx in a directory that is not on a normal user's PATH.
    local PATH="$PATH:/usr/sbin:/sbin"

    echo "🩺 Checking the environment; nothing is changed."
    used="$(df -Pk "$HOME_DIR" | awk 'NR == 2 { sub(/%/, "", $5); print $5 }')"
    if [ "$used" -lt 90 ]; then
        check_result ok "Home disk is ${used}% full"
    else
        check_result bad "Home disk is ${used}% full: run nodetmp prune --dry-run"
    fi

    for name in zsh git jq htop fzf rg tree tmux rsync gh psql nginx cloudflared tailscale; do
        command -v "$name" >/dev/null 2>&1 || missing+=("$name")
    done
    if [ "${#missing[@]}" -eq 0 ]; then
        check_result ok "System tools are installed"
    else
        check_result bad "Missing tools: ${missing[*]}: run ./install.sh"
    fi

    for path in "$OMZ_DIR" "$P10K_DIR" "$AUTOSUGGEST_DIR" "$SYNTAX_DIR"; do
        [ -d "$path/.git" ] || check_result bad "Missing shell component: $path: run ./install.sh"
    done

    while read -r name path; do
        if [ ! -e "$HOME_DIR/$path" ]; then
            check_result bad "Not installed: ~/$path: run ./install.sh"
        elif ! cmp -s "$SCRIPT_DIR/$name" "$HOME_DIR/$path"; then
            check_result bad "Differs from this repository: ~/$path: run ./install.sh"
        fi
    done <<'EOF'
dotfiles/.customize_environment .customize_environment
dotfiles/.zshrc .zshrc
dotfiles/.p10k.zsh .p10k.zsh
dotfiles/.tmux.conf .tmux.conf
dotfiles/dependency-cache-env.sh .config/cloudshell-env/dependency-cache-env.sh
dotfiles/nodetmp-auto.sh .config/cloudshell-env/nodetmp-auto.sh
lib/nodetmp-mounts.sh .local/lib/cloudshell-env/nodetmp-mounts.sh
lib/nodetmp-runtime.sh .local/lib/cloudshell-env/nodetmp-runtime.sh
bin/nodetmp .local/bin/nodetmp
bin/shellsync .local/bin/shellsync
lib/shellsync-profiles.py .local/lib/cloudshell-env/shellsync-profiles.py
bin/dbbackup .local/bin/dbbackup
bin/standby .local/bin/standby
lib/standby.yaml .local/lib/cloudshell-env/standby.yaml
lib/standby-watch.yaml .local/lib/cloudshell-env/standby-watch.yaml
claude/skills/cloudshell/SKILL.md .claude/skills/cloudshell/SKILL.md
claude/skills/cloudshell/scripts/worktrees.sh .claude/skills/cloudshell/scripts/worktrees.sh
EOF

    scan="$("$SCRIPT_DIR/bin/nodetmp" scan "$HOME_DIR")"
    broken="$(grep -c '^ \[BROKEN\]' <<<"$scan" || true)"
    real="$(grep -c '^ \[REAL\]' <<<"$scan" || true)"
    if [ "$broken" -eq 0 ]; then
        check_result ok "Dependency links work"
    else
        check_result bad "$broken broken dependency link(s): run nodetmp fix --no-install"
    fi
    [ "$real" -eq 0 ] || echo "  ℹ️ $real dependency folder(s) on the home disk: see nodetmp scan"

    if [ "${#WARNINGS[@]}" -eq 0 ]; then
        echo "✅ Everything is in order."
    else
        echo "❌ ${#WARNINGS[@]} problem(s) found."
        return 1
    fi
}

if [ "$CHECK_ONLY" = true ]; then
    run_check
    exit
fi

# Suppress Cloud Shell apt-get notice
mkdir -p "$HOME_DIR/.cloudshell" && touch "$HOME_DIR/.cloudshell/no-apt-get-warning"


echo "🚀 Starting Cloud Shell environment setup..."
if [ "$FORCE" = true ]; then
    echo "⚠️ Force mode enabled: force-reinstalling tools & dependencies."
fi

# 1. System Package Setup via .customize_environment
echo "📦 Setting up ~/.customize_environment for system packages..."
if [ -f "$SCRIPT_DIR/dotfiles/.customize_environment" ]; then
    deploy_file "$SCRIPT_DIR/dotfiles/.customize_environment" "$HOME_DIR/.customize_environment"
    chmod +x "$HOME_DIR/.customize_environment"
fi

# Packages, PostgreSQL, Nginx, cloudflared and Tailscale: the same script that
# Cloud Shell runs at boot.
echo "⚡ Installing system packages and starting services..."
if [ "$(id -u)" -eq 0 ]; then
    HOME="$HOME_DIR" bash "$HOME_DIR/.customize_environment" || warn "System setup is incomplete; see the messages above."
elif command -v sudo >/dev/null 2>&1; then
    sudo env HOME="$HOME_DIR" bash "$HOME_DIR/.customize_environment" || warn "System setup is incomplete; see the messages above."
else
    warn "Skipped system packages and services: this needs root or sudo."
fi

# 1b. Optional Python CLI Tools Setup
if [ "$INSTALL_PYTHON_TOOLS" = true ]; then
    echo "🐍 Installing optional Python CLI tools (uv, pipx, glances, rich-cli, httpie, llm, ruff, tldr, copier)..."
    PYTHON_TOOLS_READY=true
    for tool in uv pipx glances rich httpie llm ruff tldr copier; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            PYTHON_TOOLS_READY=false
            break
        fi
    done
    if [ "$FORCE" = true ] || [ "$PYTHON_TOOLS_READY" = false ]; then
        PIP_OPTIONS=(--user)
        if [ "$FORCE" = true ]; then
            PIP_OPTIONS+=(--force-reinstall)
        fi
        # Debian protects its Python from pip; old pip versions lack the option.
        if python3 -m pip install --help 2>/dev/null | grep -e --break-system-packages >/dev/null; then
            PIP_OPTIONS+=(--break-system-packages)
        fi
        python3 -m pip install "${PIP_OPTIONS[@]}" uv pipx glances rich-cli httpie llm ruff tldr copier || \
            warn "Some optional Python CLI tools could not be installed."
    else
        echo "✅ Optional Python CLI tools are already installed."
    fi
else
    echo "⏭️ Skipping optional Python CLI tools; pass -p to install them."
fi


# 2. Oh My Zsh Installation
sync_repo "Oh My Zsh" ohmyzsh/ohmyzsh "$OMZ_DIR" || \
    warn "Oh My Zsh could not be installed or updated. If $OMZ_DIR is damaged, use --force."

# 3. Custom Themes & Plugins. They live inside Oh My Zsh, so a clone before it
# exists would block its own installation.
if [ -f "$OMZ_DIR/oh-my-zsh.sh" ]; then
    sync_repo "Powerlevel10k theme" romkatv/powerlevel10k "$P10K_DIR" &
    P10K_JOB=$!
    sync_repo "zsh-autosuggestions plugin" zsh-users/zsh-autosuggestions "$AUTOSUGGEST_DIR" &
    AUTOSUGGEST_JOB=$!
    sync_repo "zsh-syntax-highlighting plugin" zsh-users/zsh-syntax-highlighting "$SYNTAX_DIR" &
    SYNTAX_JOB=$!
    wait "$P10K_JOB" || warn "Powerlevel10k could not be installed or updated."
    wait "$AUTOSUGGEST_JOB" || warn "zsh-autosuggestions could not be installed or updated."
    wait "$SYNTAX_JOB" || warn "zsh-syntax-highlighting could not be installed or updated."
fi

# 4. Copy/Link Dotfiles to $HOME
echo "📄 Deploying dotfiles to $HOME_DIR..."
for df in .zshrc .p10k.zsh .hushlogin .tmux.conf; do
    if [ -f "$SCRIPT_DIR/dotfiles/$df" ]; then
        deploy_file "$SCRIPT_DIR/dotfiles/$df" "$HOME_DIR/$df"
        echo "   -> Updated $df"
    fi
done

# 1c. nodetmp with its libraries, cache variables and directory hook. The script
# also works alone, to upgrade only these.
echo "🔗 Installing nodetmp and ephemeral storage setup..."
bash "$SCRIPT_DIR/scripts/install-storage.sh" || \
    warn "nodetmp could not offload everything; continuing setup."

# Install shellsync for transfers between Cloud Shell instances
if [ -f "$SCRIPT_DIR/bin/shellsync" ]; then
    mkdir -p "$HOME_DIR/.local/lib/cloudshell-env"
    cp "$SCRIPT_DIR/lib/shellsync-profiles.py" "$HOME_DIR/.local/lib/cloudshell-env/"
    cp "$SCRIPT_DIR/bin/shellsync" "$HOME_DIR/.local/bin/shellsync"
    chmod +x "$HOME_DIR/.local/bin/shellsync"
fi

# Install dbbackup for database and volume backups. It schedules nothing by itself.
if [ -f "$SCRIPT_DIR/bin/dbbackup" ]; then
    cp "$SCRIPT_DIR/bin/dbbackup" "$HOME_DIR/.local/bin/dbbackup"
    chmod +x "$HOME_DIR/.local/bin/dbbackup"
fi

# Install standby with its AWS templates. It deploys nothing by itself.
if [ -f "$SCRIPT_DIR/bin/standby" ]; then
    mkdir -p "$HOME_DIR/.local/lib/cloudshell-env"
    cp "$SCRIPT_DIR"/lib/standby*.yaml "$HOME_DIR/.local/lib/cloudshell-env/"
    cp "$SCRIPT_DIR/bin/standby" "$HOME_DIR/.local/bin/standby"
    chmod +x "$HOME_DIR/.local/bin/standby"
fi

# 1c-2. Claude Code skill for Cloud Shell storage management
if [ -d "$SCRIPT_DIR/claude/skills/cloudshell" ]; then
    echo "🧠 Installing Claude Code cloudshell skill..."
    mkdir -p "$HOME_DIR/.claude/skills/cloudshell/scripts"
    for file in SKILL.md scripts/worktrees.sh; do
        deploy_file "$SCRIPT_DIR/claude/skills/cloudshell/$file" "$HOME_DIR/.claude/skills/cloudshell/$file"
    done
    chmod +x "$HOME_DIR/.claude/skills/cloudshell/scripts/worktrees.sh"
fi


# 1d. GitHub CLI Setup
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -n "$TOKEN" ] && [ -s "$HOME_DIR/.config/gh/hosts.yml" ]; then
    echo "🐙 Keeping the existing GitHub CLI login."
elif [ -n "$TOKEN" ]; then
    echo "🐙 Setting up GitHub CLI authentication..."
    mkdir -p "$HOME_DIR/.config/gh"
    (umask 077 && cat >"$HOME_DIR/.config/gh/hosts.yml") <<EOF
github.com:
    oauth_token: $TOKEN
    git_protocol: https
EOF
fi

# 1g. Optional Node-based tokless tools for Claude Code, Codex, and Antigravity (agy)
if [ "$INSTALL_NODE_TOOLS" = true ]; then
    echo "⚡ Installing and wiring tokless (codegraph, context-mode, rtk, caveman, headroom, projectmem) for claude, codex, and antigravity..."
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL https://raw.githubusercontent.com/HoangP8/tokless/main/scripts/install.sh | bash -s -- --agents claude,codex,antigravity --yes || \
            warn "tokless could not be installed."
    fi
    if command -v tokless >/dev/null 2>&1; then
        tokless --agents claude,codex,antigravity --no-project || warn "tokless could not be wired to the agents."
    fi
else
    echo "⏭️ Skipping optional Node-based tools; pass -n to install them."
fi

if [ "${#WARNINGS[@]}" -gt 0 ]; then
    echo "⚠️ Environment setup complete, with ${#WARNINGS[@]} warning(s):"
    printf '   - %s\n' "${WARNINGS[@]}"
else
    echo "✅ Environment setup complete!"
fi
echo "Restart your shell or run 'zsh' to activate. Run './install.sh --check' at any time to check the setup."
