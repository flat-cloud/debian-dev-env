#!/usr/bin/env bash
# Runs the real installer against a temporary HOME with network, root and Git stubbed.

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
for name in sudo git docker; do
    printf '#!/bin/sh\nexit 0\n' >"$TEST_ROOT/bin/$name"
done
cat >"$TEST_ROOT/bin/curl" <<'STUB'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
    [[ "$1" != -o ]] || : >"$2"
    shift
done
STUB
chmod +x "$TEST_ROOT/bin/"*
export PATH="$TEST_ROOT/bin:$PATH"
for name in sudo git docker curl; do
    [[ "$(command -v "$name")" == "$TEST_ROOT/bin/$name" ]] || fail "$name is not stubbed"
done

printf 'my zshrc\n' >"$HOME/.zshrc"
printf 'my boot script\n' >"$HOME/.customize_environment"
cp "$REPO_ROOT/dotfiles/.p10k.zsh" "$HOME/.p10k.zsh"
# An unmanaged link makes nodetmp enforce report failure; setup must continue.
printf '{}\n' >"$HOME/project/package.json"
ln -s "$HOME/external" "$HOME/project/node_modules"

output="$("$REPO_ROOT/install.sh" 2>&1)" || fail "installer aborted: $(tail -n 3 <<<"$output")"
[[ "$output" == *"Environment setup complete"* ]] || fail "installer did not finish"
[[ "$output" == *"nodetmp could not offload everything"* ]] || fail "enforce failure was not reported"

for name in .zshrc .customize_environment; do
    cmp -s "$REPO_ROOT/dotfiles/$name" "$HOME/$name" || fail "$name was not deployed"
done
[[ -x "$HOME/.local/bin/shellsync" ]] || fail "shellsync was not installed"
[[ "$(cat "$HOME"/.zshrc.bak.*)" == "my zshrc" ]] || fail ".zshrc was not backed up"
grep -q -- '--statedir="$ts_home/.tailscale"' "$HOME/.customize_environment" || \
    fail "tailscaled starts without --statedir, which disables Tailscale SSH"
[[ "$(cat "$HOME"/.customize_environment.bak.*)" == "my boot script" ]] || \
    fail ".customize_environment was not backed up"
! compgen -G "$HOME/.p10k.zsh.bak.*" >/dev/null || fail "identical file was backed up"

"$REPO_ROOT/install.sh" >/dev/null 2>&1 || fail "second install failed"
[[ "$(compgen -G "$HOME/.*.bak.*" | wc -l)" -eq 2 ]] || fail "second install created needless backups"

echo "PASS: install deploy tests"
