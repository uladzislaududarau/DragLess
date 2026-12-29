#!/usr/bin/env python3
"""Prints the latest macOS screenshots, newest first: 10, or as many as you ask (shots.py 25).

A screenshot is recognised by the mark macOS itself puts on the file, so the
system language and the file name do not matter, and ordinary pictures and
screen recordings stay out. Default screenshot names can contain non-breaking
spaces, which break a retyped path, so the script prints short links in
~/.cache/dragless instead.
"""
import ctypes
import os
import re
import subprocess
import sys
import time
from pathlib import Path

DEFAULT = 10
MAX_WAIT = 15  # s: the file lands on disk after ~6 s, the thumbnail process lives ~6 s longer
# The Codex sandbox may forbid writing to the home folder; the second option is for that case.
LINK_DIRS = [Path.home() / ".cache" / "dragless",
             Path(os.environ.get("TMPDIR", "/tmp")) / f"dragless-{os.getuid()}"]
READABLE = {".png", ".jpg", ".jpeg", ".gif", ".webp"}
CONVERT = {".heic", ".tiff", ".tif"}
MARK = b"com.apple.metadata:kMDItemIsScreenCapture"
OWN_NAME = re.compile(r"\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d_\d+\.\w+")


def is_screenshot(path):
    libc = ctypes.CDLL(None)
    libc.getxattr.restype = ctypes.c_ssize_t
    libc.getxattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p,
                              ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
    return libc.getxattr(os.fsencode(path), MARK, None, 0, 0, 0) >= 0


def folder():
    r = subprocess.run(["defaults", "read", "com.apple.screencapture", "location"],
                       capture_output=True, text=True)
    chosen = Path(r.stdout.strip()).expanduser() if r.stdout.strip() else None
    return chosen if chosen and chosen.is_dir() else Path.home() / "Desktop"


def thumbnail_open():
    """True or False, or None when the sandbox does not let us look at processes."""
    code = subprocess.run(["pgrep", "-x", "screencaptureui"], capture_output=True).returncode
    return {0: True, 1: False}.get(code)


def wait_for_saving():
    """Waits until macOS saves the shots whose thumbnail is still in the corner of the screen."""
    if thumbnail_open() is None:
        time.sleep(3)  # cannot check; part of the delay passed while the agent was starting us
        return True
    end = time.time() + MAX_WAIT
    while thumbnail_open():
        if time.time() > end:
            return False
        time.sleep(0.25)
    return True


def screenshots(where):
    found = []
    for p in where.iterdir():
        if p.name.startswith(".") or p.suffix.lower() not in READABLE | CONVERT:
            continue
        try:
            if is_screenshot(p):
                found.append((p.stat().st_birthtime, p))
        except FileNotFoundError:  # moved or deleted while we were looking
            continue
    return sorted(found, reverse=True)


def writable_dir():
    for d in LINK_DIRS:
        try:
            d.mkdir(parents=True, exist_ok=True, mode=0o700)
            if d.stat().st_uid != os.getuid():
                continue
            probe = d / f".probe-{os.getpid()}"
            probe.touch()
            probe.unlink()
            return d
        except OSError:
            continue
    return None


def short_path(taken, src, links):
    if links is None:
        return src
    stem = time.strftime("%Y-%m-%d_%H-%M-%S", time.localtime(taken)) + f"_{src.stat().st_ino}"
    if src.suffix.lower() in CONVERT:
        out = links / f"{stem}.jpg"
        if not out.exists():
            r = subprocess.run(["sips", "-s", "format", "jpeg", str(src), "--out", str(out)],
                               capture_output=True)
            if r.returncode or not out.exists():
                return src
        return out
    out = links / (stem + src.suffix.lower())
    if out.is_symlink() and os.readlink(out) != str(src):  # the screenshot was renamed or moved
        out.unlink()
    if not out.is_symlink():
        out.symlink_to(src)
    return out


def clean(links, keep):
    """Removes our own old links and nothing else."""
    for old in links.iterdir():
        if old.name not in keep and OWN_NAME.fullmatch(old.name) and not old.is_dir():
            old.unlink()


def ago(seconds):
    m = int(seconds // 60)
    if m < 1:
        return "just now"
    if m < 60:
        return f"{m} min ago"
    if m < 60 * 24:
        return f"{m // 60} h ago"
    return f"{m // (60 * 24)} d ago"


def main(count=DEFAULT):
    if sys.platform != "darwin":
        print("This skill works on macOS and Windows only.")
        return
    saved = wait_for_saving()
    where = folder()
    try:
        every = screenshots(where)
    except FileNotFoundError:  # the folder does not exist
        every = []
    except PermissionError:
        print(f"No access to {where}. Tell the user: System Settings → Privacy & Security → "
              "Files and Folders, then allow access for the app this chat runs in.")
        return
    shots = every[:count]
    if not shots:
        print(f"No screenshots in {where}. Tell the user: press Cmd+Shift+5 → Options and check "
              "that screenshots are saved to a folder, not to the clipboard.")
        return
    links = writable_dir()
    keep = set()
    for i, (taken, src) in enumerate(shots, 1):
        path = short_path(taken, src, links)
        keep.add(path.name)
        clock = time.strftime("%b %d %H:%M:%S", time.localtime(taken))
        print(f"{i}. {path} ({clock}, {ago(time.time() - taken)})")
    if links:
        clean(links, keep)
    if len(every) > len(shots):
        print(f"Shown: {len(shots)} of {len(every)}. For more, run this script with a number.")
    if not saved:
        print("Warning: the thumbnail is still on the screen, the newest screenshot may not be saved yet.")


if __name__ == "__main__":
    asked = sys.argv[1] if len(sys.argv) > 1 else ""
    main(max(1, int(asked)) if asked.isdecimal() else DEFAULT)
