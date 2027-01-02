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

# Session copy: a stub ssh runs the remote command in another home directory.
local_home="$TEST_ROOT/home/one"
remote_home="$TEST_ROOT/home/two.b"
encode() { printf '%s' "${1//[^a-zA-Z0-9]/-}"; }
mkdir -p "$TEST_ROOT/stubs" "$remote_home" "$local_home/.claude2/projects/-tmp-x" \
    "$local_home/.claude/projects/$(encode "$local_home")-work-app" \
    "$local_home/.claude/projects/$(encode "$local_home")2-other"
printf 'login\n' >"$local_home/.claude/.credentials.json"
for folder in "$local_home"/.claude*/projects/*/; do printf '{}\n' >"$folder/s.jsonl"; done
cat >"$TEST_ROOT/stubs/ssh" <<'STUB'
#!/usr/bin/env bash
while [[ "$1" == -* ]]; do [[ "$1" == -[loO] ]] && shift; shift; done
shift
export HOME="$REMOTE_HOME"
cd "$HOME" && exec sh -c "$*"
STUB
chmod +x "$TEST_ROOT/stubs/ssh"
sessions() { env HOME="$local_home" REMOTE_HOME="$remote_home" PATH="$TEST_ROOT/stubs:$PATH" "$SHELLSYNC" "$@"; }

sessions --claude-sessions me@two | grep -q "Preview only" || fail "session preview is not the default"
[[ ! -e "$remote_home/.claude" ]] || fail "session preview copied files"
sessions --apply --claude-sessions me@two >/dev/null
[[ -f "$remote_home/.claude/projects/$(encode "$remote_home")-work-app/s.jsonl" ]] || fail "session folder was not renamed"
[[ -f "$remote_home/.claude/projects/$(encode "$local_home")2-other/s.jsonl" ]] || fail "another home was renamed"
[[ -f "$remote_home/.claude2/projects/-tmp-x/s.jsonl" ]] || fail "session outside home was not copied"
[[ ! -e "$remote_home/.claude/.credentials.json" ]] || fail "Claude login was copied"

# Setup: moves an environment to the other home, and later back again.
rm -rf -- "$local_home" "$remote_home"
one="$local_home" two="$remote_home"
mkdir -p "$one" "$two"
setup() { # FROM TO OPTION...
    local from="$1" to="$2"
    shift 2
    env HOME="$from" REMOTE_HOME="$to" PATH="$TEST_ROOT/stubs:$PATH" "$SHELLSYNC" setup "$@" me@two
}
commit() { git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@example.com commit -qm "$2"; }
session=".claude/projects/$(encode "$one")-work-app/s.jsonl"
moved_session=".claude/projects/$(encode "$two")-work-app/s.jsonl"

mkdir -p "$one"/.claude/{cache,plugins/cache/p,file-history} "$one/$(dirname "$session")" "$one"/.gemini/{tmp/app/chats,antigravity-cli/conversations} \
    "$one"/.local/{bin,share/tool/1.0/bin} "$one"/{.tailscale,.ssh,.autohand} "$one/work/notes" "$two"/{.claude,.local/bin,work/mine}
chmod 700 "$one/.ssh"
cat >"$one/.claude/settings.json" <<JSON
{"hooks": "$one/.claude/hook.sh", "other": "${one}2/x", "env": {"GITHUB_TOKEN": "SECRET", "BASE": "x"}, "permissions": {"allow": ["Bash(ls)"]}}
JSON
echo '{"model": "there", "permissions": {"allow": ["Bash(pwd)"]}}' >"$two/.claude/settings.json"
touch -d '-1 hour' "$two/.claude/settings.json"
echo '{"oauthAccount": {"a": 1}, "machineID": "one", "theme": "dark"}' >"$one/.claude.json"
echo "{\"cwd\":\"$one/work/app\",\"text\":\"see $one/work/app\"}" >"$one/$session"
echo SECRET | tee "$one/.claude/.credentials.json" "$one/.tailscale/state" "$one/.ssh/id" "$one/.ssh/authorized_keys" "$one/.autohand/config.json" >/dev/null
echo data | tee "$one/.claude/cache/x" "$one/.claude/plugins/cache/p/x" "$one/.gemini/tmp/app/big" "$one/.gemini/tmp/app/chats/c.json" \
    "$one/work/loose" "$one/work/notes/n" >/dev/null
echo "$one/a" | tee "$one/.claude/CLAUDE.md" "$one/.claude/file-history/f" >/dev/null
printf ': 10:0;first\n: 30:0;for x\\\ndone\n' >"$one/.zsh_history"
printf ': 20:0;there\n' >"$two/.zsh_history"
touch "$two/.claude/a"$'\n'"b"
printf '#!/bin/sh\necho "%s"\n' "$one" >"$one/.local/share/tool/1.0/bin/tool"
chmod +x "$one/.local/share/tool/1.0/bin/tool"
ln -s "$one/.local/share/tool/1.0/bin/tool" "$one/.local/bin/tool"
git init -q "$one/work/app"
mkdir "$one/work/app/node_modules"
echo 1 | tee "$one/work/app/file" "$one/work/app/old" >"$one/work/app/node_modules/x"
echo node_modules >"$one/work/app/.gitignore"
commit "$one/work/app" first
git -C "$one/work/app" worktree add -q "$one/work/app-fix" -b fix
# A database that is open, with its last change only in the log.
python3 - "$one/.gemini/antigravity-cli/conversations/c.db" <<'PY' &
import sqlite3, sys, time
database = sqlite3.connect(sys.argv[1])
database.execute("pragma journal_mode=wal")
database.execute("create table t (x)")
database.execute("insert into t values (42)")
database.commit()
open(sys.argv[1] + ".ready", "w").close()
time.sleep(60)
PY
writer="$!"
trap 'kill "$writer" 2>/dev/null; rm -rf -- "$TEST_ROOT"' EXIT
for _ in {1..100}; do [[ ! -e "$one/.gemini/antigravity-cli/conversations/c.db.ready" ]] || break; sleep 0.1; done

find "$two" -printf '%p %s %T@\n' | sort >"$TEST_ROOT/before"
preview="$(setup "$one" "$two")"
[[ "$preview" == *"Projects to copy: work/app work/app-fix work/notes"* && "$preview" == *"Preview only"* ]] || fail "setup preview is wrong: $preview"
[[ "$preview" == *"env.GITHUB_TOKEN"* && "$preview" == *".credentials.json"* ]] || fail "setup does not name the logins it left out"
find "$two" -printf '%p %s %T@\n' | sort | cmp -s - "$TEST_ROOT/before" || fail "setup preview changed files"
[[ ! -e "$one/.local/state" ]] || fail "setup preview recorded a transfer"

setup "$one" "$two" --apply >/dev/null
! grep -rq SECRET "$two" || fail "a login was copied without --logins: $(grep -rl SECRET "$two")"
python3 - "$one" "$two" <<'PY' || fail "settings were not merged and adapted"
import json, sys
one, two = sys.argv[1:]
settings = json.load(open(two + "/.claude/settings.json"))
assert settings == {"hooks": two + "/.claude/hook.sh", "other": one + "2/x", "env": {"BASE": "x"}, "model": "there",
                    "permissions": {"allow": ["Bash(ls)", "Bash(pwd)"]}}, settings
assert json.load(open(two + "/.claude.json")) == {"theme": "dark"}
PY
[[ "$(<"$two/$moved_session")" == "{\"cwd\":\"$two/work/app\",\"text\":\"see $one/work/app\"}" ]] || fail "session was not adapted"
[[ "$(<"$two/.claude/CLAUDE.md")" == "$two/a" && "$(<"$two/.claude/file-history/f")" == "$one/a" ]] || fail "wrong files were adapted"
[[ -f "$two/.claude/plugins/cache/p/x" && ! -e "$two/.claude/cache" ]] || fail "wrong caches were skipped"
[[ -f "$two/.gemini/tmp/app/chats/c.json" && ! -e "$two/.gemini/tmp/app/big" ]] || fail "wrong Gemini files were copied"
[[ "$(<"$two/.zsh_history")" == ": 10:0;first"$'\n'": 20:0;there"$'\n'": 30:0;for x\\"$'\n'"done" ]] || fail "histories were not merged"
[[ "$("$two/.local/bin/tool")" == "$two" ]] || fail "program was not copied with its package"
[[ "$(python3 -c 'import sqlite3, sys; print(sqlite3.connect(sys.argv[1]).execute("select x from t").fetchone()[0])' \
    "$two/.gemini/antigravity-cli/conversations/c.db")" == 42 ]] || fail "open database was not copied completely"
[[ -f "$two/work/loose" && -f "$two/work/notes/n" && ! -e "$two/work/app/node_modules" && ! -e "$two/.shellsync-partial" ]] || fail "projects were not copied"
mv "$one" "$one.away" # The worktree must not depend on the old home.
[[ -z "$(git -C "$two/work/app" status --porcelain)" && "$(git -C "$two/work/app-fix" branch --show-current)" == fix ]] || fail "Git worktree is broken"
[[ "$(git -C "$two/work/app" worktree list --porcelain)" == *"$two/work/app-fix"* ]] || fail "repository does not know the worktree"
mv "$one.away" "$one"

again="$(setup "$one" "$two")"
[[ "$(grep -c ' 0 files ' <<<"$again")" == 4 && "$again" != *"Projects to"* ]] || fail "second setup is not empty: $again"

# Changes here arrive there, with deletions, and dependencies there stay.
mkdir "$two/work/app/node_modules"
echo there >"$two/work/app/node_modules/x"
git -C "$two/work/app" status >/dev/null
echo 2 >"$one/work/app/file"
rm "$one/work/app/old"
commit "$one/work/app" second
git -C "$one/work/app" pack-refs --all
setup "$one" "$two" --apply >/dev/null
[[ "$(<"$two/work/app/file")" == 2 && ! -e "$two/work/app/old" && -f "$two/work/app/node_modules/x" ]] || fail "project was not updated"
[[ "$(git -C "$two/work/app" rev-parse HEAD)" == "$(git -C "$one/work/app" rev-parse HEAD)" && -z "$(git -C "$two/work/app" status --porcelain)" ]] || \
    fail "Git state was not updated"
[[ -d "$two/work/mine" ]] || fail "a project that exists only there was deleted"
git -C "$two/work/app-fix" status >/dev/null || fail "update broke the worktree"

# Work there is never lost, and goes back when setup runs from there.
three="$TEST_ROOT/home/three"
mkdir -p "$three"
setup "$one" "$three" --apply >/dev/null
echo 3 >"$two/work/app/file"
commit "$two/work/app" third
[[ "$(setup "$one" "$two" --apply)" == *"stay as they are there"*"work/app work/app-fix"* && "$(<"$two/work/app/file")" == 3 ]] || fail "work there was overwritten"
echo '{"cwd":"x"}' >>"$two/$moved_session"
setup "$two" "$one" --apply >/dev/null
[[ "$(<"$one/work/app/file")" == 3 && -z "$(git -C "$one/work/app" status --porcelain)" && "$(wc -l <"$one/$session")" == 2 ]] || fail "work did not go back"
git -C "$one/work/app-fix" status >/dev/null || fail "the way back broke the worktree"
# An older copy, unchanged since its own transfer, must not replace newer work.
setup "$three" "$one" --apply >/dev/null
[[ "$(<"$one/work/app/file")" == 3 ]] || fail "an older copy replaced newer work"
setup "$one" "$three" --apply >/dev/null
[[ "$(<"$three/work/app/file")" == 3 ]] || fail "the older copy was not updated"

if env HOME="$one" "$SHELLSYNC" setup me@two "$one/work/app" >/dev/null 2>&1; then fail "a project was accepted as a profile"; fi
setup "$one" "$two" --apply --logins >/dev/null
[[ -f "$two/.claude/.credentials.json" && -f "$two/.ssh/id" && "$(stat -c %a "$two/.ssh")" == 700 ]] || fail "--logins did not copy the logins"
[[ ! -e "$two/.ssh/authorized_keys" && ! -e "$two/.tailscale" ]] || fail "the identity of the machine was copied"

echo "PASS: shellsync tests"
