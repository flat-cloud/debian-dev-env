#!/usr/bin/env bash
# Real Linux mount/runtime integration, intentionally separate from unit tests.
set -Eeuo pipefail
if ! sudo -n unshare --mount true 2>/dev/null || ! command -v npm >/dev/null; then
    echo 'SKIP: real mount tests need passwordless sudo, permission to mount, and npm'
    exit 0
fi
REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
NODETMP="$REPO_ROOT/bin/nodetmp"
TASK_ROOT="$(mktemp -d /tmp/nodetmp-mount-test.XXXXXX)"
export NODETMP_STORE_DIR="$TASK_ROOT/store" NODETMP_BACKEND=bind
project="$TASK_ROOT/project with spaces"
mkdir -p "$project"

cleanup() {
    local mounted
    while IFS= read -r mounted; do
        printf -v mounted '%b' "$mounted"
        case "$mounted" in "$TASK_ROOT"/*) sudo -n umount -- "$mounted" || return ;; esac
    done < <(findmnt --raw -rn -o TARGET | tac)
    case "$TASK_ROOT" in /tmp/nodetmp-mount-test.*) rm -rf -- "$TASK_ROOT" ;; esac
}
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
git -C "$project" init -q
printf 'node_modules/\ndist/\n' >"$project/.gitignore"
printf '{"name":"nodetmp-fixture","version":"1.0.0"}\n' >"$project/package.json"
printf '{"name":"nodetmp-fixture","version":"1.0.0","lockfileVersion":3,"packages":{"":{"name":"nodetmp-fixture","version":"1.0.0"}}}\n' >"$project/package-lock.json"
mkdir -p "$project/node_modules/fixture" "$project/dist"
printf 'module.exports=42;\n' >"$project/node_modules/fixture/index.js"
printf 'old build\n' >"$project/dist/index.html"

"$NODETMP" link "$project"
mountpoint -q "$project/node_modules" || fail 'dependencies were not mounted'
mountpoint -q "$project/dist" || fail 'builds were not mounted'
[[ ! -L "$project/node_modules" ]] || fail 'dependency path remained a symlink'
node -e 'const r=require("node:module").createRequire(process.argv[1]+"/package.json");if(r("fixture")!==42)process.exit(1)' "$project"
"$NODETMP" prune "$project" --no-docker --no-binaries
[[ -f "$project/node_modules/fixture/index.js" && -f "$project/dist/index.html" ]] || fail 'prune removed mounted contents'

# npm ci really removes dependency contents; the mount itself must survive.
(cd "$project" && npm ci --ignore-scripts --no-audit --no-fund)
mountpoint -q "$project/node_modules" || fail 'npm ci replaced the mount'
"$NODETMP" prepare "$project"

# A stack-neutral startup recipe restores output, validates actual resolution,
# runs once while unchanged, and propagates argv and service exit codes.
cat >"$project/.nodetmp.json" <<'EOF'
{"version":1,"targets":["dist"],"prepare":[["sh","-c","mkdir -p node_modules/fixture; printf 'module.exports=42;' >node_modules/fixture/index.js; printf built >dist/index.html; printf x >> prepare-count"]],"ready":["dist/index.html","node_modules/fixture/index.js"],"check":[["node","-e","if(require('fixture')!==42)process.exit(1)"]]}
EOF
"$NODETMP" run "$project" -- node -e 'if(require("fixture")!==42 || process.argv[1]!=="argument with spaces")process.exit(1)' 'argument with spaces'
"$NODETMP" prepare "$project"
[[ "$(cat "$project/prepare-count")" == x ]] || fail 'unchanged startup reinstalled dependencies'
"$NODETMP" doctor "$project"

# A child project's build resolves hoisted dependencies in the source parent;
# unrelated /tmp paths used by symlinks cannot preserve this relationship.
child="$project/packages/child"
mkdir -p "$child/dist"
printf '{}' >"$child/package.json"
printf 'if(require("fixture")!==42)process.exit(1);\n' >"$child/dist/start.cjs"
"$NODETMP" link "$child"
node "$child/dist/start.cjs"

# Virtualenv shebangs and sys.prefix remain at the original project path.
python_project="$TASK_ROOT/python project"
mkdir -p "$python_project"
printf '# No third-party dependencies needed for this fixture.\n' >"$python_project/requirements.txt"
(cd "$python_project" && "$NODETMP" venv)
"$python_project/.venv/bin/python" -c 'import sys; assert sys.prefix == sys.argv[1]' "$python_project/.venv"
# Concurrent launches share a preparation lock and reuse one completed restore.
rm "$project/dist/index.html"
"$NODETMP" prepare "$project" &
first_prepare=$!
"$NODETMP" prepare "$project" &
second_prepare=$!
wait "$first_prepare"
wait "$second_prepare"
[[ "$(cat "$project/prepare-count")" == xx ]] || fail 'concurrent startups duplicated preparation'
rm "$project/dist/index.html"
"$NODETMP" prepare "$project"
[[ "$(cat "$project/prepare-count")" == xxx ]] || fail 'missing output did not trigger restoration'
set +e
"$NODETMP" run "$project" -- sh -c 'exit 23'
runtime_status=$?
set -e
[[ "$runtime_status" == 23 ]] || fail 'service exit code was not preserved'

# A failed recipe may not start a service or leave a success stamp.
cp "$project/.nodetmp.json" "$TASK_ROOT/good-config.json"
printf '{"version":1,"prepare":[["sh","-c","exit 19"]]}\n' >"$project/.nodetmp.json"
if "$NODETMP" run "$project" -- touch "$project/should-not-start"; then fail 'failed restore started a service'; fi
[[ ! -e "$project/should-not-start" ]] || fail 'service ran after failure'
cp "$TASK_ROOT/good-config.json" "$project/.nodetmp.json"
"$NODETMP" prepare "$project"

# Symlink migration preserves content and converts the existing absolute link.
legacy="$TASK_ROOT/legacy project"
mkdir -p "$legacy" "$NODETMP_STORE_DIR/legacy/node_modules"
printf '{}' >"$legacy/package.json"
printf retained >"$NODETMP_STORE_DIR/legacy/node_modules/keep"
ln -s "$NODETMP_STORE_DIR/legacy/node_modules" "$legacy/node_modules"
"$NODETMP" link "$legacy"
[[ ! -L "$legacy/node_modules" && -r "$legacy/node_modules/keep" ]] || fail 'legacy migration lost content'

external_project="$TASK_ROOT/external project"
mkdir -p "$external_project" "$TASK_ROOT/other-tool/node_modules"
printf '{}' >"$external_project/package.json"
printf retained >"$TASK_ROOT/other-tool/node_modules/keep"
ln -s "$TASK_ROOT/other-tool/node_modules" "$external_project/node_modules"
if "$NODETMP" link "$external_project"; then fail 'unmanaged link was silently adopted'; fi
"$NODETMP" adopt "$external_project"
mountpoint -q "$external_project/node_modules" || fail 'explicit adoption did not create a mount'
[[ -f "$TASK_ROOT/other-tool/node_modules/keep" ]] || fail 'adoption removed external source data'

# Fresh-session recovery: remove only the fixture's unmounted store, leaving
# empty original mountpoints behind, then restore using the same startup recipe.
fixture_store="$(find "$NODETMP_STORE_DIR" -maxdepth 1 -type d -name 'project with spaces_*' -print -quit)"
sudo -n umount "$project/node_modules"
sudo -n umount "$project/dist"
rm -rf -- "$fixture_store/node_modules" "$fixture_store/dist"
"$NODETMP" run "$project" -- node -e 'if(require("fixture")!==42)process.exit(1)'

# Surviving original-path mounts stay usable inside a private /tmp namespace.
sudo -n unshare --mount --propagation private sh -c '
    mount --rbind "$1" /mnt
    mount -t tmpfs tmpfs /tmp
    test ! -e "$2"
    runuser -u nobody -- test -r /mnt/node_modules/fixture/index.js
    runuser -u nobody -- test -r /mnt/dist/index.html
' sh "$project" "$TASK_ROOT/store"

if [[ -n "${NODETMP_TEST_IMAGE:-}" ]]; then
    docker run --rm --network none --user '65534:65534' \
        --mount "type=bind,source=$project,target=/workspace" \
        --workdir /workspace --entrypoint node "$NODETMP_TEST_IMAGE" \
        -e 'if(require("fixture")!==42)process.exit(1); console.log("Container resolved dependencies at /workspace/node_modules")'
    cat >"$project/compose.yaml" <<EOF
services:
  smoke:
    image: ${NODETMP_TEST_IMAGE}
    network_mode: none
    user: '65534:65534'
    working_dir: /workspace
    entrypoint: [node]
    command: ['packages/child/dist/start.cjs']
    volumes:
      - type: bind
        source: .
        target: /workspace
EOF
    (cd "$project" && "$NODETMP" compose -p "nodetmp-test-$$" run --rm --no-deps smoke)
fi

# Unmounting simulates restart. Existing ephemeral contents must be reused,
# never overwritten by empty persistent mountpoints.
sudo -n umount "$project/node_modules"
"$NODETMP" link "$project"
[[ -f "$project/node_modules/fixture/index.js" ]] || fail 'remount lost existing store contents'
(cd "$project" && "$NODETMP" clean)
[[ ! -e "$project/node_modules" && ! -e "$project/dist" ]] || fail 'clean left managed mounts'

# A project of the symlink backend moves to mounts. Its store contains links
# back to the project, which must never become the mounted storage.
switched="$TASK_ROOT/switched"
mkdir -p "$switched/node_modules" "$switched/dist" "$switched/docs"
git -C "$switched" init -q
printf 'dist/\n.cache-x/\n' >"$switched/.gitignore"
printf '{}' >"$switched/package.json"
printf '{"version":1,"targets":[".cache-x"]}' >"$switched/.nodetmp.json"
printf kept | tee "$switched/node_modules/keep" >"$switched/dist/keep"
NODETMP_BACKEND=symlink "$NODETMP" link "$switched"
[[ -L "$switched/dist" ]] || fail 'the symlink backend did not link'
"$NODETMP" link "$switched"
for target in node_modules dist .cache-x; do
    mountpoint -q "$switched/$target" || fail "$target was not converted to a mount"
    [[ "$switched/$target" -ef "$(find "$NODETMP_STORE_DIR" -maxdepth 2 -path "*/switched_*/$target")" ]] || \
        fail "$target is not in the store"
