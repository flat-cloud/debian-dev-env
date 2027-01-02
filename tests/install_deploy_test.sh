#!/usr/bin/env bash
# Runs the real installer against a temporary HOME with network and root stubbed. Git
# clones from local repositories.

set -Eeuo pipefail

readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/install-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

export HOME="$TEST_ROOT/home" NODETMP_STORE_DIR="$TEST_ROOT/store"
unset GH_TOKEN GITHUB_TOKEN ZSH_CUSTOM
mkdir -p "$HOME/project" "$HOME/external" "$TEST_ROOT/bin"
printf '#!/bin/sh\nexit 0\n' | tee "$TEST_ROOT/bin/docker" >"$TEST_ROOT/bin/ssh"
printf '#!/bin/sh\necho "$*" >>"%s/sudo-calls"\n' "$TEST_ROOT" >"$TEST_ROOT/bin/sudo"
# A root test run must not install packages either.
printf '#!/bin/sh\n[ "$*" = -u ] && echo 1000 || exec /usr/bin/id "$@"\n' >"$TEST_ROOT/bin/id"
cat >"$TEST_ROOT/bin/curl" <<'STUB'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
    [[ "$1" != -o ]] || : >"$2"
    shift
done
STUB
chmod +x "$TEST_ROOT/bin/"*
export PATH="$TEST_ROOT/bin:$PATH"
for name in sudo id docker curl ssh; do
    [[ "$(command -v "$name")" == "$TEST_ROOT/bin/$name" ]] || fail "$name is not stubbed"
done

git config --global user.name test
git config --global user.email test@example.invalid
git config --global init.defaultBranch main
git config --global "url.file://$TEST_ROOT/remotes/.insteadOf" https://github.com/
for name in ohmyzsh/ohmyzsh romkatv/powerlevel10k zsh-users/zsh-autosuggestions zsh-users/zsh-syntax-highlighting; do
    remote="$TEST_ROOT/remotes/$name.git"
    git init -q "$remote"
    printf 'upstream\n' >"$remote/oh-my-zsh.sh"
    printf 'custom/\n' >"$remote/.gitignore"
    git -C "$remote" add -A
    git -C "$remote" commit -qm initial
done

printf 'my zshrc\n' >"$HOME/.zshrc"
printf 'my boot script\n' >"$HOME/.customize_environment"
cp "$REPO_ROOT/dotfiles/.p10k.zsh" "$HOME/.p10k.zsh"
# An unmanaged link makes nodetmp enforce report failure; setup must continue.
printf '{}\n' >"$HOME/project/package.json"
ln -s "$HOME/external" "$HOME/project/node_modules"

output="$(GH_TOKEN=first "$REPO_ROOT/install.sh" 2>&1)" || fail "installer aborted: $(tail -n 3 <<<"$output")"
[[ "$output" == *"Environment setup complete"* ]] || fail "installer did not finish"
[[ "${output##*Environment setup complete}" == *"nodetmp could not offload everything"* ]] || \
    fail "enforce failure is missing from the final summary"
grep -Fq "bash $HOME/.customize_environment" "$TEST_ROOT/sudo-calls" || fail "system setup did not run"

for name in .zshrc .customize_environment; do
    cmp -s "$REPO_ROOT/dotfiles/$name" "$HOME/$name" || fail "$name was not deployed"
done
[[ -x "$HOME/.local/bin/shellsync" ]] || fail "shellsync was not installed"
[[ "$("$HOME/.local/bin/shellsync" setup me@two 2>&1)" != *"profiles.py is missing"* ]] || fail "the shellsync helper was not installed"
[[ -x "$HOME/.local/bin/dbbackup" ]] || fail "dbbackup was not installed"
"$HOME/.local/bin/standby" init web >/dev/null || fail "standby was not installed"
[[ "$("$HOME/.local/bin/standby" status web 2>&1)" != *"templates are missing"* ]] || fail "the standby templates were not installed"
[[ "$(cat "$HOME"/.zshrc.bak.*)" == "my zshrc" ]] || fail ".zshrc was not backed up"
grep -q -- '--statedir="$ts_home/.tailscale"' "$HOME/.customize_environment" || \
    fail "tailscaled starts without --statedir, which disables Tailscale SSH"
[[ "$(cat "$HOME"/.customize_environment.bak.*)" == "my boot script" ]] || \
    fail ".customize_environment was not backed up"
! compgen -G "$HOME/.p10k.zsh.bak.*" >/dev/null || fail "identical file was backed up"

"$REPO_ROOT/install.sh" >/dev/null 2>&1 || fail "second install failed"
[[ "$(compgen -G "$HOME/.*.bak.*" | wc -l)" -eq 2 ]] || fail "second install created needless backups"

# The token file is private, and a later run keeps an existing login.
hosts="$HOME/.config/gh/hosts.yml"
assert_mode="$(stat -c %a "$hosts")"
[[ "$assert_mode" == 600 ]] || fail "GitHub token file has mode $assert_mode"
GH_TOKEN=second "$REPO_ROOT/install.sh" >/dev/null 2>&1
grep -q first "$hosts" || fail "existing GitHub login was overwritten"

# --force repairs tracked files but keeps the user's own plugins.
omz="$HOME/.oh-my-zsh"
mkdir -p "$omz/custom/plugins/mine"
printf 'broken\n' >"$omz/oh-my-zsh.sh"
"$REPO_ROOT/install.sh" --force >/dev/null 2>&1 || fail "forced install failed"
[[ "$(<"$omz/oh-my-zsh.sh")" == upstream ]] || fail "--force did not repair Oh My Zsh"
[[ -d "$omz/custom/plugins/mine" ]] || fail "--force deleted a custom plugin"

# --check finds drift and changes nothing.
printf 'edited\n' >>"$HOME/.zshrc"
snapshot() { find "$HOME" -printf '%p %s %T@\n' | sort; }
before="$(snapshot)"
if check_output="$("$REPO_ROOT/install.sh" --check)"; then fail "--check missed a changed file"; fi
[[ "$check_output" == *"Differs from this repository: ~/.zshrc"* ]] || fail "--check did not name the changed file"
[[ "$check_output" != *"~/.p10k.zsh"* ]] || fail "--check reported an unchanged file"
[[ "$(snapshot)" == "$before" ]] || fail "--check changed the home directory"

# Without a network, existing components stay, and each failure is listed.
mv "$TEST_ROOT/remotes" "$TEST_ROOT/remotes-gone"
rm -rf "$omz/custom/themes/powerlevel10k"
output="$("$REPO_ROOT/install.sh" --force 2>&1)" || fail "installer aborted without a network"
[[ -f "$omz/oh-my-zsh.sh" ]] || fail "failed --force removed Oh My Zsh"
[[ "${output##*Environment setup complete}" == *"Powerlevel10k could not be installed"* ]] || \
    fail "failed clone is missing from the final summary"

echo "PASS: install deploy tests"
