# shellcheck shell=bash
# Explicit startup integration. JSON commands are argv arrays, never eval'd.

load_project_config() {
    PROJECT_CONFIG="$1/.nodetmp.json"
    [[ -f "$PROJECT_CONFIG" ]] || { PROJECT_CONFIG=""; return 0; }
    command -v jq >/dev/null || { fail "jq is required for .nodetmp.json"; return 1; }
    jq -e '
      def strings: type == "array" and all(.[]; type == "string" and (contains("\u0000") | not));
      def commands: type == "array" and all(.[]; strings and length > 0 and .[0] != "");
      type == "object" and .version == 1
      and ((keys - ["version", "targets", "prepare", "check", "ready"]) | length == 0)
      and ((.targets // []) | strings)
      and ((.ready // []) | strings)
      and ((.prepare // []) | commands)
      and ((.check // []) | commands)
    ' "$PROJECT_CONFIG" >/dev/null || { fail "invalid .nodetmp.json: expected version 1 and targets/ready string arrays, prepare/check argv arrays"; return 1; }
    local path
    while IFS= read -r -d '' path; do
        case "/$path/" in
            //*|*/../*|*/./*|*/.git/*|*$'\n'*|*$'\r'*)
                fail "unsafe project-relative path in .nodetmp.json: $path"; return 1 ;;
        esac
    done < <(jq -j '(.targets // [])[], (.ready // [])[] | ., "\u0000"' "$PROJECT_CONFIG")
}

append_config_targets() {
    local project_path="$1" path
    load_project_config "$project_path" || return
    [[ -n "$PROJECT_CONFIG" ]] || return 0
    while IFS= read -r -d '' path; do
        if ! is_ignored_build_target "$project_path" "$path" || has_tracked_files "$project_path" "$path"; then
            fail "custom target must be Git-ignored and contain no tracked files: $project_path/$path"
            return 1
        fi
        # Nested targets would overlap mount lifecycles; explicitly offload the
        # shared parent or register the nested project instead.
        if [[ "$path" == */* ]]; then
            fail "custom targets must be immediate directories: $path"; return 1
        fi
        [[ " ${PROJECT_TARGETS[*]} " == *" $path "* ]] || PROJECT_TARGETS+=("$path")
    done < <(jq -j '(.targets // [])[] | ., "\u0000"' "$PROJECT_CONFIG")
}

runtime_environment() {
    local cache_env="$SCRIPT_DIR/../dotfiles/dependency-cache-env.sh"
    [[ -r "$cache_env" ]] || cache_env="$HOME/.config/cloudshell-env/dependency-cache-env.sh"
    [[ ! -r "$cache_env" ]] || source "$cache_env"
    export PATH="$HOME/.local/bin:$PATH"
    # Services don't read interactive startup files. Select an already installed
    # NVM runtime, honoring .nvmrc, without downloading runtimes at startup.
    if [[ -f "$PWD/package.json" && -r "$HOME/.nvm/nvm.sh" ]] && \
        { [[ -f "$PWD/.nvmrc" ]] || ! command -v node >/dev/null; }; then
        set +u
        source "$HOME/.nvm/nvm.sh" --no-use
        if [[ -f .nvmrc ]]; then nvm use --silent; else nvm use --silent default; fi
        local runtime_status=$?
        set -u
        [[ "$runtime_status" == 0 ]] || { fail "install the project's requested Node runtime first"; return 1; }
    fi
    [[ ! -d "$PWD/.venv/bin" ]] || export PATH="$PWD/.venv/bin:$PATH"
}

run_config_commands() {
    local stage="$1" row
    local -a argv=()
    while IFS= read -r row; do
        mapfile -d '' -t argv < <(jq -j '.[] | ., "\u0000"' <<<"$row")
        [[ "${#argv[@]}" -gt 0 ]] || continue
        echo "nodetmp: $stage: ${argv[0]}"
        "${argv[@]}" || return
    done < <(jq -c --arg stage "$stage" '.[$stage] // [] | .[]' "$PROJECT_CONFIG")
}

default_prepare() {
    local handled=false
    if [[ -f package.json ]]; then
        handled=true
        if [[ -f pnpm-lock.yaml ]]; then pnpm install --frozen-lockfile || return
        elif [[ -f yarn.lock ]]; then
            local yarn_major
            yarn_major="$(yarn --version)" || return
            if [[ "$yarn_major" == 1.* ]]; then yarn install --frozen-lockfile || return
            else yarn install --immutable || return; fi
        elif [[ -f bun.lock || -f bun.lockb ]]; then bun install --frozen-lockfile || return
        elif [[ -f package-lock.json || -f npm-shrinkwrap.json ]]; then npm ci --no-audit --no-fund || return
        else fail "package.json requires a lockfile or explicit .nodetmp.json prepare commands"; return 1; fi
    fi
    if [[ -f composer.json ]]; then
        handled=true
        [[ -f composer.lock ]] || { fail "composer.lock is required for automatic restore"; return 1; }
        composer install --no-interaction --prefer-dist || return
    fi
    if [[ -f uv.lock ]]; then
        handled=true
        uv sync --frozen || return
    elif [[ -f requirements.txt ]]; then
        handled=true
        [[ -x .venv/bin/python ]] || python3 -m venv "$PWD/.venv" || return
        .venv/bin/python -m pip install -r requirements.txt || return
    fi
    if [[ -f Gemfile.lock ]]; then handled=true; bundle install || return; fi
    if [[ -f go.mod ]]; then handled=true; go mod download || return; fi
    if [[ -f Cargo.lock ]]; then handled=true; cargo fetch --locked || return; fi
    if [[ "$handled" == false ]]; then
        fail "declare this stack's restore/build commands in .nodetmp.json (prepare)"; return 1
    fi
}

runtime_ready() {
    local path target
    if [[ -n "$PROJECT_CONFIG" ]]; then
        while IFS= read -r -d '' path; do
            [[ -e "$PWD/$path" && -r "$PWD/$path" ]] || return 1
        done < <(jq -j '(.ready // [])[] | ., "\u0000"' "$PROJECT_CONFIG")
    fi
    [[ ! -f package.json || -d node_modules ]] || return 1
    [[ ! -f composer.json || -r vendor/autoload.php ]] || return 1
    [[ ! -f requirements.txt || -x .venv/bin/python ]] || return 1
    # A missing/emptied volume must invalidate the stamp even if manifests
    # haven't changed. Framework output checks can be declared in ready/check.
    for target in node_modules vendor .venv; do
        [[ -d "$target" ]] || continue
        [[ -n "$(find "$target/" -mindepth 1 -maxdepth 1 -print -quit)" ]] || return 1
    done
}

runtime_fingerprint() {
    local path
    for path in .nodetmp.json package.json package-lock.json npm-shrinkwrap.json pnpm-lock.yaml \
        pnpm-workspace.yaml yarn.lock bun.lock bun.lockb .npmrc .yarnrc.yml .nvmrc \
        composer.json composer.lock pyproject.toml uv.lock requirements.txt Gemfile Gemfile.lock \
        go.mod go.sum Cargo.toml Cargo.lock; do
        [[ ! -f "$path" ]] || sha256sum -- "$path"
    done
    # Invalidate native dependency restores when the selected runtime changes.
    if [[ -f package.json ]]; then node --version || return; fi
}

verify_project_paths() {
    local project_path="$1" store target
    store="$(get_project_tmp_store "$project_path")" || return
    get_project_targets "$project_path" || return
    for target in "${PROJECT_TARGETS[@]}"; do
        has_tracked_files "$project_path" "$target" && continue
        if ! is_bound_to "$project_path/$target" "$store/$target"; then
            fail "service requires a bind mount at $project_path/$target; run with NODETMP_BACKEND=bind in the service's mount namespace"
            return 1
        fi
        [[ -r "$project_path/$target" && -x "$project_path/$target" ]] || {
            fail "service identity cannot access $project_path/$target"; return 1;
        }
    done
}

do_prepare() (
    local project_path store fingerprint stamp previous="" ready=false
    project_path="$(canonical_directory "${1:-$PWD}")" || return
    cd -- "$project_path" || return
    load_project_config "$project_path" || return
    runtime_environment || return
    mkdir -p -- "$STORE_ROOT/.locks" || return
    exec {prepare_lock}>"$STORE_ROOT/.locks/$(project_hash "$project_path").prepare" || return
    flock -x "$prepare_lock" || return
    do_link "$project_path" || return
    verify_project_paths "$project_path" || return
    store="$(get_project_tmp_store "$project_path")" || return
    ensure_project_store "$store" "$project_path" || return
    stamp="$store/.ready"
    fingerprint="$(runtime_fingerprint | sha256sum)" || return
    [[ ! -f "$stamp" ]] || IFS= read -r previous <"$stamp"
    if [[ "$previous" == "$fingerprint" ]] && runtime_ready; then
        if [[ -z "$PROJECT_CONFIG" ]] || run_config_commands check; then ready=true; fi
    fi
    if [[ "$ready" == false ]]; then
        rm -f -- "$stamp" || return
        if [[ -n "$PROJECT_CONFIG" ]] && jq -e '.prepare | length > 0' "$PROJECT_CONFIG" >/dev/null; then
            run_config_commands prepare || return
        else
            default_prepare || return
        fi
        verify_project_paths "$project_path" || return
        runtime_ready || { fail "restore completed but required dependency/output files are still missing"; return 1; }
        [[ -z "$PROJECT_CONFIG" ]] || run_config_commands check || return
    fi
    printf '%s\n' "$fingerprint" >"$stamp.next" || return
    mv -- "$stamp.next" "$stamp" || return
    echo "✅ Service dependencies ready: $project_path"
)

do_run() {
    local project_path="$PWD"
    if [[ "${1:-}" != -- ]]; then
        [[ $# -gt 0 ]] || { fail "usage: nodetmp run [path] -- command [args...]"; return 1; }
        project_path="$1"; shift
    fi
    [[ "${1:-}" == -- && $# -gt 1 ]] || { fail "usage: nodetmp run [path] -- command [args...]"; return 1; }
    shift
    project_path="$(canonical_directory "$project_path")" || return
    cd -- "$project_path" || return
    do_prepare "$project_path" || return
    runtime_environment || return
    # exec keeps normal signals/exit codes under PM2, systemd and supervisors.
    exec "$@"
}

do_doctor() {
    local project_path
    project_path="$(canonical_directory "${1:-$PWD}")" || return
    cd -- "$project_path" || return
    load_project_config "$project_path" || return
    runtime_environment || return
    verify_project_paths "$project_path" || return
    runtime_ready || { fail "missing dependency files; run nodetmp prepare '$project_path'"; return 1; }
    [[ -z "$PROJECT_CONFIG" ]] || run_config_commands check || return
    echo "✅ Original paths and runtime checks pass for uid $UID: $project_path"
}

do_compose() {
    # Establish mounts in the host namespace before Docker snapshots the source
    # tree. Do not print resolved Compose configuration: it may contain secrets.
    do_enforce "$PWD" --no-caches || return
    load_project_config "$PWD" || return
    if [[ -n "$PROJECT_CONFIG" ]]; then
        do_prepare "$PWD" || return
    fi
    docker compose "$@"
}
