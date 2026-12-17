#!/usr/bin/env python3
# pack-macos.py - 把 macos-arm64/ 打成可分发的 zip 与 tar.gz
#
# 为什么不用 Compress-Archive / zip：
#   Windows 打的 zip 不记录 unix 权限位，macOS 解压后 .command / .sh 没有执行位，
#   双击无反应（要么手 chmod，要么被用户当"坏了"）。这里给每个条目写 external_attr，
#   Archive Utility 解压时会恢复 0755。
#
# 用法：python tools/pack-macos.py [--out DIR]
import os
import sys
import hashlib
import tarfile
import zipfile

# CI 的 Windows runner 默认 stdout 是 cp1252，打印中文会 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "macos-arm64")
NAME = "dsh-purge-install-kit-macos-arm64"
OUT_DIR = ROOT
if "--out" in sys.argv:
    OUT_DIR = os.path.abspath(sys.argv[sys.argv.index("--out") + 1])

SKIP = {"install-log.txt", "自检结果.txt", ".DS_Store"}
EXEC_EXT = (".command", ".sh")


def walk():
    for dirpath, dirnames, filenames in os.walk(SRC):
        dirnames[:] = sorted(d for d in dirnames if d not in {"__pycache__", ".git"})
        for fn in sorted(filenames):
            if fn in SKIP or fn.startswith("._"):
                continue
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, SRC).replace(os.sep, "/")
            yield full, rel


def mode_for(rel):
    return 0o755 if rel.endswith(EXEC_EXT) else 0o644


def build_zip(path):
    n = 0
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for full, rel in walk():
            arc = NAME + "/" + rel
            info = zipfile.ZipInfo(arc)
            info.date_time = (2026, 12, 17, 0, 0, 0)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = (mode_for(rel) | 0o100000) << 16
            with open(full, "rb") as fh:
                z.writestr(info, fh.read())
            n += 1
    return n


def build_tar(path):
    n = 0
    # gzip 头默认写当前时间，会让同一份源码每次打出的 sha256 都不同；
    # mtime=0 让 tar.gz 可复现（CI 里便于比对）。
    import gzip
    with open(path, "wb") as raw:
        with gzip.GzipFile(filename="", mode="wb", compresslevel=9, mtime=0, fileobj=raw) as gz:
            with tarfile.open(fileobj=gz, mode="w") as t:
                for full, rel in walk():
                    info = t.gettarinfo(full, arcname=NAME + "/" + rel)
                    info.mode = mode_for(rel)
                    info.uid = info.gid = 0
                    info.uname = info.gname = ""
                    info.mtime = 1765900000
                    with open(full, "rb") as fh:
                        t.addfile(info, fh)
                    n += 1
    return n


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    if not os.path.isdir(SRC):
        sys.exit("找不到源目录: " + SRC)
    zpath = os.path.join(OUT_DIR, NAME + ".zip")
    tpath = os.path.join(OUT_DIR, NAME + ".tar.gz")
    nz = build_zip(zpath)
    nt = build_tar(tpath)
    print("zip   : %s  %d 条目  %d 字节  sha256=%s" % (zpath, nz, os.path.getsize(zpath), sha256(zpath)))
    print("tar.gz: %s  %d 条目  %d 字节  sha256=%s" % (tpath, nt, os.path.getsize(tpath), sha256(tpath)))


if __name__ == "__main__":
    main()
