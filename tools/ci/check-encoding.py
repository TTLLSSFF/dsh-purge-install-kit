#!/usr/bin/env python3
# check-encoding.py - 分发链路编码守卫
#
# 背景（2026-12-16 事故）：.bat 存成 UTF-8 无 BOM，cmd 按系统代码页 936 解析，
# 中文多字节吞掉同行后续字符（DeepSeek → pSeek、exit → xit），整行语句破碎。
# 所以：分发包内 bat 与用户可见 txt 必须是 ANSI(GBK) + CRLF。
#
# 用法：python tools/ci/check-encoding.py
import os
import sys

# CI 的 Windows runner 默认 stdout 是 cp1252，打印中文会 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SKIP_DIRS = {"pkg", "__pycache__", ".git", "dist", "node_modules"}


def targets():
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fn in filenames:
            if fn.lower().endswith((".bat", ".cmd")):
                yield os.path.join(dirpath, fn)
            # tools 下的中文说明 txt 也走同一条分发链路
            elif fn.lower().endswith(".txt") and os.sep + "tools" in dirpath + os.sep:
                yield os.path.join(dirpath, fn)


def main():
    bad = []
    n = 0
    for p in targets():
        n += 1
        rel = os.path.relpath(p, ROOT)
        b = open(p, "rb").read()
        if b.startswith(b"\xef\xbb\xbf"):
            bad.append((rel, "带 UTF-8 BOM"))
            continue
        try:
            b.decode("gbk")
        except UnicodeDecodeError as e:
            bad.append((rel, "不是合法 GBK: %s" % e))
            continue
        if b"\n" in b.replace(b"\r\n", b""):
            bad.append((rel, "存在裸 LF（应为 CRLF）"))
    if bad:
        print("编码守卫失败：")
        for rel, why in bad:
            print("  - %s: %s" % (rel, why))
        return 1
    print("编码守卫通过：%d 个 bat/cmd/txt 均为 GBK + CRLF" % n)
    return 0


if __name__ == "__main__":
    sys.exit(main())