done
[[ "$(cat "$switched/node_modules/keep" "$switched/dist/keep")" == keptkept ]] || fail 'conversion lost content'

# A renamed project keeps its mounts.
mv "$switched" "$TASK_ROOT/renamed"
switched="$TASK_ROOT/renamed"
"$NODETMP" link "$switched"
[[ -f "$switched/node_modules/keep" ]] || fail 'a renamed project lost its dependencies'

# At boot, every directory is an unmounted, empty one; fix mounts them again.
for target in node_modules dist .cache-x; do sudo -n umount "$switched/$target"; done
"$NODETMP" scan "$TASK_ROOT" | grep -F "[BROKEN]  $switched/node_modules" >/dev/null || fail 'scan missed an unmounted directory'
"$NODETMP" fix "$TASK_ROOT" --no-install
for target in node_modules dist .cache-x; do
    mountpoint -q "$switched/$target" || fail "fix did not mount $target again"
done
# A dependency link that is committed stays a link; Git must see no change.
tracked="$TASK_ROOT/tracked-link"
mkdir -p "$tracked/node_modules" "$TASK_ROOT/no-project/node_modules"
git -C "$tracked" init -q
printf '{}' >"$tracked/package.json"
printf kept >"$tracked/node_modules/keep"
NODETMP_BACKEND=symlink "$NODETMP" link "$tracked"
git -C "$tracked" add -A
"$NODETMP" link "$tracked"
[[ -L "$tracked/node_modules" && -f "$tracked/node_modules/keep" ]] || fail 'a committed link was replaced'
[[ -z "$(git -C "$tracked" diff --name-only)" ]] || fail 'Git reports a changed link'

# An empty folder without a project is not a broken mount.
if "$NODETMP" scan "$TASK_ROOT" | grep -F "[BROKEN]  $TASK_ROOT/no-project"; then fail 'scan reported an unrelated empty folder'; fi

echo 'PASS: real mounts, npm ci, service restore, checks, exit codes, prune, remount, clean'
