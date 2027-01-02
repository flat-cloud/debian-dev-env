#!/usr/bin/env bash
# Backs up and restores a real SQLite database through rclone's local backend;
# needs no network. A stub rclone shows the settings of the cloud backends.

set -Eeuo pipefail

readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly DBBACKUP="$REPO_ROOT/bin/dbbackup"
for name in rclone sqlite3; do
    command -v "$name" >/dev/null 2>&1 || { echo "SKIP: dbbackup tests need $name"; exit 0; }
done
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/dbbackup-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# A root run must not write to the real /etc and /var/lib.
((EUID != 0)) || { echo "SKIP: run the dbbackup tests without root"; exit 0; }
export HOME="$TEST_ROOT/home" TMPDIR="$TEST_ROOT/tmp"
mkdir -p "$HOME" "$TMPDIR"
config="$HOME/.config/dbbackup/app.conf"
state="$HOME/.local/state/dbbackup/app"
store="$TEST_ROOT/store/app"
database="$TEST_ROOT/app's data.db"
events="$TEST_ROOT/events"
query() { sqlite3 "$database" "$1"; }
count() { find "$1" -maxdepth 1 -type f | wc -l; }

# init writes a private, valid template and never overwrites one.
"$DBBACKUP" init app >/dev/null
[[ "$(stat -c %a "$config")" == 600 ]] || fail "the config file is not private"
bash -n "$config" || fail "the template is not valid"
if "$DBBACKUP" init app >/dev/null 2>&1; then fail "init replaced a config file"; fi
if "$DBBACKUP" backup ../app >/dev/null 2>&1; then fail "a path was accepted as a job name"; fi

write_config() {
    cat >"$config" <<CONFIG
ENGINE=sqlite
DATABASE="$database"
STORAGE=rclone
DESTINATION="$TEST_ROOT/store"
KEEP=2
DRAIN_SECONDS=0
DRAIN_COMMAND='echo drain >>"$events"'
READY_COMMAND='echo ready >>"$events"'
$1
CONFIG
}
write_config ""

if "$DBBACKUP" backup app >/dev/null 2>&1; then fail "a missing database was backed up"; fi
[[ ! -e "$database" && ! -e "$store" ]] || fail "a missing database was created or stored"

# Keep the newest two, and leave files of other programs alone.
query "PRAGMA journal_mode=WAL; CREATE TABLE t (v); INSERT INTO t VALUES ('good');" >/dev/null
mkdir -p "$store"
touch "$store/20200101T000000Z-old.sqlite.gz" "$store/20200102T000000Z-old.sqlite.gz" "$store/0-notes.txt"
"$DBBACKUP" backup app >/dev/null
[[ ! -e "$store/20200101T000000Z-old.sqlite.gz" && -e "$store/20200102T000000Z-old.sqlite.gz" ]] || fail "KEEP is wrong"
[[ -e "$store/0-notes.txt" ]] || fail "a foreign file was deleted"
good="$("$DBBACKUP" list app | tail -n 1)"

# Preview is the default.
query "UPDATE t SET v = 'changed'; CREATE TABLE later (v);"
"$DBBACKUP" restore app 2>/dev/null | grep -q "Preview only" || fail "preview is not the default"
[[ "$(query 'SELECT v FROM t')" == changed && ! -e "$events" ]] || fail "preview changed something"

# Restore drains first, keeps a safety copy, and returns the node.
"$DBBACKUP" restore --apply app >/dev/null
[[ "$(query 'SELECT v FROM t')" == good && -z "$(query "SELECT 1 FROM sqlite_master WHERE name = 'later'")" ]] || \
    fail "the data was not restored"
[[ "$(<"$events")" == $'drain\nready' && ! -e "$state/drain" ]] || fail "the node was not drained and returned"
safety="$("$DBBACKUP" list app | grep '^pre-restore/')" || fail "there is no safety copy"
"$DBBACKUP" restore --apply --no-safety-copy app "$safety" >/dev/null
[[ "$(query 'SELECT v FROM t')" == changed ]] || fail "the safety copy was not restored"

# A damaged backup never takes the node out of rotation.
: >"$events"
head -c 100 "$store/$good" >"$store/20990101T000000Z-bad.sqlite.gz"
if "$DBBACKUP" restore --apply app >/dev/null 2>&1; then fail "a damaged backup was restored"; fi
[[ ! -s "$events" && "$(query 'SELECT v FROM t')" == changed ]] || fail "a damaged backup drained the node"
rm "$store/20990101T000000Z-bad.sqlite.gz"

