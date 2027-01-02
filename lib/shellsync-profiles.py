"""Prepare the profiles of a home directory for another one. Called by bin/shellsync.

Builds directories of links to the original files, with changed copies where a file
must differ over there, so that one rsync per directory sends everything:

  files/, files-links/            profiles and sessions, newest version wins
  new/, new-links/                programs and logins, sent only where missing
  projects-new, projects-update   names of the projects to send
  pointers-new/, pointers-update/ files of these projects that hold absolute paths
  pointers                        names of the same files, for rsync to leave out
  state/                          records which version of a project both sides have
  notes                           what the user should know
"""

import argparse
import json
import os
import re
import secrets
import shutil
import sqlite3
import sys
from pathlib import Path
from urllib.parse import quote


def globs(text):
    """Compile shell patterns. `*` stays within one directory, `**` does not."""
    return re.compile("|".join(
        re.escape(word).replace(r"\*\*/", "(?:.*/)?").replace(r"\*\*", ".*").replace(r"\*", "[^/]*")
        for word in text.split()))


PROFILES = """.claude .claude1 .claude2 .claude.json .codex .gemini .copilot .autohand .gitconfig .config/git
.config/gh/config.yml .config/htop .config/Claude .zshrc.local .bash_aliases .zsh_history .bash_history""".split()

# Caches, logs, and whatever belongs to one machine or to a running program.
SKIP = """.tailscale .config/tailscale **/node_modules **/.venv **/__pycache__ **/*-wal **/*-shm **/*-journal **/*.tmp
**/*.bak **/*.bak.* .claude*/*.lock .claude*/cache .claude*/shell-snapshots .claude*/session-env .claude*/sessions
.claude*/downloads .claude*/debug .claude*/statsig .claude*/telemetry .claude*/ide .claude*/backups .claude*/.last-*
.codex/log .codex/tmp .codex/packages .codex/cache .codex/installation_id
.copilot/logs .autohand/device-id .autohand/active-agents .autohand/peer-* .autohand/last-ping.json .autohand/telemetry
.gemini/logs .gemini/installation_id .gemini/antigravity*/log .gemini/antigravity*/logs .gemini/antigravity*/cache
.gemini/antigravity*/crashes .gemini/antigravity*/daemon .gemini/antigravity*/bin .gemini/antigravity*/updater
.gemini/antigravity*/presence .gemini/antigravity*/installation_id .gemini/antigravity*/cli.log"""
# Gemini keeps its chats next to temporary files.
GEMINI_CHATS = globs(".gemini/tmp/*/chats/** .gemini/tmp/*/.project_root")

LOGINS = """.claude*/.credentials.json .codex/auth.json .gemini/oauth_creds.json .gemini/google_accounts.json
.gemini/*credentials*.json .gemini/*oauth-token* .gemini/antigravity*/*oauth-token* .gemini/.env .autohand/config.json
.config/gh/hosts.yml .config/gcloud .aws .kube/config .netrc .npmrc .git-credentials .docker/config.json .config/rclone
.config/.wrangler/config .cloudflared .composer/auth.json .config/composer/auth.json .config/standby .config/dbbackup
.ssh"""
# These belong to one machine, or say who may log in to it.
LOGIN_SKIP = ".ssh/authorized_keys .ssh/google_compute_* **/*.old"
# Values in `env` and `headers` of settings that are logins too.
SECRET = re.compile(r"token(?!s)|secret|pass|key|auth|credential|cookie|(^|_)pat$", re.IGNORECASE)

# Both sides may have changed these. Nothing is lost: they are merged.
SETTINGS = """.claude.json .claude1/.claude.json .claude2/.claude.json .claude/settings.json .claude1/settings.json
.claude2/settings.json .claude/settings.local.json .config/Claude/claude_desktop_config.json .gemini/settings.json
.gemini/projects.json .gemini/trustedFolders.json .gemini/config/mcp_config.json .gemini/antigravity-cli/settings.json
.gemini/antigravity-cli/mcp_config.json""".split()
HISTORY = ".zsh_history .bash_history .claude/history.jsonl .claude1/history.jsonl .claude2/history.jsonl".split()
IDENTITY = ("machineID", "userID", "oauthAccount")
RULES = ("allow", "ask", "deny", "additionalDirectories")
ENTRY = re.compile(rb"(?:#\d+\n)?(?:[^\n]*\\\n)*[^\n]*\n")
ENTRY_TIME = re.compile(rb'(?:: |#)(\d+)|.*?"timestamp":\s?(\d+)')

