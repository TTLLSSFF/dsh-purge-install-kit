#!/usr/bin/env python3
# check-bash-utf8.py - 防止「$VAR 紧贴中文」导致 macOS 自带 bash 3.2 报 unbound variable
#
# 事故（2026-12-18 真机）：
#   setup.sh:123  say "    2) 退出 DSH（$APP）"
#   macOS 自带 bash 3.2 把变量名后的全角括号第一字节并进了变量名，报
#     line 123: APP??? unbound variable
#   新版 bash（4+/5，Linux/CI 的 bash -n）不会复现，所以只能静态挡。
#
# 规则：shell 脚本里 $NAME / $1 / $@ / $? 等未加花括号的变量引用，后面紧跟
#       非 ASCII（中文、全角标点等）一律报错；应写成 ${NAME}。
# 另：顺带拦截几个 bash 4+ 专属写法（macOS 自带 3.2 没有）。
#
# 用法：python3 tools/ci/check-bash-utf8.py
import os
import re
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# 未加花括号的变量引用：$name / $1 / $@ / $? / $# / $! / $$ / $* / $-
VAR_RE = re.compile(rb"\$([A-Za-z_][A-Za-z0-9_]*|\d+|[?#!$*@-])")

# bash 4+ 才有的特性（在 macOS 3.2 上会直接报错）
BASH4_PATTERNS = [
    (rb"\breadarray\b", "readarray"),
    (rb"\bmapfile\b", "mapfile"),
    (rb"\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?(,,|\^\^)", "${var,,}/${var^^} 大小写展开"),
    (rb"\bdeclare\s+-A\b", "declare -A"),
    (rb"\blocal\s+-A\b", "local -A"),
    (rb"\|\&", "|&"),
]


def scripts():
    base = os.path.join(ROOT, "macos-arm64")
    for dirpath, dirnames, filenames in os.walk(base):
        dirnames[:] = [d for d in dirnames if d not in {"pkg", "__pycache__", ".git"}]
        for fn in sorted(filenames):
            if fn.endswith((".sh", ".command")):
                yield os.path.join(dirpath, fn)


def main():
    problems = []
    n = 0
    for path in scripts():
        n += 1
        rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
        data = open(path, "rb").read()
        for lineno, line in enumerate(data.split(b"\n"), 1):
            for m in VAR_RE.finditer(line):
                nxt = line[m.end() : m.end() + 1]
                if nxt and nxt[0] >= 0x80:
                    name = m.group(1).decode("ascii", "replace")
                    problems.append(
                        "%s:%d: $%s 后紧跟非 ASCII 字符，macOS bash 3.2 会把它并进变量名；请写成 ${%s}"
                        % (rel, lineno, name, name)
                    )
            # 跳过注释行，避免文档示例误报
            stripped = line.lstrip()
            if stripped.startswith(b"#"):
                continue
            for pat, label in BASH4_PATTERNS:
                if re.search(pat, line):
                    problems.append("%s:%d: 使用了 bash 4+ 特性 %s（macOS 自带 3.2 不支持）" % (rel, lineno, label))

    if problems:
        print("bash 兼容性守卫失败：")
        for p in problems:
            print("  - " + p)
        return 1
    print("bash 兼容性守卫通过：%d 个脚本（无 $VAR 紧贴中文、无 bash 4+ 语法）" % n)
    return 0


if __name__ == "__main__":
    sys.exit(main())
