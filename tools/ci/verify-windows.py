#!/usr/bin/env python3
# verify-windows.py - Windows 分发包自检（CI 与本地共用）
# 用法：python tools/ci/verify-windows.py <zip>
import os
import re
import sys
import zipfile

# CI 的 Windows runner 默认 stdout 是 cp1252，打印中文会 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

REQUIRED = [
    "一键安装.bat",
    "卸载.bat",
    "说明.txt",
    "tools/setup.ps1",
    "tools/apply-driver.mjs",
    "tools/register-bundle.mjs",
    "tools/selfcheck.ps1",
    "tools/pkg/plugin-copy/dsh-purge-community/package.json",
    "tools/pkg/plugin-copy/yaml/package.json",
    "tools/pkg/runtime-min/primary-runtime/dependencies/pnpm/bin/pnpm.mjs",
]
# 本机绝对路径不能进包（2026-11-20 事故：install-log.txt 带本机路径）
# 只看文本文件；二进制（.node/.exe）里可能有上游构建机路径，不代表本机信息。
TEXT_EXT = (".bat", ".cmd", ".txt", ".ps1", ".mjs", ".md", ".json", ".yml", ".yaml")
USER_PATH = re.compile(rb"C:\\Users\\([^\\\r\n]+)\\")
# 文档示例与 CI 构建机的用户名，不算泄漏
ALLOWED_USERS = {b"me", b"Default", b"Default User", b"Public", b"runneradmin", b"<username>"}
HARD_LEAKS = [rb"D:\\Files\\Project-Files"]


def main(path):
    if not os.path.isfile(path):
        print("找不到: " + path)
        return 2
    z = zipfile.ZipFile(path)
    names = [n.replace("\\", "/") for n in z.namelist() if not n.endswith("/")]
    name_set = set(names)
    problems = []

    for need in REQUIRED:
        if need not in name_set:
            problems.append("缺文件: " + need)

    if any(n.endswith("install-log.txt") for n in names):
        problems.append("包内出现 install-log.txt（运行时产物，含本机路径）")
    if any(n.endswith("自检结果.txt") for n in names):
        problems.append("包内出现 自检结果.txt（运行时产物）")
    tgz = [n for n in names if re.search(r"dsh-purge-community-[^/]+\.tgz$", n)]
    if len(tgz) != 1:
        problems.append("tgz 数量应为 1，实际 %d: %s" % (len(tgz), tgz))

    leaks = []
    for n in names:
        if not n.lower().endswith(TEXT_EXT):
            continue
        try:
            b = z.read(n)
        except Exception:
            continue
        hit = False
        for pat in HARD_LEAKS:
            if re.search(pat, b):
                hit = True
        for m in USER_PATH.finditer(b):
            if m.group(1) not in ALLOWED_USERS:
                hit = True
        if hit:
            leaks.append(n)
    if leaks:
        problems.append("含本机绝对路径: " + ", ".join(leaks[:5]))

    if len(names) < 1000:
        problems.append("条目数异常偏少: %d" % len(names))

    if problems:
        print("Windows 包校验失败：")
        for p in problems:
            print("  - " + p)
        return 1
    print("Windows 包校验通过：%d 条目，%d 字节" % (len(names), os.path.getsize(path)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else ""))
