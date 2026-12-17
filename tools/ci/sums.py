#!/usr/bin/env python3
# sums.py - 给 dist/ 下的产物生成 SHA256SUMS.txt
# 用法：python tools/ci/sums.py <dist目录>
import hashlib
import os
import sys

# CI 的 Windows runner 默认 stdout 是 cp1252，打印中文会 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main(dist):
    files = sorted(
        f for f in os.listdir(dist)
        if f.endswith((".zip", ".tar.gz")) and os.path.isfile(os.path.join(dist, f))
    )
    if not files:
        sys.exit("dist 下没有产物: " + dist)
    lines = ["%s  %s" % (sha256(os.path.join(dist, f)), f) for f in files]
    out = os.path.join(dist, "SHA256SUMS.txt")
    open(out, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")
    print("\n".join(lines))
    print("written: " + out)


if __name__ == "__main__":
    main(os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "dist"))
