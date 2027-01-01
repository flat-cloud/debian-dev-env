#!/usr/bin/env bash
set -Eeuo pipefail
REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TASK_ROOT="$(mktemp -d /tmp/nodetmp-install-test.XXXXXX)"
trap 'case "$TASK_ROOT" in /tmp/nodetmp-install-test.*) rm -rf -- "$TASK_ROOT" ;; esac' EXIT
mkdir "$TASK_ROOT/home"
printf '# existing user configuration\n' >"$TASK_ROOT/home/.bashrc"
# The old side of the patch is the boot script that it is made for.
sed -n '/^---/d; s/^[- ]//p' "$REPO_ROOT/scripts/storage-boot.patch" >"$TASK_ROOT/home/.customize_environment"
printf '\n# user boot customization\n' >>"$TASK_ROOT/home/.customize_environment"
for attempt in 1 2; do
    env HOME="$TASK_ROOT/home" bash "$REPO_ROOT/scripts/install-storage.sh" --no-enforce
done
for profile in .profile .bashrc .zshrc; do
    [[ "$(grep -c 'Prepare storage before entering a project' "$TASK_ROOT/home/$profile")" == 1 ]]
    bash -n "$TASK_ROOT/home/$profile"
done
grep -q 'existing user configuration' "$TASK_ROOT/home/.bashrc"
grep -q 'storage_user=' "$TASK_ROOT/home/.customize_environment"
grep -q 'user boot customization' "$TASK_ROOT/home/.customize_environment"
# The current boot script restores storage itself and stays as it is.
cp "$REPO_ROOT/dotfiles/.customize_environment" "$TASK_ROOT/home/.customize_environment"
env HOME="$TASK_ROOT/home" bash "$REPO_ROOT/scripts/install-storage.sh" --no-enforce
cmp "$REPO_ROOT/dotfiles/.customize_environment" "$TASK_ROOT/home/.customize_environment"
env HOME="$TASK_ROOT/home" NODETMP_BACKEND=symlink "$TASK_ROOT/home/.local/bin/nodetmp" help >/dev/null
[[ -f "$TASK_ROOT/home/.local/lib/cloudshell-env/nodetmp-mounts.sh" ]]
[[ -f "$TASK_ROOT/home/.local/lib/cloudshell-env/nodetmp-runtime.sh" ]]
echo 'PASS: idempotent storage-only installation, installed libraries, preserved shell configuration'
