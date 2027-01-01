#!/usr/bin/env bash
# Deploy only storage tooling; no runtime downloads or application restarts.
set -Eeuo pipefail
storage_repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
install -d -m 755 "$HOME/.local/bin" "$HOME/.local/lib/cloudshell-env" "$HOME/.config/cloudshell-env"
install -m 644 "$storage_repo"/lib/nodetmp-*.sh "$HOME/.local/lib/cloudshell-env/"
install -m 755 "$storage_repo/bin/nodetmp" "$HOME/.local/bin/nodetmp"
install -m 644 "$storage_repo/dotfiles/dependency-cache-env.sh" "$storage_repo/dotfiles/nodetmp-auto.sh" \
    "$HOME/.config/cloudshell-env/"

for storage_profile in "$HOME/.profile" "$HOME/.bashrc" "$HOME/.zshrc"; do
    if ! grep -Fq '.config/cloudshell-env/dependency-cache-env.sh' "$storage_profile" 2>/dev/null; then
        printf '\n' >>"$storage_profile"
        printf '%s\n' \
            '# Ephemeral dependency/cache storage (cloudshell-env).' \
            'if [ -r "$HOME/.config/cloudshell-env/dependency-cache-env.sh" ]; then' \
            '    . "$HOME/.config/cloudshell-env/dependency-cache-env.sh"' \
            'fi' >>"$storage_profile"
    fi
    if ! grep -Fq '.config/cloudshell-env/nodetmp-auto.sh' "$storage_profile" 2>/dev/null; then
        printf '\n' >>"$storage_profile"
        printf '%s\n' \
            '# Prepare storage before entering a project.' \
            'if [ -n "${BASH_VERSION:-}${ZSH_VERSION:-}" ] && [ -r "$HOME/.config/cloudshell-env/nodetmp-auto.sh" ]; then' \
            '    . "$HOME/.config/cloudshell-env/nodetmp-auto.sh"' \
            'fi' >>"$storage_profile"
    fi
done

# Older boot scripts restored storage only after starting the services. Patch
# those and keep the user's own edits; the current script needs no change.
if [[ -f "$HOME/.customize_environment" ]] && \
    ! grep -Eq 'storage_user=|nodetmp" fix --no-install' "$HOME/.customize_environment"; then
    if patch --dry-run --forward --silent "$HOME/.customize_environment" "$storage_repo/scripts/storage-boot.patch"; then
        patch --forward --silent --no-backup-if-mismatch "$HOME/.customize_environment" "$storage_repo/scripts/storage-boot.patch"
    else
        echo 'nodetmp: custom boot script differs; automatic boot migration skipped. Use nodetmp run for startup restoration.' >&2
    fi
fi

if [[ "${1:-}" != --no-enforce ]]; then
    "$HOME/.local/bin/nodetmp" enforce "$HOME"
fi
