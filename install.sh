#!/usr/bin/env bash
set -e

# Cloud Shell Environment Bootstrap Script
# Restores zsh, Oh My Zsh, Powerlevel10k, plugins, and custom dotfiles.

FORCE=false
INSTALL_PYTHON_TOOLS=false
INSTALL_NODE_TOOLS=false

show_help() {
    cat <<'EOF'
Usage: ./install.sh [options]

Options:
  -p, --python-tools  Install optional Python CLI tools
  -n, --node-tools    Install optional Node-based tokless tools
  -f, --force         Force reinstall selected tools and shell components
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

# If running as root or sudo is available, install required packages immediately
if command -v sudo >/dev/null 2>&1; then
    echo "⚡ Installing system packages immediately (zsh, jq, htop, fzf, ripgrep, tree, tmux, rsync)..."
    sudo apt-get update -q -y || true
    sudo apt-get install -q -y zsh jq htop fzf ripgrep tree python3-pip python3-venv tmux rsync || true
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
        python3 -m pip install --user --break-system-packages --force-reinstall uv pipx glances rich-cli httpie llm ruff tldr copier 2>/dev/null || python3 -m pip install --user uv pipx glances rich-cli httpie llm ruff tldr copier || true
    else
        echo "✅ Optional Python CLI tools are already installed."
    fi
else
    echo "⏭️ Skipping optional Python CLI tools; pass -p to install them."
fi


# 2. Oh My Zsh Installation
OMZ_DIR="$HOME_DIR/.oh-my-zsh"
if [ "$FORCE" = true ] && [ -d "$OMZ_DIR" ]; then
    echo "🗑️ Force option set. Re-cloning Oh My Zsh..."
    rm -rf "$OMZ_DIR"
fi

if [ ! -d "$OMZ_DIR" ]; then
    echo "✨ Cloning Oh My Zsh..."
    git clone https://github.com/ohmyzsh/ohmyzsh.git "$OMZ_DIR" || true
else
    echo "🔄 Updating Oh My Zsh..."
    (cd "$OMZ_DIR" && git pull --quiet || true)
fi

# 3. Custom Themes & Plugins
CUSTOM_DIR="${ZSH_CUSTOM:-$OMZ_DIR/custom}"

# Powerlevel10k Theme
P10K_DIR="$CUSTOM_DIR/themes/powerlevel10k"
if [ "$FORCE" = true ] && [ -d "$P10K_DIR" ]; then
    rm -rf "$P10K_DIR"
fi

if [ ! -d "$P10K_DIR" ]; then
    echo "🎨 Cloning Powerlevel10k theme..."
    git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$P10K_DIR" || true
else
    echo "🔄 Updating Powerlevel10k theme..."
    (cd "$P10K_DIR" && git pull --quiet || true)
fi

# zsh-autosuggestions Plugin
AUTOSUGGEST_DIR="$CUSTOM_DIR/plugins/zsh-autosuggestions"
if [ "$FORCE" = true ] && [ -d "$AUTOSUGGEST_DIR" ]; then
    rm -rf "$AUTOSUGGEST_DIR"
fi

if [ ! -d "$AUTOSUGGEST_DIR" ]; then
    echo "🔌 Cloning zsh-autosuggestions plugin..."
    git clone https://github.com/zsh-users/zsh-autosuggestions.git "$AUTOSUGGEST_DIR" || true
else
    echo "🔄 Updating zsh-autosuggestions plugin..."
    (cd "$AUTOSUGGEST_DIR" && git pull --quiet || true)
fi

# zsh-syntax-highlighting Plugin
SYNTAX_DIR="$CUSTOM_DIR/plugins/zsh-syntax-highlighting"
if [ "$FORCE" = true ] && [ -d "$SYNTAX_DIR" ]; then
    rm -rf "$SYNTAX_DIR"
fi

if [ ! -d "$SYNTAX_DIR" ]; then
    echo "🔌 Cloning zsh-syntax-highlighting plugin..."
    git clone https://github.com/zsh-users/zsh-syntax-highlighting.git "$SYNTAX_DIR" || true
else
    echo "🔄 Updating zsh-syntax-highlighting plugin..."
    (cd "$SYNTAX_DIR" && git pull --quiet || true)
fi

# 4. Copy/Link Dotfiles to $HOME
echo "📄 Deploying dotfiles to $HOME_DIR..."
for df in .zshrc .p10k.zsh .hushlogin .tmux.conf; do
    if [ -f "$SCRIPT_DIR/dotfiles/$df" ]; then
        deploy_file "$SCRIPT_DIR/dotfiles/$df" "$HOME_DIR/$df"
        echo "   -> Updated $df"
    fi
done

# Route disposable package caches to the ephemeral VM for Bash and Zsh.
echo "🗃️ Configuring ephemeral dependency caches..."
mkdir -p "$HOME_DIR/.config/cloudshell-env"
if [ -f "$SCRIPT_DIR/dotfiles/dependency-cache-env.sh" ]; then
    cp "$SCRIPT_DIR/dotfiles/dependency-cache-env.sh" \
        "$HOME_DIR/.config/cloudshell-env/dependency-cache-env.sh"
    chmod 644 "$HOME_DIR/.config/cloudshell-env/dependency-cache-env.sh"
fi
if ! grep -Fq '.config/cloudshell-env/dependency-cache-env.sh' "$HOME_DIR/.profile" 2>/dev/null; then
    printf '\n%s\n' \
        '# Keep disposable dependency caches off Cloud Shell persistent storage.' \
        'if [ -r "$HOME/.config/cloudshell-env/dependency-cache-env.sh" ]; then' \
        '    . "$HOME/.config/cloudshell-env/dependency-cache-env.sh"' \
        'fi' >> "$HOME_DIR/.profile"
fi



# 1c. Install nodetmp CLI tool
echo "🔗 Installing nodetmp CLI utility..."
mkdir -p "$HOME_DIR/.local/bin"
if [ -f "$SCRIPT_DIR/bin/nodetmp" ]; then
    cp "$SCRIPT_DIR/bin/nodetmp" "$HOME_DIR/.local/bin/nodetmp"
    chmod +x "$HOME_DIR/.local/bin/nodetmp"
    "$HOME_DIR/.local/bin/nodetmp" enforce "$HOME_DIR" || \
        echo "⚠️ nodetmp could not offload everything; continuing setup."
fi

# Install shellsync for transfers between Cloud Shell instances
if [ -f "$SCRIPT_DIR/bin/shellsync" ]; then
    cp "$SCRIPT_DIR/bin/shellsync" "$HOME_DIR/.local/bin/shellsync"
    chmod +x "$HOME_DIR/.local/bin/shellsync"
fi

# 1c-2. Claude Code skill for Cloud Shell storage management
if [ -d "$SCRIPT_DIR/claude/skills/cloudshell" ]; then
    echo "🧠 Installing Claude Code cloudshell skill..."
    mkdir -p "$HOME_DIR/.claude/skills"
    rm -rf "$HOME_DIR/.claude/skills/cloudshell"
    cp -r "$SCRIPT_DIR/claude/skills/cloudshell" "$HOME_DIR/.claude/skills/cloudshell"
    chmod +x "$HOME_DIR/.claude/skills/cloudshell/scripts/"*.sh
fi


# 1d. GitHub CLI Setup
if [ -n "$GH_TOKEN" ] || [ -n "$GITHUB_TOKEN" ]; then
    TOKEN="${GH_TOKEN:-$GITHUB_TOKEN}"
    echo "🐙 Setting up GitHub CLI authentication..."
    mkdir -p "$HOME_DIR/.config/gh"
    cat << EOF > "$HOME_DIR/.config/gh/hosts.yml"
github.com:
    oauth_token: $TOKEN
    git_protocol: https
EOF
    chmod 600 "$HOME_DIR/.config/gh/hosts.yml"
fi

# 1e. PostgreSQL Service Setup
echo "🐘 Starting PostgreSQL service and setting up dev database..."
if command -v service >/dev/null 2>&1; then
    sudo service postgresql start || true
    sudo -u postgres psql -c "CREATE USER postgres WITH SUPERUSER PASSWORD 'postgres';" 2>/dev/null || true
    sudo -u postgres createdb dev 2>/dev/null || true
fi

# 1f. Nginx Service Setup
echo "🌐 Starting Nginx web server..."
if command -v service >/dev/null 2>&1; then
    sudo service nginx start || true
fi

# 1g. Optional Node-based tokless tools for Claude Code, Codex, and Antigravity (agy)
if [ "$INSTALL_NODE_TOOLS" = true ]; then
    echo "⚡ Installing and wiring tokless (codegraph, context-mode, rtk, caveman, headroom, projectmem) for claude, codex, and antigravity..."
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL https://raw.githubusercontent.com/HoangP8/tokless/main/scripts/install.sh | bash -s -- --agents claude,codex,antigravity --yes || true
    fi
    if command -v tokless >/dev/null 2>&1; then
        tokless --agents claude,codex,antigravity --no-project || true
    fi
else
    echo "⏭️ Skipping optional Node-based tools; pass -n to install them."
fi

# 1h. Cloudflare Tunnel (cloudflared) Setup
echo "⚡ Installing Cloudflare Tunnel (cloudflared)..."
mkdir -p "$HOME_DIR/.local/bin"
curl -L -s https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -o "$HOME_DIR/.local/bin/cloudflared"
chmod +x "$HOME_DIR/.local/bin/cloudflared"
if command -v sudo >/dev/null 2>&1; then
    sudo cp "$HOME_DIR/.local/bin/cloudflared" /usr/local/bin/cloudflared 2>/dev/null || true
fi

echo "✅ Environment setup complete! Restart your shell or run 'zsh' to activate."