# The user's own files and program output: their content stays as it is.
VERBATIM = globs(".claude*/file-history/** **/tool-results/** **/paste-cache/**")
# install.sh provides the first ones, and builds the others for the home directory.
REPOSITORY_PROGRAMS = {"nodetmp", "shellsync", "dbbackup", "standby"}
BUILT_PROGRAMS = ("/.local/share/uv/", "/.local/share/tokless/")
STATE = ".local/state/shellsync"


def encode(path):
    """Name of the session folder of a project, as Claude Code writes it."""
    return re.sub(r"[^a-zA-Z0-9]", "-", path)


def merge(old, new):
    """Combine settings; `new` wins where both set the same one."""
    if not (isinstance(old, dict) and isinstance(new, dict)):
        return new
    result = dict(old)
    for key, value in new.items():
        if key in RULES and isinstance(value, list) and isinstance(old.get(key), list):
            result[key] = value + [item for item in old[key] if item not in value]
        else:
            result[key] = merge(old[key], value) if key in old else value
    return result


def without_secrets(value, found, path=()):
    if isinstance(value, list):
        return [without_secrets(item, found, path) for item in value]
    if not isinstance(value, dict):
        return value
    result = {}
    for key, item in value.items():
        secret = key == "primaryApiKey" or (path and path[-1] in ("env", "headers") and SECRET.search(key))
        if secret and isinstance(item, str):
            found.append(".".join((*path, key)))
        else:
            result[key] = without_secrets(item, found, (*path, key))
    return result


def lines(path, end="\n"):
    return path.read_text(errors="surrogateescape").split(end)[:-1] if path.exists() else []


def modified(source):
    """Time of the last change, for a database also of its log."""
    log = Path(f"{source}-wal")
    times = [path.stat().st_mtime_ns for path in (source, log) if path == source or path.exists() and path.stat().st_size]
    return max(times)


