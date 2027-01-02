#!/usr/bin/env bash
# Runs the syntax checks, then every test file in parallel. Each test uses its
# own temporary home; nothing touches the real one, Docker, or the network. The
# mount test needs passwordless sudo and mounts only inside its own directory.

set -euo pipefail
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."

bash -n install.sh
for file in bin/nodetmp bin/shellsync bin/dbbackup bin/standby claude/skills/cloudshell/scripts/worktrees.sh dotfiles/.customize_environment \
    dotfiles/nodetmp-auto.sh lib/*.sh scripts/*.sh tests/*.sh; do
    bash -n "$file"
done
sh -n dotfiles/dependency-cache-env.sh
if command -v zsh >/dev/null 2>&1; then
    zsh -n dotfiles/.zshrc
    zsh -n dotfiles/.p10k.zsh
    zsh -n dotfiles/nodetmp-auto.sh
fi

logs="$(mktemp -d)"
trap 'rm -rf -- "$logs"' EXIT
tests=(tests/*_test.sh)
jobs=()
for file in "${tests[@]}"; do
    bash "$file" >"$logs/$(basename "$file")" 2>&1 &
    jobs+=("$!")
done
failed=0
for i in "${!tests[@]}"; do
    wait "${jobs[$i]}" || { failed=1; echo "FAILED: ${tests[$i]}"; }
    tail -n 20 "$logs/$(basename "${tests[$i]}")"
done
exit "$failed"
