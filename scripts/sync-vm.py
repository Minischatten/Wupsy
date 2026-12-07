#!/usr/bin/env python3
"""Mirror the Git-known working tree into the macOS test VM copy.

Usage, from anywhere inside this repository:

    python3 scripts/sync-vm.py                      synchronize and verify
    python3 scripts/sync-vm.py --check              verify only, change nothing
    python3 scripts/sync-vm.py --quarantine-extras  also move unknown source files aside

The source state is the working tree content of every file in the Git index,
including uncommitted changes. A tracked symbolic link is allowed when its target
is relative and stays inside the source tree; it is recreated as a link, never
followed. The destination is fixed. Only files that an
earlier synchronization recorded in its manifest are ever deleted. This file is
also sent to the VM and runs there as the receiving side (Python 3.9 or later).
"""
import datetime
import hashlib
import json
import os
import stat
import subprocess
import sys

HOST = "wupsy-vm"
DESTINATION = "WupsyVM/Wupsy"  # relative to the remote home directory
QUARANTINE = "WupsyVM/quarantine"
STATE_DIR = ".wupsy-sync"
# Unknown files below these directories would take part in a build or test run.
BUILD_DIRS = ("Sources", "Tests", "scripts", "Test-Wallpaper")
IGNORED_NAMES = (".DS_Store",)
IGNORED_DIRS = ("__pycache__",)


class SyncError(Exception):
    pass


def affects_build(path, extra=()):
    """Whether a path takes part in a build. `extra` are folders reached through links."""
    if any(path == root or path.startswith(root + "/") for root in extra):
        return True
    first = path.split("/", 1)[0]
    if "/" in path:
        return first in BUILD_DIRS
    return first in BUILD_DIRS or (first.startswith("Package") and first.endswith(".swift"))


def link_roots(links):
    """Folders or files that tracked links lead to; they enter builds through the link."""
    return sorted({os.path.normpath(os.path.join(os.path.dirname(p), t)) for p, t in links.items()})


def validate_links(paths, links):
    """Links must lead to tracked content, never to links, themselves or their own parents."""
    paths = set(paths)
    for path, target in sorted(links.items()):
        checked_link(path, target)
        resolved = os.path.normpath(os.path.join(os.path.dirname(path), target))
        if resolved == path or path.startswith(resolved + "/") or resolved.startswith(path + "/"):
            raise SyncError("symbolic link refers to itself or its own folder: %s" % path)
        parts = resolved.split("/")
        for count in range(1, len(parts) + 1):
            if "/".join(parts[:count]) in links:
                raise SyncError("symbolic link leads through another link: %s -> %r" % (path, target))
        if resolved not in paths and not any(p.startswith(resolved + "/") for p in paths):
            raise SyncError("symbolic link target is not tracked content: %s -> %r" % (path, target))


def checked_path(path):
    """A manifest entry must name a file strictly inside the copy."""
    parts = path.split("/") if isinstance(path, str) else [""]
    if any(p in ("", ".", "..") or "\0" in p for p in parts) or parts[0] in (STATE_DIR, ".git"):
        raise SyncError("unsafe path: %r" % (path,))
    return path


def checked_link(path, target):
    """A tracked symbolic link must point relatively to a place inside the copy."""
    if not target or os.path.isabs(target) or "\0" in target or "\\" in target:
        raise SyncError("unsafe symbolic link %s -> %r" % (path, target))
    resolved = os.path.normpath(os.path.join(os.path.dirname(path), target))
    if resolved in (".", "..") or resolved.startswith("../"):
        raise SyncError("symbolic link leaves the source tree: %s -> %r" % (path, target))
    if resolved.split("/")[0] in (STATE_DIR, ".git"):
        raise SyncError("symbolic link into a reserved folder: %s -> %r" % (path, target))


