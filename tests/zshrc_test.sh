#!/usr/bin/env bash
# Checks the parts of .zshrc that do not need Oh My Zsh.

set -Eeuo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
command -v zsh >/dev/null 2>&1 || { echo "SKIP: zshrc tests need zsh"; exit 0; }
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/zshrc-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

export HOME="$TEST_ROOT/home" CLOUDSDK_CONFIG="$TEST_ROOT/gcloud"
unset CLOUDSDK_CORE_PROJECT CLOUDSDK_ACTIVE_CONFIG_NAME
mkdir -p "$HOME/.oh-my-zsh" "$CLOUDSDK_CONFIG/configurations" "$TEST_ROOT/bin"
: >"$HOME/.oh-my-zsh/oh-my-zsh.sh"
printf '#!/bin/sh\ntouch "%s/gcloud-ran"\n' "$TEST_ROOT" >"$TEST_ROOT/bin/gcloud"
chmod +x "$TEST_ROOT/bin/gcloud"
export PATH="$TEST_ROOT/bin:$PATH"
# -f skips the system files and the real startup files.
project() { zsh -fc "source '$REPO_ROOT/dotfiles/.zshrc'; print -r -- \"\$GOOGLE_CLOUD_PROJECT\""; }

[[ "$(GOOGLE_CLOUD_PROJECT=preset project)" == preset ]] || fail "a preset project was lost when gcloud has none"
printf 'work' >"$CLOUDSDK_CONFIG/active_config"
printf '[core]\naccount = me\nproject = my-project\n[compute]\nregion = here\n' \
    >"$CLOUDSDK_CONFIG/configurations/config_work"
[[ "$(GOOGLE_CLOUD_PROJECT=preset project)" == my-project ]] || fail "the active gcloud project was not used"
[[ ! -e "$TEST_ROOT/gcloud-ran" ]] || fail "shell startup ran gcloud"

printf 'alias dev=mine\n' >"$HOME/.zshrc.local"
[[ "$(zsh -fc "source '$REPO_ROOT/dotfiles/.zshrc'; alias dev")" == *mine* ]] || fail ".zshrc.local does not override"

echo "PASS: zshrc tests"