# Before the restore starts, a failure or a signal returns the node.
write_config "DRAIN_COMMAND=false"
if "$DBBACKUP" restore --apply app >/dev/null 2>&1; then fail "a failed DRAIN_COMMAND was ignored"; fi
[[ "$(<"$events")" == ready && ! -e "$state/drain" ]] || fail "a failed drain left the node drained"
write_config "DRAIN_SECONDS=30"
"$DBBACKUP" restore --apply app >/dev/null 2>&1 &
pid=$!
for _ in {1..100}; do [[ ! -e "$state/drain" ]] || break; sleep 0.1; done
[[ -e "$state/drain" ]] || fail "the node was not drained"
if "$DBBACKUP" backup app >/dev/null 2>&1; then fail "a backup ran during a restore"; fi
kill "$pid"
pkill -P "$pid" sleep || true
if wait "$pid"; then fail "a stopped restore reported success"; fi
[[ ! -e "$state/drain" ]] || fail "a stopped restore left the node drained"
[[ "$(query 'SELECT v FROM t')" == changed ]] || fail "a stopped restore changed the data"

# After a failed check the node stays out, and bad data is not backed up.
write_config "CHECK_COMMAND=false"
if "$DBBACKUP" restore --apply app "$good" >/dev/null 2>&1; then fail "a failed check was ignored"; fi
[[ -e "$state/drain" ]] || fail "a node with a failed check was returned"
before="$(count "$store")"
if "$DBBACKUP" backup app >/dev/null 2>&1; then fail "a drained node was backed up"; fi
[[ "$(count "$store")" == "$before" ]] || fail "a drained node stored a backup"
if "$DBBACKUP" ready app >/dev/null 2>&1; then fail "ready ignored the check"; fi
write_config ""
"$DBBACKUP" ready app >/dev/null
[[ ! -e "$state/drain" ]] || fail "ready did not return the node"

# A failed dump stores nothing, also when a later command in its pipe succeeds.
write_config $'ENGINE=command\nDUMP_COMMAND="(echo part; exit 1) | cat"\nRESTORE_COMMAND=cat'
before="$(count "$store")"
if "$DBBACKUP" backup app >/dev/null 2>&1; then fail "a failed dump was accepted"; fi
[[ "$(count "$store")" == "$before" ]] || fail "a partial dump was stored"

# Volumes: a changed path on the new node, and never an unmounted source.
volumes="$TEST_ROOT/volumes"
mkdir -p "$volumes/one/deep" "$volumes/two words" "$volumes/new"
printf 'one\n' | tee "$volumes/one/deep/file" "$volumes/one/skip.log" >"$volumes/two words/file"
chmod 640 "$volumes/one/deep/file"
files_config="ENGINE=files"$'\n'"DIRECTORIES=('$volumes/one' '$volumes/two words')"$'\n'"DUMP_OPTIONS=(--exclude='*.log')"
write_config "$files_config"$'\n'"MOUNTS=('$volumes/one')"
if "$DBBACKUP" backup app >/dev/null 2>&1; then fail "an unmounted volume was backed up"; fi
write_config "$files_config"$'\n'"MOUNTS=(/proc)"
"$DBBACKUP" backup app >/dev/null
printf 'broken\n' >"$volumes/one/deep/file"
rm -r "$volumes/two words"
"$DBBACKUP" restore --apply --no-safety-copy app >/dev/null
[[ "$(<"$volumes/one/deep/file")" == one && "$(<"$volumes/two words/file")" == one ]] || fail "the volumes were not restored"
[[ "$(stat -c %a "$volumes/one/deep/file")" == 640 ]] || fail "file permissions were not restored"
write_config "$files_config"$'\n'"RESTORE_OPTIONS=(--transform='s|^${volumes#/}/one|${volumes#/}/new|')"
"$DBBACKUP" restore --apply --no-safety-copy app >/dev/null
[[ -f "$volumes/new/deep/file" && ! -e "$volumes/new/skip.log" ]] || fail "the other mount path was not used"

chmod 644 "$config"
if "$DBBACKUP" list app >/dev/null 2>&1; then fail "a readable config file was accepted"; fi
chmod 600 "$config"
[[ -z "$(ls -A "$TMPDIR")" ]] || fail "temporary files were left behind"

write_config "ENGINE=files"$'\n'"DIRECTORIES=('$volumes/link')"
ln -s one "$volumes/link"
if "$DBBACKUP" backup app >/dev/null 2>&1; then fail "a link was stored instead of its directory"; fi

