#!/usr/bin/env python3
# pack-all.py - 把 Windows / macOS 两个包合成一个跨平台整合包
#
# 结构：
#   dsh-purge-install-kit-all/
#     Windows/            双击 一键安装.bat
#     macOS-arm64/        双击 一键安装.command
#     使用说明.txt
#     SHA256SUMS.txt      两个平台包的校验值（便于核对来源）
#
# 关键点：复制 zip 条目时保留 external_attr，macOS 的 .command/.sh 解压后仍是 0755。
#
# 用法：
#   python tools/pack-all.py --windows dist/a.zip --macos dist/b.zip [--out dist]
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
NAME = "dsh-purge-install-kit-all"
WIN_DIR = "Windows"
MAC_DIR = "macOS-arm64"

README = """dsh-purge 一键安装 · 跨平台整合包
============================================================

这个包里有两端的一键安装包，解压后按你的系统进对应目录：

  Windows\\            双击「一键安装.bat」
  macOS-arm64\\        双击「一键安装.command」

Windows
  · 双击 一键安装.bat，全程自动（找 DSH → 装插件 → 打补丁 → 换包 → 启动）。
  · 卸载：双击 卸载.bat。
  · 详细说明见 Windows\\说明.txt。

macOS（Apple Silicon / M 系列）
  · 双击 一键安装.command；若提示「无法验证开发者」，右键 → 打开，
    或在终端执行：xattr -dr com.apple.quarantine .
  · 装在 /Applications 的 app 归 root，脚本会自动提权（输入登录密码）。
  · 卸载：双击 卸载.command；官方更新后：双击 换包并重启.command。
  · 详细说明见 macOS-arm64\\说明.txt。

共同点
  · 安装会关闭正在运行的 DSH，请先保存对话。
  · 会备份原 app.asar（Windows: app.asar.bak-*；macOS 同样），卸载可还原。
  · 日志：Windows 为 install-log.txt；macOS 为 install-log.txt（包根目录）。

SHA256SUMS.txt 里是打包时两个平台 zip 的校验值；整合包本身没有再做一次
自校验（内容就是那两个 zip 解开的文件，逐文件可比对）。
"""


def read_entries(path, prefix):
    out = []
    with zipfile.ZipFile(path) as z:
        infos = [i for i in z.infolist() if not i.filename.endswith("/")]
        # macOS 包自带一层根目录，剥掉，避免整合包里出现 Windows/x/y 的深一层结构
        tops = {i.filename.split("/")[0] for i in infos if "/" in i.filename}
        strip = ""
        if len(tops) == 1 and infos and all("/" in i.filename for i in infos):
            strip = tops.pop() + "/"
        for info in infos:
            name = info.filename[len(strip):] if strip and info.filename.startswith(strip) else info.filename
            out.append((NAME + "/" + prefix + "/" + name, z.read(info), info.external_attr))
    return out


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    args = sys.argv[1:]
    win = mac = None
    out_dir = ROOT
    if "--windows" in args:
        win = args[args.index("--windows") + 1]
    if "--macos" in args:
        mac = args[args.index("--macos") + 1]
    if "--out" in args:
        out_dir = os.path.abspath(args[args.index("--out") + 1])
    if not win or not mac:
        sys.exit("用法: pack-all.py --windows <zip> --macos <zip> [--out DIR]")
    for p in (win, mac):
        if not os.path.isfile(p):
            sys.exit("找不到: " + p)

    os.makedirs(out_dir, exist_ok=True)
    entries = read_entries(win, WIN_DIR) + read_entries(mac, MAC_DIR)
    sums = "".join(
        "%s  %s\n" % (sha256(p), os.path.basename(p)) for p in (win, mac)
    )

    path = os.path.join(out_dir, NAME + ".zip")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name, data, attr in entries:
            info = zipfile.ZipInfo(name)
            info.date_time = (2026, 12, 17, 0, 0, 0)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = attr or ((0o644 | 0o100000) << 16)
            z.writestr(info, data)
        for name, text in (("使用说明.txt", README), ("SHA256SUMS.txt", sums)):
            info = zipfile.ZipInfo(NAME + "/" + name)
            info.date_time = (2026, 12, 17, 0, 0, 0)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = (0o644 | 0o100000) << 16
            z.writestr(info, text.encode("utf-8"))

    print(
        "all: %s  %d 条目  %d 字节  sha256=%s"
        % (path, len(entries) + 2, os.path.getsize(path), sha256(path))
    )


if __name__ == "__main__":
    main()
