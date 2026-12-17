#!/usr/bin/env python3
# pack-windows.py - 打包 Windows 一键安装包（CI 与本地共用）
#
# 与手工 robocopy + Compress-Archive 的差别：
#   * 白名单收集，不靠排除法，天然不会把 install-log.txt / 自检结果.txt / 旧 tgz 带进去
#   * 根目录那个 0 字节的 "启动" 是历史遗留，明确排除
#   * bat / txt 是 GBK+CRLF，按字节原样复制，不做任何重新编码
#
# 用法：python tools/pack-windows.py [--out DIR]
import os
import sys
import hashlib
import zipfile

# CI 的 Windows runner 默认 stdout 是 cp1252，打印中文会 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = "dsh-purge-install-kit"
OUT_DIR = ROOT
if "--out" in sys.argv:
    OUT_DIR = os.path.abspath(sys.argv[sys.argv.index("--out") + 1])

# 根目录白名单：双击入口 + 说明
ROOT_FILES = ["一键安装.bat", "卸载.bat", "换包并重启.bat", "说明.txt"]
# tools 下白名单（不含 pkg，pkg 单独递归）
TOOLS_FILES = [
    "README.txt",
    "apply-driver.mjs",
    "find-dsh.ps1",
    "register-bundle.mjs",
    "selfcheck.ps1",
    "setup.ps1",
    "start-install.cmd",
    "start-uninstall.cmd",
    "swap-asar.ps1",
    "uninstall.ps1",
    "unregister-bundle.mjs",
    "一键安装-自动定位版.bat",
    "修复说明-20261114.txt",
    "修复说明-20261115.txt",
    "先跑我-自检.bat",
    "卸载还原.bat",
    "安装验证.txt",
    "诊断-DSH在哪.bat",
]
SKIP_NAMES = {"install-log.txt", "自检结果.txt", ".DS_Store", "Thumbs.db", "desktop.ini"}
SKIP_DIRS = {"__pycache__", ".git"}


def collect():
    """返回 [(绝对路径, 包内相对路径)]。缺文件直接报错，避免静默少打包。"""
    items = []
    missing = []
    for name in ROOT_FILES:
        p = os.path.join(ROOT, name)
        if os.path.isfile(p):
            items.append((p, name))
        else:
            missing.append(name)
    for name in TOOLS_FILES:
        p = os.path.join(ROOT, "tools", name)
        if os.path.isfile(p):
            items.append((p, "tools/" + name))
        else:
            missing.append("tools/" + name)
    pkg = os.path.join(ROOT, "tools", "pkg")
    if not os.path.isdir(pkg):
        missing.append("tools/pkg")
    else:
        for dirpath, dirnames, filenames in os.walk(pkg):
            dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
            for fn in sorted(filenames):
                if fn in SKIP_NAMES:
                    continue
                full = os.path.join(dirpath, fn)
                rel = os.path.relpath(full, ROOT).replace(os.sep, "/")
                items.append((full, rel))
    if missing:
        sys.exit("安装包不完整，缺少:\n  " + "\n  ".join(missing))
    return items


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    items = collect()
    path = os.path.join(OUT_DIR, NAME + ".zip")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for full, rel in items:
            info = zipfile.ZipInfo(rel)
            info.date_time = (2026, 12, 17, 0, 0, 0)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = (0o644 | 0o100000) << 16
            with open(full, "rb") as fh:
                z.writestr(info, fh.read())
    h = hashlib.sha256(open(path, "rb").read()).hexdigest()
    print("zip: %s  %d 条目  %d 字节  sha256=%s" % (path, len(items), os.path.getsize(path), h))


if __name__ == "__main__":
    main()