# PostgreSQL: a private server on a socket.
initdb="$(compgen -G '/usr/lib/postgresql/*/bin/initdb' | sort -V | tail -n 1 || true)"
if [[ -n "$initdb" ]] && command -v psql >/dev/null 2>&1; then
    "$initdb" -D "$TEST_ROOT/pg" -U postgres --auth=trust --no-sync >/dev/null
    stop_postgres() { "${initdb%initdb}pg_ctl" -D "$TEST_ROOT/pg" -m immediate stop >/dev/null 2>&1 || true; }
    trap 'stop_postgres; rm -rf -- "$TEST_ROOT"' EXIT
    "${initdb%initdb}pg_ctl" -D "$TEST_ROOT/pg" -l "$TEST_ROOT/pg.log" -w \
        -o "-c listen_addresses= -c fsync=off -k '$TEST_ROOT'" start >/dev/null
    sql() { psql -qAtX -h "$TEST_ROOT" -U postgres -v ON_ERROR_STOP=1 -c "$1"; }
    sql "CREATE TABLE users (id int PRIMARY KEY, name text); INSERT INTO users VALUES (1, 'good');
        CREATE TABLE \"odd name\" (v int); SELECT lo_create(7)" >/dev/null
    write_config "ENGINE=postgres"$'\n'"DATABASE=postgres"$'\n'"DB_HOST='$TEST_ROOT'"$'\n'"DB_USER=postgres"
    "$DBBACKUP" backup app >/dev/null
    # A migration after the backup, and a session that blocks the restore.
    sql "UPDATE users SET name = 'bad'; CREATE TABLE orders (id int REFERENCES users); INSERT INTO orders VALUES (1);
        CREATE VIEW names AS SELECT name FROM users"
    sql "BEGIN; SELECT * FROM users; SELECT pg_sleep(60)" >/dev/null 2>&1 &
    timeout 30 "$DBBACKUP" restore --apply app >/dev/null || fail "PostgreSQL was not restored after a migration"
    [[ "$(sql 'SELECT name FROM users')" == good && "$(sql 'SELECT id FROM orders')" == 1 ]] || fail "the PostgreSQL data is wrong"

    # An error after the data is loaded leaves the current data and keeps the node drained.
    sql "UPDATE users SET name = 'current'; ALTER INDEX users_pkey RENAME TO other; CREATE SEQUENCE users_pkey"
    newest="$("$DBBACKUP" list app | grep -v '^pre-restore/' | tail -n 1)"
    if "$DBBACKUP" restore --apply app "$newest" >/dev/null 2>&1; then fail "a PostgreSQL error was ignored"; fi
    [[ "$(sql 'SELECT name FROM users')" == current && -e "$state/drain" ]] || fail "a failed restore changed the data"
    rm "$state/drain"

    # A selection restores only its tables and leaves the others alone.
    sql "DROP SEQUENCE users_pkey; INSERT INTO \"odd name\" VALUES (5)"
    printf 'RESTORE_OPTIONS=(--table=users)\n' >>"$config"
    "$DBBACKUP" restore --apply app "$newest" >/dev/null
    [[ "$(sql 'SELECT name FROM users')" == good && "$(sql 'SELECT v FROM "odd name"')" == 5 ]] || \
        fail "restoring one table changed another"
    stop_postgres
fi

# Each storage type gives rclone the right settings.
mkdir "$TEST_ROOT/stubs"
printf '#!/bin/sh\n{ env | grep ^RCLONE_ | sort; echo "$*"; } >"%s/rclone"\n' "$TEST_ROOT" >"$TEST_ROOT/stubs/rclone"
chmod +x "$TEST_ROOT/stubs/rclone"
expect() {
    local text
    write_config "DESTINATION=bucket/db"$'\n'"$1"
    PATH="$TEST_ROOT/stubs:$PATH" "$DBBACKUP" list app >/dev/null
    shift
    for text in "$@" "store:bucket/db/app/" RCLONE_CONFIG=/dev/null; do
        grep -Fq -- "$text" "$TEST_ROOT/rclone" || fail "rclone did not get $text"
    done
}
expect $'STORAGE=s3\nREGION=eu-west-1\nRCLONE_CONFIG_STORE_STORAGE_CLASS=STANDARD_IA' \
    STORE_TYPE=s3 STORE_PROVIDER=AWS STORE_REGION=eu-west-1 STORE_ENV_AUTH=true STORE_STORAGE_CLASS=STANDARD_IA
expect $'STORAGE=r2\nENDPOINT=https://id.r2.cloudflarestorage.com\nACCESS_KEY_ID=key\nSECRET_ACCESS_KEY=secret' \
    STORE_PROVIDER=Cloudflare STORE_REGION=auto STORE_ENDPOINT=https://id.r2 STORE_ACCESS_KEY_ID=key \
    STORE_SECRET_ACCESS_KEY=secret STORE_NO_CHECK_BUCKET=true
expect $'STORAGE=custom\nENDPOINT=http://10.0.0.5:9000' STORE_PROVIDER=Other STORE_ENDPOINT=http://10.0.0.5:9000
expect $'STORAGE=gcs' "STORE_TYPE=google cloud storage" STORE_BUCKET_POLICY_ONLY=true
touch "$TEST_ROOT/key.json"
expect "STORAGE=gdrive"$'\n'"CREDENTIALS_FILE=$TEST_ROOT/key.json"$'\n'"SHARED_DRIVE_ID=0A" \
    STORE_TYPE=drive STORE_TEAM_DRIVE=0A "STORE_SERVICE_ACCOUNT_FILE=$TEST_ROOT/key.json"

echo "PASS: dbbackup tests"
