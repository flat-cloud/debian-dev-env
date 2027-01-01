#!/usr/bin/env bash
# Incrementally prepare newly entered projects without rescanning all of $HOME.

_cloudshell_nodetmp_auto_run() {
    [[ "${NODETMP_AUTO_DISABLED:-0}" == 1 ]] && return 0
    [[ -n "${NODETMP_AUTO_RUNNING:-}" ]] && return 0
    [[ "${_cloudshell_nodetmp_last_pwd:-}" == "$PWD" ]] && return 0

    # Persistent quota protection is intended for repositories under $HOME.
    case "$PWD" in
        "$HOME"|"$HOME"/*) ;;
        *) return 0 ;;
    esac

    command -v nodetmp >/dev/null 2>&1 || return 0
    if NODETMP_AUTO_RUNNING=1 nodetmp auto "$PWD" >/dev/null; then
        _cloudshell_nodetmp_last_pwd="$PWD"
    else
        printf '%s\n' 'nodetmp: automatic storage preparation failed; run nodetmp doctor before starting services.' >&2
        return 1
    fi
}

case $- in
    *i*) ;;
    *) return 0 2>/dev/null || exit 0 ;;
esac

if [[ -n "${ZSH_VERSION:-}" ]]; then
    autoload -Uz add-zsh-hook
    add-zsh-hook -d chpwd _cloudshell_nodetmp_auto_run 2>/dev/null || true
    add-zsh-hook chpwd _cloudshell_nodetmp_auto_run
elif [[ -n "${BASH_VERSION:-}" ]]; then
    # PROMPT_COMMAND runs too late for `cd project && npm ci`. A successful cd
    # prepares storage synchronously. Respect an existing user-defined cd.
    if ! declare -F cd >/dev/null; then
        cd() {
            builtin cd "$@" || return
            _cloudshell_nodetmp_auto_run
        }
    fi
    if declare -p PROMPT_COMMAND 2>/dev/null | grep -q '^declare -a'; then
        if [[ " ${PROMPT_COMMAND[*]} " != *" _cloudshell_nodetmp_auto_run "* ]]; then
            PROMPT_COMMAND=(_cloudshell_nodetmp_auto_run "${PROMPT_COMMAND[@]}")
        fi
    elif [[ ";${PROMPT_COMMAND:-};" != *';_cloudshell_nodetmp_auto_run;'* ]]; then
        PROMPT_COMMAND="_cloudshell_nodetmp_auto_run${PROMPT_COMMAND:+;$PROMPT_COMMAND}"
    fi
fi

_cloudshell_nodetmp_auto_run