class Stage:
    def __init__(self, options):
        self.home = Path(options.home)
        self.remote_home = options.remote_home
        self.root = Path(options.stage)
        self.remote = Path(options.remote_files)
        self.logins = options.logins
        self.present = {name.removeprefix("./") for name in lines(self.remote / "present")}
        self.there = {}  # Time and size of the files in the profiles over there.
        for line in lines(self.remote / "there", "\0"):
            seconds, size, name = line.split(" ", 2)
            whole, _, fraction = seconds.partition(".")
            self.there[name] = int(whole) * 10**9 + int(fraction[:9].ljust(9, "0")), int(size)
        self.moved = options.home != options.remote_home
        self.notes = []
        # Not the start of a longer name: /home/ann is not /home/anna.
        home = re.escape(options.home.encode())
        self.path = re.compile(home + rb"(?![\w.-])")
        self.cwd = re.compile(rb'("(?:cwd|project)":\s?")' + home + rb'(?=[/"])')

    def adapt(self, relative, data):
        """Replace the home directory. Parts of transcripts are signed, so there
        only the directory of the session changes."""
        home = self.remote_home.encode()
        if not self.moved or VERBATIM.fullmatch(relative):
            return data
        if relative.endswith(".jsonl"):
            return self.cwd.sub(lambda match: match[1] + home, data)
        return data if b"\0" in data else self.path.sub(lambda _: home, data)

    def rename(self, relative):
        """Session folders are named after the directory of the project."""
        words = relative.split("/")
        if self.moved and len(words) > 2 and words[0].startswith(".claude") and words[1] == "projects":
            prefix = encode(str(self.home))
            if words[2] == prefix or words[2].startswith(prefix + "-"):
                words[2] = encode(self.remote_home) + words[2][len(prefix):]
        return "/".join(words)

    def target(self, part, relative):
        """Path in the stage. Parents get the permissions of the originals."""
        path = self.root / part / self.rename(relative)
        for parent in reversed(path.relative_to(self.root / part).parents[:-1]):
            directory = self.root / part / parent
            if not directory.exists():
                directory.mkdir()
                if (self.home / parent).is_dir():
                    shutil.copymode(self.home / parent, directory)
        return path

    def write(self, part, relative, data, source, time):
        target = self.target(part, relative)
        target.write_bytes(data)
        shutil.copymode(source, target)
        os.utime(target, ns=(time, time))

    def add_settings(self, relative, source):
        """Merge a settings file with the one over there. False: not valid JSON."""
        remote = self.remote / relative
        time = modified(source)
        try:
            ours = json.loads(self.adapt(relative, source.read_bytes()))
            theirs = json.loads(remote.read_bytes()) if remote.exists() else {}
        except ValueError:
            self.notes.append(f"Not valid JSON, copied as it is: ~/{relative}")
            return False
        if not (isinstance(ours, dict) and isinstance(theirs, dict)):
            return False
        if not self.logins:
            found = []
            ours = without_secrets(ours, found)
            if found:
                self.notes.append(f"Left out of ~/{relative} without --logins: {' '.join(found)}")
        for key in IDENTITY:
            if key == "machineID" or key in theirs or not self.logins:
                ours.pop(key, None)
        if remote.exists():
            # Whole seconds: the copy from over there has no fractions.
            newer = time // 10**9 > remote.stat().st_mtime_ns // 10**9
            ours = merge(theirs, ours) if newer else merge(ours, theirs)
            if ours == theirs:
                return True
            time = max(time, modified(remote)) + 10**9
        self.write("files", relative, json.dumps(ours, indent=2, ensure_ascii=False).encode(), source, time)
        return True

    def add_history(self, relative, source):
        remote = self.remote / relative
        time = max(modified(source), modified(remote)) + 10**9
        ours = ENTRY.findall(self.adapt(relative, source.read_bytes()) + b"\n")
        theirs = ENTRY.findall(remote.read_bytes() + b"\n")
        known = set(theirs)
        if all(entry in known or not entry.strip() for entry in ours):
            return
        known = set(ours)
        entries = [entry for entry in theirs if entry not in known] + ours

        def when(entry):
            match = ENTRY_TIME.match(entry)
            return int(match[1] or match[2]) if match else 0
        entries = sorted((entry for entry in entries if entry.strip()), key=when)
        self.write("files", relative, b"".join(entries), source, time)

    def add_database(self, part, relative, source, time):
        """Copy a database that a program is writing to."""
        target = self.target(part, relative)
        try:
            with sqlite3.connect(f"file:{quote(str(source))}?mode=ro", uri=True, timeout=10) as database, \
                    sqlite3.connect(target) as copy:
                database.backup(copy)
        except sqlite3.Error as error:
            target.unlink(missing_ok=True)
            self.notes.append(f"Skipped the database ~/{relative}: {error}")
            return
        shutil.copymode(source, target)
        os.utime(target, ns=(time, time))

    def add(self, part, relative):
        source = self.home / relative
        if part == "files" and relative in SETTINGS and self.add_settings(relative, source):
            return
        if part == "files" and relative in HISTORY and (self.remote / relative).exists():
            self.add_history(relative, source)
            return
        time = modified(source)
        if part == "files" and self.there.get(self.rename(relative), (-1,))[0] >= time:
            return  # rsync would skip it too, but only after all the work here.
        with source.open("rb") as file:
            database = file.read(16) == b"SQLite format 3\0"
        if database:
            if self.there.get(f"{relative}-wal", (0, 0))[1]:
                # The old log over there would damage a new database.
                self.notes.append(f"Skipped ~/{relative}: a program is using it over there")
                return
            logs = (Path(f"{source}-wal"), Path(f"{source}-journal"))
            if any(log.exists() and log.stat().st_size for log in logs):
                self.add_database(part, relative, source, time)
                return
        elif self.moved and (relative.endswith(".jsonl") or source.stat().st_size < 8 * 2**20):
            data = source.read_bytes()
            adapted = self.adapt(relative, data)
            if adapted != data:
                self.write(part, relative, adapted, source, time)
                return
        self.target(part, relative).symlink_to(source)

    def add_link(self, part, relative):
        """Links out of the home directory have no meaning over there."""
        target = os.readlink(self.home / relative)
        if target.startswith(f"{self.home}/"):
            target = self.remote_home + target[len(str(self.home)):]
        elif target.startswith("/") or not (self.home / relative).resolve().is_relative_to(self.home.resolve()):
            return
        self.target(f"{part}-links", relative).symlink_to(target)

    def walk(self, part, relative, skip=None):
        path = self.home / relative
        if skip and skip.fullmatch(relative):
            return
        if relative.startswith(".gemini/tmp/") and not path.is_dir() and not GEMINI_CHATS.fullmatch(relative):
            return
        try:
            if path.is_symlink():
                self.add_link(part, relative)
            elif path.is_dir():
                for entry in sorted(os.listdir(path)):
                    self.walk(part, f"{relative}/{entry}", skip)
            elif path.is_file():
                self.add(part, relative)
        except OSError as error:
            # Programs can remove their files at any time.
            self.notes.append(f"Skipped ~/{relative}: {error.strerror}")

    def add_logins(self):
        found = []
        for pattern in LOGINS.split():
            for path in sorted(self.home.glob(pattern)):
                relative = str(path.relative_to(self.home))
                found.append(f"~/{relative}")
                if self.logins:
                    self.walk("new", relative, globs(LOGIN_SKIP))
        if found:
            self.notes.append(f"Logins{'' if self.logins else ' left out without --logins'}: {' '.join(found)}")

    def add_programs(self):
        directory = self.home / ".local/bin"
        rebuild = []
        for path in sorted(directory.iterdir()) if directory.is_dir() else []:
            relative = f".local/bin/{path.name}"
            if path.name in REPOSITORY_PROGRAMS or relative in self.present or path.is_dir() or not os.access(path, os.X_OK):
                continue
            real = path.resolve()
            if not path.is_symlink():
                self.walk("new", relative)
            elif any(part in str(real) for part in BUILT_PROGRAMS):
                rebuild.append(path.name)
            elif real.is_relative_to(self.home):
                # A program in a bin directory needs the files around it.
                package = real.parent.parent if real.parent.name == "bin" else real
                self.walk("new", str(package.relative_to(self.home)))
                self.target("new-links", relative).symlink_to(f"{self.remote_home}/{real.relative_to(self.home)}")
        if rebuild:
            self.notes.append("Claude Code and agy may need these; install them there with ~/debian-dev-env/install.sh -n: "
                              + " ".join(rebuild))

    def projects(self):
        """Top-level directories, or their subdirectories if these are repositories."""
        for top in sorted(self.home.iterdir()):
            if top.is_symlink() or not top.is_dir() or top.name.startswith(".") or top.name == "gopath":
                continue
            children = sorted(top.iterdir()) if os.access(top, os.R_OK | os.X_OK) else []
            if (top / ".git").exists() or not any((child / ".git").exists() for child in children):
                yield top.name
                continue
            for child in children:
                relative = f"{top.name}/{child.name}"
                if child.is_symlink():
                    self.add_link("files", relative)
                elif child.is_dir():
                    yield relative
                elif child.is_file() and os.access(child, os.R_OK):
                    self.target("files", relative).symlink_to(child)

    def repository(self, name):
        """The project that holds the Git data of a worktree."""
        pointer = self.home / name / ".git"
        if pointer.is_file():
            match = re.match(rf"gitdir: {re.escape(str(self.home))}/(.+?)/\.git/worktrees/", pointer.read_text())
            return match and match[1]
        return None

    def add_projects(self):
        """Send a project only if nothing over there can be lost: it is missing there,
        or it is unchanged there since a transfer that this side knows about."""
        changed_here = lines(self.remote / "changed-here")
        changed_there = lines(self.remote / "changed-there")
        known, kinds = {}, {}
        for name in self.projects():
            ours = known[name] = lines(self.home / STATE / name / ".ids")
            theirs = lines(self.remote / STATE / name / ".ids")
            if name not in self.present:
                kinds[name] = "new"
            elif not theirs or name in changed_there or theirs[-1] not in ours:
                kinds[name] = "kept"
            else:
                kinds[name] = "update" if name in changed_here or theirs[-1] != ours[-1] else "same"
        for name in kinds:
            if kinds.get(self.repository(name)) == "kept":
                kinds[name] = "kept"

        # A project gets a new version only if it changed since the last one. The list
        # of names was written just before the search for changes here.
        version = secrets.token_hex(8)
        started = (self.remote / "present").stat().st_mtime_ns
        for name, kind in kinds.items():
            if kind in ("new", "update") and not self.add_pointers(f"pointers-{kind}", name):
                kinds[name] = "unreadable"
            elif kind in ("new", "update"):
                target = self.target("state", f"{STATE}/{name}/.ids")
                new = [version] if name in changed_here or not known[name] else []
                target.write_text("".join(f"{line}\n" for line in known[name] + new))
                os.utime(target, ns=(started, started))
        for kind, label in (("new", "Projects to copy"), ("update", "Projects to update"),
                            ("kept", "Projects that stay as they are there, because they changed there or came from elsewhere")):
            names = [name for name in kinds if kinds[name] == kind]
            if kind != "kept":
                (self.root / f"projects-{kind}").write_bytes(os.fsencode("".join(f"{name}\0" for name in names)))
            if names:
                self.notes.append(f"{label}: {' '.join(names)}")

    def add_pointers(self, part, name):
        """Adapt the paths of Git worktrees. False: the project is not readable."""
        for directory, children, files in os.walk(self.home / name):
            children[:] = [child for child in children if child not in ("node_modules", ".venv", ".next", "__pycache__")]
            inside = "/.git" in directory
            for entry in [".", *files]:
                path = Path(directory, entry)
                if not path.is_symlink() and not os.access(path, os.R_OK):
                    self.notes.append(f"Skipped the project ~/{name}: cannot read {path}")
                    return False
                if self.moved and (entry == ".git" or inside and entry in ("gitdir", "config", "config.worktree", "commondir")):
                    relative = str(path.relative_to(self.home))
                    data = path.read_bytes()
                    if self.path.search(data):
                        self.write(part, relative, self.adapt(relative, data), path, modified(path))
                        if re.search(r"[*?\[]", relative):
                            relative = re.sub(r"([*?\[\\])", r"\\\1", relative)
                        with (self.root / "pointers").open("ab") as names:
                            names.write(os.fsencode(f"/{relative}\0"))
        return True


