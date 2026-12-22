#!/usr/bin/env bash
# Exercises the rsync options between two local directories; needs no network.

set -Eeuo pipefail

readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly SHELLSYNC="$REPO_ROOT/bin/shellsync"
command -v rsync >/dev/null 2>&1 || { echo "SKIP: shellsync tests need rsync"; exit 0; }
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/shellsync-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

src="$TEST_ROOT/source dir"
dst="$TEST_ROOT/new parent/dest dir"
mkdir -p "$src/vendor" "$src/node_modules" "$src/.git" "$TEST_ROOT/outside"
printf 'SECRET\n' >"$src/.env"
printf 'source\n' | tee "$src/vendor/lib.go" "$src/node_modules/x" "$src/.git/HEAD" "$src/file" >/dev/null
ln -s file "$src/inner-link"
ln -s "$TEST_ROOT/outside" "$src/target"

if "$SHELLSYNC" "$src/" >/dev/null 2>&1; then fail "missing destination was accepted"; fi

"$SHELLSYNC" "$src/" "$dst/" | grep -q "Preview only" || fail "preview is not the default"
[[ ! -e "$dst" ]] || fail "preview copied files"

"$SHELLSYNC" --apply "$src/" "$dst/" >/dev/null
[[ -f "$dst/.env" && -f "$dst/vendor/lib.go" && -L "$dst/inner-link" ]] || fail "files were not copied"
[[ ! -e "$dst/node_modules" && ! -e "$dst/.git" ]] || fail "excluded directories were copied"
[[ ! -L "$dst/target" ]] || fail "link outside the source was copied"

printf 'newer work\n' >"$dst/file"
touch -d '+1 hour' "$dst/file"
printf 'extra\n' >"$dst/extra"
"$SHELLSYNC" --apply "$src/" "$dst/" --include=.git >/dev/null
[[ "$(<"$dst/file")" == "newer work" ]] || fail "newer destination file was overwritten"
[[ -f "$dst/extra" ]] || fail "destination-only file was deleted"
[[ -f "$dst/.git/HEAD" ]] || fail "--include=.git was ignored"

echo "PASS: shellsync tests"
