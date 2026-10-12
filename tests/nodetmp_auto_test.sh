#!/usr/bin/env bash

set -Eeuo pipefail

readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly AUTO_HOOK="$REPO_ROOT/dotfiles/nodetmp-auto.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/nodetmp-auto-test.XXXXXX")"
readonly TEST_ROOT
readonly TEST_HOME="$TEST_ROOT/home"
readonly TEST_BIN="$TEST_ROOT/bin"
readonly CALLS_FILE="$TEST_ROOT/calls"

cleanup() {
    case "$TEST_ROOT" in
        "${TMPDIR:-/tmp}"/nodetmp-auto-test.*) rm -rf -- "$TEST_ROOT" ;;
        *) echo "Refusing to clean unexpected test path: $TEST_ROOT" >&2 ;;
    esac
}
trap cleanup EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

mkdir -p -- "$TEST_HOME/project/src" "$TEST_BIN"
printf '{}\n' >"$TEST_HOME/project/package.json"

cat >"$TEST_BIN/nodetmp" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$NODETMP_AUTO_TEST_CALLS"
EOF
chmod +x "$TEST_BIN/nodetmp"

export AUTO_HOOK TEST_HOME CALLS_FILE
export NODETMP_AUTO_TEST_CALLS="$CALLS_FILE"
export PATH="$TEST_BIN:$PATH"

# Bash preserves an existing PROMPT_COMMAND array, registers the hook once,
# and suppresses duplicate calls while PWD is unchanged.
HOME="$TEST_HOME" bash --noprofile --norc -ic '
    cd -- "$TEST_HOME/project"
    existing_prompt_hook() { :; }
    PROMPT_COMMAND=(existing_prompt_hook)
    source "$AUTO_HOOK"
    source "$AUTO_HOOK"
    [[ "${PROMPT_COMMAND[0]}" == _cloudshell_nodetmp_auto_run ]]
    [[ "${PROMPT_COMMAND[1]}" == existing_prompt_hook ]]
    [[ "${#PROMPT_COMMAND[@]}" -eq 2 ]]
    _cloudshell_nodetmp_auto_run
' >/dev/null 2>&1 || fail "Bash array hook registration failed"

mapfile -t calls <"$CALLS_FILE"
[[ "${#calls[@]}" -eq 1 ]] || fail "Bash hook should run once for an unchanged directory"
[[ "${calls[0]}" == "auto $TEST_HOME/project" ]] || fail "Bash hook used the wrong path"

# The string form used by older Bash releases remains idempotent too.
: >"$CALLS_FILE"
HOME="$TEST_HOME" bash --noprofile --norc -ic '
    cd -- "$TEST_HOME/project/src"
    PROMPT_COMMAND="existing_prompt_hook"
    source "$AUTO_HOOK"
    source "$AUTO_HOOK"
    [[ "$PROMPT_COMMAND" == "_cloudshell_nodetmp_auto_run;existing_prompt_hook" ]]
' >/dev/null 2>&1 || fail "Bash string hook registration failed"

mapfile -t calls <"$CALLS_FILE"
[[ "${#calls[@]}" -eq 1 ]] || fail "Bash string hook should register and run once"
[[ "${calls[0]}" == "auto $TEST_HOME/project/src" ]] || fail "Bash string hook used the wrong path"

# Zsh's chpwd hook is also idempotent when the setup file is sourced again.
if command -v zsh >/dev/null 2>&1; then
    : >"$CALLS_FILE"
    HOME="$TEST_HOME" zsh -dfi -c '
        cd -- "$TEST_HOME/project"
        source "$AUTO_HOOK"
        source "$AUTO_HOOK"
        (( ${chpwd_functions[(Ie)_cloudshell_nodetmp_auto_run]} == 1 ))
    ' >/dev/null 2>&1 || fail "Zsh hook registration failed"

    mapfile -t calls <"$CALLS_FILE"
    [[ "${#calls[@]}" -eq 1 ]] || fail "Zsh hook should run once for an unchanged directory"
fi

# Users can disable automatic enforcement without modifying shell startup.
: >"$CALLS_FILE"
HOME="$TEST_HOME" NODETMP_AUTO_DISABLED=1 bash --noprofile --norc -ic '
    cd -- "$TEST_HOME/project"
    source "$AUTO_HOOK"
' >/dev/null 2>&1 || fail "disabled Bash hook failed to load"
[[ ! -s "$CALLS_FILE" ]] || fail "disabled hook should not call nodetmp"

# A compound Bash command must prepare the new path before running its next
# command, even though PROMPT_COMMAND has not fired yet.
: >"$CALLS_FILE"
HOME="$TEST_HOME" bash --noprofile --norc -ic '
    set -e
    builtin cd -- "$TEST_HOME"
    source "$AUTO_HOOK"
    cd -- "$TEST_HOME/project" && [[ "$(tail -n 1 "$CALLS_FILE")" == "auto $PWD" ]]
' >/dev/null 2>&1 || fail "compound cd command was not prepared synchronously"

# Failed preparation must remain visible and retryable; it must not mark the
# path as successfully prepared or allow an &&-chained install to proceed.
HOME="$TEST_HOME" bash --noprofile --norc -ic '
    builtin cd -- "$TEST_HOME"
    source "$AUTO_HOOK"
    nodetmp() { return 17; }
    if cd -- "$TEST_HOME/project" && touch "$TEST_HOME/should-not-run"; then exit 1; fi
    [[ ! -e "$TEST_HOME/should-not-run" ]]
    [[ "$_cloudshell_nodetmp_last_pwd" != "$PWD" ]]
' >/dev/null 2>&1 || fail "failed storage preparation was not propagated"

echo "PASS: nodetmp auto-hook tests"
