#!/usr/bin/env bash

set -Eeuo pipefail

readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly WORKTREES="$REPO_ROOT/claude/skills/cloudshell/scripts/worktrees.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/worktrees-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

export HOME="$TEST_ROOT/home"
mkdir -p "$HOME/work/repo"
git config --global user.name test
git config --global user.email test@example.invalid
cd "$HOME/work/repo"
git init -q -b main
printf '.env\n' >.gitignore
git add -A
git commit -qm initial

for name in fresh ff merged squashed unmerged; do
    git worktree add -q "../$name" -b "$name"
done
git worktree add -q --detach ../detached
git worktree add -q --detach ../locked
git worktree lock ../locked
printf 'SECRET\n' | tee ../fresh/.env >../merged/.env
for name in ff merged squashed unmerged; do
    printf '%s\n' "$name" >"../$name/$name"
    git -C "../$name" add -A
    git -C "../$name" commit -qm "$name"
done
git merge -q --ff-only ff
git merge -q --no-ff -m merge merged
git merge -q --squash squashed >/dev/null
git commit -qm squashed

dry_output="$("$BASH" "$WORKTREES" 2>&1)"
[[ "$dry_output" != *fatal:* ]] || fail "dry run printed a Git error"
[[ "$dry_output" == *"keep (locked): $HOME/work/locked"* ]] || fail "locked detached worktree not recognized"
[[ "$dry_output" == *"keep (no commits of its own): $HOME/work/detached"* ]] || \
    fail "detached worktree not recognized"
[[ "$dry_output" == *"ignored files deleted with $HOME/work/merged: .env"* ]] || \
    fail "dry run does not list ignored files"
for name in fresh detached ff merged squashed unmerged; do
    [[ -d "../$name" ]] || fail "dry run removed $name"
done

"$BASH" "$WORKTREES" --help | grep -F -- "--apply" >/dev/null || fail "--help does not explain --apply"
if "$BASH" "$WORKTREES" --aply >/dev/null 2>&1; then fail "unknown option was accepted"; fi

# The option also counts after the repository.
"$BASH" "$WORKTREES" "$HOME/work/repo" --apply >/dev/null
for name in ff merged squashed; do
    [[ ! -e "../$name" ]] || fail "$name should have been removed"
done
for name in fresh detached locked unmerged; do
    [[ -d "../$name" ]] || fail "$name should have been kept"
done
[[ -f ../fresh/.env ]] || fail "ignored file in fresh worktree was lost"

echo "PASS: worktree tests"