def fingerprint(full, path):
    """Digest of a regular file or of a tracked relative symbolic link (its target text)."""
    info = os.lstat(full)
    if stat.S_ISLNK(info.st_mode):
        target = os.readlink(full)
        checked_link(path, target)
        return hashlib.sha256(b"symlink:" + os.fsencode(target)).hexdigest() + " l"
    if not stat.S_ISREG(info.st_mode):
        raise SyncError("not a regular file: %s" % full)
    digest = hashlib.sha256()
    with open(full, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest() + (" x" if info.st_mode & stat.S_IXUSR else " -")


def listed(paths, limit=40):
    shown = ["  " + p for p in paths[:limit]]
    if len(paths) > limit:
        shown.append("  ... and %d more" % (len(paths) - limit))
    return "\n".join(shown)


# --- receiving side (runs on the VM) ---


def destination():
    home = os.path.realpath(os.path.expanduser("~"))
    current = home
    for part in DESTINATION.split("/"):
        current = os.path.join(current, part)
        if os.path.islink(current):
            raise SyncError("destination contains a symbolic link: %s" % current)
    return home, current


def guard_destination(root):
    """Refuses anything that is not an empty folder or a Wupsy source copy."""
    if not os.path.exists(root):
        return
    if os.path.lexists(os.path.join(root, ".git")):
        raise SyncError("destination is a Git checkout, refusing to touch it: %s" % root)
    if not os.listdir(root) or os.path.isdir(os.path.join(root, STATE_DIR)):
        return
    try:
        with open(os.path.join(root, "Package.swift"), encoding="utf-8") as handle:
            if 'name: "Wupsy"' in handle.read():
                return
    except OSError:
        pass
    raise SyncError("destination is not a Wupsy source copy: %s" % root)


def check_parents(root, path):
    """No directory on the way to a file may be a symbolic link."""
    current = root
    for part in path.split("/")[:-1]:
        current = os.path.join(current, part)
        if os.path.islink(current):
            raise SyncError("symbolic link inside the copy: %s" % current)


def unknown_files(root, known, extra=()):
    """Files in the copy that would affect a build and that no list names."""
    found = []
    if not os.path.isdir(root):
        return found
    tops = [n for n in sorted(os.listdir(root)) if affects_build(n)]
    tops += [e for e in extra if e.split("/", 1)[0] not in BUILD_DIRS and os.path.lexists(os.path.join(root, e))]
    for name in tops:
        top = os.path.join(root, name)
        if os.path.islink(top) or not os.path.isdir(top):
            if name not in known:
                found.append(name)
            continue
        for folder, dirs, files in os.walk(top):
            links = [d for d in dirs if os.path.islink(os.path.join(folder, d))]
            dirs[:] = sorted(d for d in dirs if d not in IGNORED_DIRS and d not in links)
            for entry in files + links:
                if entry in IGNORED_NAMES:
                    continue
                relative = os.path.relpath(os.path.join(folder, entry), root)
                if relative not in known:
                    found.append(relative)
    return sorted(found)


def read_json(path, fallback):
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except FileNotFoundError:
        return fallback
    except ValueError:
        raise SyncError("damaged synchronization record: %s" % path)


def write_json(path, value):
    temporary = path + ".new"
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump(value, handle, indent=1, sort_keys=True)
        handle.write("\n")
    os.replace(temporary, path)


def prepare(request):
    home, root = destination()
    guard_destination(root)
    records = os.path.join(root, STATE_DIR)
    if os.path.islink(records):
        raise SyncError("symbolic link inside the copy: %s" % records)
    os.makedirs(records, exist_ok=True)
    manifest = os.path.join(records, "manifest.json")
    state = os.path.join(records, "state.json")
    new = {checked_path(p) for p in request["files"]}
    validate_links(new, request["links"])
    previous = {checked_path(p) for p in read_json(manifest, [])}
    # From here on the copy counts as incomplete until finish() succeeds.
    write_json(state, {"status": "incomplete"})
    stale = sorted(previous - new)
    for path in sorted(new | previous):
        check_parents(root, path)
    extras = unknown_files(root, new | previous, link_roots(request["links"]))
    if extras and not request["quarantine"]:
        raise SyncError(
            "unknown files in build directories of the copy:\n%s\n"
            "Nothing was deleted or copied. Check them, then repeat with "
            "--quarantine-extras to move them to ~/%s." % (listed(extras), QUARANTINE)
        )
    if extras:
        stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        target = os.path.join(home, QUARANTINE, stamp)
        for path in extras:
            check_parents(root, path)
            moved = os.path.join(target, path)
            os.makedirs(os.path.dirname(moved), exist_ok=True)
            os.rename(os.path.join(root, path), moved)
        print("Moved %d unknown files to %s:\n%s" % (len(extras), target, listed(extras)))
    # Record old and new names first, so an interrupted run loses track of nothing.
    write_json(manifest, sorted(previous | new))
    removed = []
    for path in stale:
        full = os.path.join(root, path)
        if os.path.lexists(full):
            if os.path.isdir(full) and not os.path.islink(full):
                # A former file that is now a directory of current files.
                if any(p.startswith(path + "/") for p in new):
                    continue
                raise SyncError("expected a file, found a directory: %s" % full)
            os.unlink(full)
            removed.append(path)
    emptied = [p for p in stale] + extras
    for path in emptied:
        folder = os.path.dirname(path)
        while folder:
            try:
                os.rmdir(os.path.join(root, folder))  # only succeeds when empty
            except OSError:
                break
            folder = os.path.dirname(folder)
    write_json(manifest, sorted(new))
    if removed:
        print("Removed %d files that left the source:\n%s" % (len(removed), listed(removed)))


def differences(root, files, links):
    wrong = []
    for path in sorted(files):
        check_parents(root, checked_path(path))
        try:
            if fingerprint(os.path.join(root, path), path) != files[path]:
                wrong.append(path + " (different)")
        except FileNotFoundError:
            wrong.append(path + " (missing)")
    wrong += [p + " (unknown)" for p in unknown_files(root, set(files), link_roots(links))]
    return wrong


def finish(request):
    _, root = destination()
    guard_destination(root)
    validate_links(request["files"], request["links"])
    wrong = differences(root, request["files"], request["links"])
    if wrong:
        raise SyncError("the copy does not match the source:\n%s" % listed(wrong))
    write_json(os.path.join(root, STATE_DIR, "state.json"), dict(request["source"], status="complete"))


def check(request):
    _, root = destination()
    guard_destination(root)
    state = read_json(os.path.join(root, STATE_DIR, "state.json"), {})
    problems = []
    if state.get("status") != "complete":
        problems.append("no completed synchronization is recorded")
    elif state.get("digest") != request["source"]["digest"]:
        problems.append("the last synchronization copied another source state")
    validate_links(request["files"], request["links"])
    problems += differences(root, request["files"], request["links"])
    if problems:
        raise SyncError("verification failed:\n%s" % listed(problems))


def receive(encoded):
    request = json.loads(encoded)
    try:
        {"prepare": prepare, "finish": finish, "check": check}[request["phase"]](request)
    except (SyncError, OSError) as error:
        print("VM: %s" % error, file=sys.stderr)
        return 1
    return 0


# --- sending side (runs in the repository) ---


def git(root, *arguments):
    return subprocess.run(
        ("git", "-C", root) + arguments, check=True, stdout=subprocess.PIPE
    ).stdout


def names(output):
    return [os.fsdecode(n) for n in output.split(b"\0") if n]


def source_state(root):
    if git(root, "ls-files", "-z", "--unmerged"):
        raise SyncError("the index has unresolved merge conflicts")
    deleted = set(names(git(root, "ls-files", "-z", "--deleted")))
    tracked = sorted(set(names(git(root, "ls-files", "-z", "--cached"))) - deleted)
    untracked = names(git(root, "ls-files", "-z", "--others", "--exclude-standard"))
    links = {
        p: os.readlink(os.path.join(root, p)) for p in tracked if os.path.islink(os.path.join(root, p))
    }
    validate_links(tracked, links)
    blocking = [p for p in untracked if affects_build(p, link_roots(links))]
    if blocking:
        raise SyncError(
            "files unknown to Git in build directories would be missing in the VM:\n%s\n"
            "Add them to the index (git add) or move them away." % listed(blocking)
        )
    if untracked:
        print("Not copied, unknown to Git:\n%s" % listed(untracked))
    files = {checked_path(p): fingerprint(os.path.join(root, p), p) for p in tracked}
    if "Package.swift" not in files:
        raise SyncError("Package.swift is missing from the source list")
    lines = "".join("%s %s\n" % (files[p], p) for p in sorted(files))
    head = git(root, "rev-parse", "HEAD").decode().strip()
    changes = git(root, "status", "--porcelain", "--untracked-files=no").decode().splitlines()
    return files, links, {
        "head": head,
        "uncommitted": changes,
        "files": len(files),
        "digest": hashlib.sha256(lines.encode("utf-8", "surrogateescape")).hexdigest(),
    }


def remote(program, phase, **request):
    request["phase"] = phase
    script = "RECEIVER = True\n%s\nsys.exit(receive(%r))\n" % (program, json.dumps(request))
    result = subprocess.run(["ssh", HOST, "python3 -I -"], input=script.encode("utf-8"))
    if result.returncode != 0:
        raise SyncError("%s step failed on %s (exit %d)" % (phase, HOST, result.returncode))


def main(arguments):
    unknown = [a for a in arguments if a not in ("--check", "--quarantine-extras")]
    if unknown or len(arguments) > 1:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        root = os.fsdecode(git(here, "rev-parse", "--show-toplevel").rstrip(b"\n"))
        with open(os.path.abspath(__file__), encoding="utf-8") as handle:
            program = handle.read()
        files, links, source = source_state(root)
        print("Source: HEAD %s, %d files, digest %s" % (source["head"], len(files), source["digest"]))
        if source["uncommitted"]:
            print("Includes uncommitted changes:\n%s" % listed(source["uncommitted"]))
        else:
            print("No uncommitted changes.")
        sys.stdout.flush()
        if "--check" in arguments:
            remote(program, "check", files=files, links=links, source=source)
            print("OK: the VM copy matches this source state.")
            return 0
        remote(program, "prepare", files=sorted(files), links=links, quarantine=bool(arguments))
        copied = subprocess.run(
            ["rsync", "-a", "--checksum", "--from0", "--files-from=-", "./",
             "%s:%s/" % (HOST, DESTINATION)],
            cwd=root,
            input=b"".join(os.fsencode(p) + b"\0" for p in sorted(files)),
        )
        if copied.returncode != 0:
            raise SyncError("rsync failed (exit %d)" % copied.returncode)
        remote(program, "finish", files=files, links=links, source=source)
        print("OK: synchronized and verified. The VM copy is complete.")
        return 0
    except (SyncError, OSError, subprocess.CalledProcessError) as error:
        print("FAILED: %s" % error, file=sys.stderr)
        return 1


if __name__ == "__main__" and not globals().get("RECEIVER"):
    sys.exit(main(sys.argv[1:]))
