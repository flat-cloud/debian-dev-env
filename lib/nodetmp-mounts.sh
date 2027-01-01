# shellcheck shell=bash
# Sourced by nodetmp. Bind mounts preserve real paths, relative workspace links,
# service access and recursive Docker source mounts without exposing the store.

select_backend() {
    case "$STORE_ROOT" in
        /|/tmp|/tmp/|"$HOME"|"$HOME"/|.|..|"")
            fail "unsafe temporary store root: $STORE_ROOT"; return 1 ;;
        /*) ;;
        *) fail "NODETMP_STORE_DIR must be an absolute dedicated directory"; return 1 ;;
    esac
    [[ "$(readlink -m -- "$STORE_ROOT")" == "$STORE_ROOT" ]] || {
        fail "temporary store root must be normalized and must not traverse symlinks: $STORE_ROOT"; return 1;
    }
    STORAGE_BACKEND="${NODETMP_BACKEND:-auto}"
    case "$STORAGE_BACKEND" in
        auto)
            # Root access is not enough: most containers forbid mounts.
            if command -v mountpoint >/dev/null && command -v flock >/dev/null && \
                mount_command unshare --mount true 2>/dev/null; then
                STORAGE_BACKEND=bind
            else
                STORAGE_BACKEND=symlink
            fi
            ;;
        bind|symlink) ;;
        *) fail "NODETMP_BACKEND must be auto, bind, or symlink"; return 1 ;;
    esac
}

store_has_mounts() {
    local root
    while IFS= read -r root; do
        printf -v root '%b' "$root"
        [[ "$root" == "$1" || "$root" == "$1"/* ]] && return 0
    done < <(findmnt --raw --noheadings --output FSROOT)
    return 1
}

load_container_bind_sources() {
    CONTAINER_BIND_SOURCES=()
    CONTAINER_REFERENCES_KNOWN=true
    command -v docker >/dev/null || return 0
    local -a docker_command=(docker) ids=()
    local raw_ids sources
    if ! docker info >/dev/null 2>&1; then
        if command -v sudo >/dev/null && sudo -n docker info >/dev/null 2>&1; then
            docker_command=(sudo -n docker)
        else
            CONTAINER_REFERENCES_KNOWN=false
            return 0
        fi
    fi
    raw_ids="$("${docker_command[@]}" ps -aq)" || { CONTAINER_REFERENCES_KNOWN=false; return 0; }
    [[ -n "$raw_ids" ]] || return 0
    mapfile -t ids <<<"$raw_ids"
    sources="$("${docker_command[@]}" inspect --format \
        '{{range .Mounts}}{{if eq .Type "bind"}}{{printf "%s\n" .Source}}{{end}}{{end}}' "${ids[@]}")" || {
        CONTAINER_REFERENCES_KNOWN=false; return 0;
    }
    [[ -z "$sources" ]] || mapfile -t CONTAINER_BIND_SOURCES <<<"$sources"
}

container_references_project() {
    local project="$1" store="$2" source
    for source in "${CONTAINER_BIND_SOURCES[@]}"; do
        [[ -n "$source" ]] || continue
        if [[ "$source" == "$store" || "$source" == "$store"/* || "$store" == "$source"/* || \
              "$source" == "$project" || "$source" == "$project"/* || "$project" == "$source"/* ]]; then
            return 0
        fi
    done
    return 1
}

remove_orphan_store() (
    local store="$1" project="$2" prepare_lock project_lock
    # Recheck after acquiring stable locks: another invocation may have
    # restored this project since the initial scan. Busy candidates can wait
    # for a later prune; never interrupt an install to reclaim their space.
    [[ "$project" == /* ]] || return 2
    mkdir -p -- "$STORE_ROOT/.locks" || return
    exec {prepare_lock}>"$STORE_ROOT/.locks/$(project_hash "$project").prepare" || return
    flock -xn "$prepare_lock" || return 2
    exec {project_lock}>"$STORE_ROOT/.locks/$(project_hash "$project").mount" || return
    flock -xn "$project_lock" || return 2
    [[ ! -d "$project" ]] || return 2
    store_has_mounts "$store" && return 2
    container_references_project "$project" "$store" && return 2
    remove_tree "$store"
)

mount_command() {
    if [[ "$EUID" == 0 ]]; then
        "$@"
    else
        sudo -n -- "$@"
    fi
}

is_mount() {
    [[ ! -L "$1" && -d "$1" ]] && mountpoint -q -- "$1"
}

is_bound_to() {
    is_mount "$1" && [[ "$1" -ef "$2" ]]
}

# True for a mount of any managed store, such as that of a renamed project.
is_store_mount() {
    is_mount "$1" && [[ -d "$STORE_ROOT" ]] && \
        [[ -n "$(find "$STORE_ROOT" -mindepth 2 -maxdepth 2 -samefile "$1" -print -quit 2>/dev/null)" ]]
}

is_project_mount() {
    local project_path="$1" target_name="$2" store
    is_mount "$project_path/$target_name" || return 1
    store="$(get_project_tmp_store "$project_path")" || return
    [[ "$project_path/$target_name" -ef "$store/$target_name" ]]
}

contains_mount() {
    # findmnt --submounts includes the enclosing filesystem when the argument
    # isn't itself a mountpoint; compare decoded paths instead.
    local target="$1" mounted
    while IFS= read -r mounted; do
        printf -v mounted '%b' "$mounted"
        [[ "$mounted" == "$target" || "$mounted" == "$target"/* ]] && return 0
    done < <(findmnt --raw --noheadings --output TARGET)
    return 1
}

bind_directory() {
    local source="$1" destination="$2" old_link=""

    if is_bound_to "$source" "$destination"; then
        echo "✅ Already mounted: $source"
        return 0
    fi
    if is_mount "$source"; then
        fail "refusing to replace an unmanaged mount: $source"
        return 2
    fi
    if [[ -L "$source" ]]; then
        old_link="$(readlink -- "$source")" || return
        if ! is_managed_target "$old_link" && ! is_legacy_ephemeral_target "$old_link"; then
            local resolved_link
            resolved_link="$(readlink -f -- "$source")" || return
            if [[ "${ADOPT_EPHEMERAL:-false}" != true || "$resolved_link" != /tmp/* || \
                  ! -d "$resolved_link" || ! -O "$resolved_link" ]]; then
                fail "refusing to replace unmanaged symlink: $source -> $old_link"
                return 2
            fi
            echo "nodetmp: adopting owned ephemeral link; preserving original store: $resolved_link"
        fi
        if [[ -e "$source" && ! -d "$source" ]]; then
            fail "refusing to migrate non-directory: $source"; return 1
        fi
    elif [[ -e "$source" && ! -d "$source" ]]; then
        fail "refusing to replace non-directory: $source"; return 1
    fi
    if [[ "$DRY_RUN" == true ]]; then
        echo "[dry-run] Would bind ephemeral storage at $source (from $destination)"
        return 0
    fi

    # Establish permission to mount before changing a persistent original.
    mkdir -p -- "$destination" || return
    local probe
    probe="$(mktemp -d "$STORE_ROOT/.mount-probe.XXXXXX")" || return
    if ! mount_command mount --bind "$destination" "$probe"; then
        rmdir -- "$probe"
        fail "bind mount unavailable; original left intact: $source (explicit NODETMP_BACKEND=symlink opts into limited compatibility)"
        return 1
    fi
    mount_command umount -- "$probe" || return
    rmdir -- "$probe" || return

    if [[ -n "$old_link" ]]; then
        if [[ -d "$source" && ! "$source" -ef "$destination" ]]; then
            # Preserve the legacy store: another project may still reference it.
            cp -a -- "$source/." "$destination/" || return
        fi
        rm -- "$source" || return
    elif [[ -d "$source" ]]; then
        contains_mount "$source" && { fail "nested mount prevents relocation: $source"; return 1; }
        # A directory left empty by an unmounted previous session must not
        # replace a populated store. Nonempty real directories are authoritative.
        if [[ -n "$(find "$source" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
            copy_then_remove "$source" "$destination" || return
        else
            rmdir -- "$source" || return
        fi
    fi
    mkdir -p -- "$source" || return
    if ! mount_command mount --bind "$destination" "$source"; then
        # Leave all data reachable even if the final mount fails.
        rmdir -- "$source" || return
        ln -s -- "$destination" "$source" || return
        fail "mount failed; data remains reachable through recovery symlink: $source"
        return 1
    fi
    is_bound_to "$source" "$destination" || { fail "mount identity verification failed: $source"; return 1; }
    echo "✅ Mounted: $source (ephemeral $destination)"
}

do_adopt() {
    [[ "$STORAGE_BACKEND" == bind ]] || { fail "adopt requires the bind backend"; return 1; }
    ADOPT_EPHEMERAL=true do_link "${1:-$PWD}"
}
