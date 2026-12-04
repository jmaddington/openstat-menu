"""Unpack a zip that may hold one .app bundle and nothing else.   python3 -I unpack_app.py <zip> <AppName.app> <empty dir>

The same parser validates and extracts, and every entry is judged before any is written.
AIDEV-NOTE: symlinks are allowed only because Sparkle.framework is built from them. A link must be
relative with no ".." (so it can never point outside the app) and nothing may be stored beneath one.
"""
import os
import stat
import sys
import zipfile

MAX_BYTES = 500 << 20
MAX_LINK = 1024


def is_link(i):
    return stat.S_IFMT(i.external_attr >> 16) == stat.S_IFLNK


def link_problem(target):
    parts = target.split("/")
    if not target or target.startswith("/") or "\\" in target or "\0" in target or any(p in ("", ".", "..") for p in parts):
        return f"unsafe link target {target!r}"
    return None


def problem(z, infos, app):
    seen = set()
    links = {i.filename.rstrip("/").casefold() for i in infos if is_link(i)}
    for i in infos:
        name, parts = i.filename, i.filename.rstrip("/").split("/")
        kind = stat.S_IFMT(i.external_attr >> 16)
        if parts[0] != app or any(p in ("", ".", "..") for p in parts) or "\\" in name or "\0" in name or i.orig_filename != name:
            return f"unexpected path {name!r}"
        if kind == stat.S_IFLNK:
            if i.is_dir() or i.file_size > MAX_LINK:
                return f"bad link {name!r}"
            try:
                target = z.read(i).decode("utf-8")
            except UnicodeDecodeError:
                return f"bad link {name!r}"
            if why := link_problem(target):
                return f"{why} at {name!r}"
        elif kind not in (0, stat.S_IFREG, stat.S_IFDIR) or (kind == stat.S_IFDIR) != i.is_dir() and kind != 0:
            return f"not a plain file {name!r}"
        # Nothing may be written through a link.
        if any("/".join(parts[:n]).casefold() in links for n in range(1, len(parts))):
            return f"entry beneath a link {name!r}"
        # macOS volumes ignore case: two spellings would be one file.
        key = name.rstrip("/").casefold()
        if key in seen:
            return f"duplicate {name!r}"
        seen.add(key)
    if sum(i.file_size for i in infos) > MAX_BYTES:
        return "too large"
    return None if seen else "empty"


def unpack(path, app, out):
    if os.listdir(out):
        raise ValueError("output folder isn't empty")
    with zipfile.ZipFile(path) as z:
        infos = z.infolist()
        if why := problem(z, infos, app):
            raise ValueError(why)
        for i in infos:
            if is_link(i):
                continue
            # open() also refuses an entry whose local header disagrees with the directory.
            dest = os.path.join(out, *i.filename.rstrip("/").split("/"))
            if i.is_dir():
                os.makedirs(dest, exist_ok=True)
                continue
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            mode = 0o755 if (i.external_attr >> 16) & 0o111 else 0o644
            with z.open(i) as src, os.fdopen(os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode), "wb") as dst:
                while chunk := src.read(1 << 20):
                    dst.write(chunk)
        # Links last, so no file above could have been written through one.
        for i in infos:
            if is_link(i):
                dest = os.path.join(out, *i.filename.split("/"))
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                os.symlink(z.read(i).decode("utf-8"), dest)


if __name__ == "__main__":
    try:
        unpack(*sys.argv[1:4])
    except Exception as e:
        print(f"::error title=Build archive refused::{e}")
        sys.exit(1)