def main():
    if sys.argv[1:] == ["--merged"]:
        print("\n".join(SETTINGS + HISTORY))
        return
    parser = argparse.ArgumentParser()
    parser.add_argument("home")
    parser.add_argument("remote_home")
    parser.add_argument("stage")
    parser.add_argument("remote_files", help="files and lists of names from over there")
    parser.add_argument("--sessions-only", action="store_true")
    parser.add_argument("--logins", action="store_true")
    parser.add_argument("--no-projects", action="store_true")
    parser.add_argument("extra", nargs="*", help="more profiles, relative to the home directory")
    options = parser.parse_args()

    os.umask(0o077)
    stage = Stage(options)
    for part in ("files", "files-links", "new", "new-links", "pointers-new", "pointers-update", "state"):
        (stage.root / part).mkdir(parents=True)
    for name in ("pointers", "projects-new", "projects-update"):
        (stage.root / name).touch()
    if options.sessions_only:
        for directory in (".claude", ".claude1", ".claude2"):
            stage.walk("files", f"{directory}/projects")
    else:
        stage.add_programs()
        for relative in dict.fromkeys(PROFILES + options.extra):
            stage.walk("files", relative, globs(SKIP + " " + LOGINS))
        stage.add_logins()
        if not options.no_projects:
            stage.add_projects()
    (stage.root / "notes").write_text("".join(f"{note}\n" for note in stage.notes), errors="surrogateescape")


if __name__ == "__main__":
    main()
