#!/usr/bin/env python3
# verify-macos.py - macOS 分发包自检（CI 与本地共用）
# 用法：python tools/ci/verify-macos.py <zip>
import os
import sys
import zipfile

# CI 的 Windows runner 默认 stdout 是 cp1252，打印中文会 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

REQUIRED = [
    "一键安装.command",
    "自检.command",
    "卸载.command",
    "换包并重启.command",
    "说明.txt",
    "tools/setup.sh",
    "tools/lib.sh",
    "tools/uninstall.sh",
    "tools/selfcheck.sh",
    "tools/swap-asar.sh",
    "tools/apply-driver.mjs",
    "tools/pkg/plugin-copy/dsh-purge-community/package.json",
    "tools/pkg/runtime-min/primary-runtime/dependencies/pnpm/bin/pnpm.mjs",
]


def main(path):
    if not os.path.isfile(path):
        print("找不到: " + path)
        return 2
    z = zipfile.ZipFile(path)
    infos = [i for i in z.infolist() if not i.filename.endswith("/")]
    # 包内统一有一层根目录（dsh-purge-install-kit-macos-arm64/），校验时剥掉
    prefix = ""
    if infos:
        first = infos[0].filename
        if "/" in first:
            prefix = first.split("/")[0] + "/"
    names = [i.filename[len(prefix):] if i.filename.startswith(prefix) else i.filename for i in infos]
    name_set = set(names)
    problems = []

    for need in REQUIRED:
        if need not in name_set:
            problems.append("缺文件: " + need)

    # 执行位：Archive Utility 按 external_attr 恢复权限，缺了双击没反应
    for i in infos:
        if i.filename.endswith((".command", ".sh")):
            mode = (i.external_attr >> 16) & 0o777
            if mode != 0o755:
                problems.append("权限不是 0755: %s (%s)" % (i.filename, oct(mode)))

    # 文本脚本必须 UTF-8 无 BOM + LF（CRLF 会让 shebang 变成 /bin/bash^M）
    for i in infos:
        if not i.filename.endswith((".command", ".sh", ".mjs", ".txt")):
            continue
        b = z.read(i)
        if b.startswith(b"\xef\xbb\xbf"):
            problems.append("带 BOM: " + i.filename)
            continue
        if i.filename.endswith((".command", ".sh")) and b"\r\n" in b:
            problems.append("含 CRLF: " + i.filename)
        try:
            b.decode("utf-8")
        except UnicodeDecodeError:
            problems.append("不是 UTF-8: " + i.filename)

    if len(names) < 1000:
        problems.append("条目数异常偏少: %d" % len(names))

    if problems:
        print("macOS 包校验失败：")
        for p in problems:
            print("  - " + p)
        return 1
    print("macOS 包校验通过：%d 条目，%d 字节" % (len(names), os.path.getsize(path)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else ""))
