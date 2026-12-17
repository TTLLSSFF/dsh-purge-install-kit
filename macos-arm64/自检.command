#!/bin/bash
# 安装前只读自检
# 双击即可运行；Terminal 会打开并显示过程。
cd "$(dirname "$0")" || exit 1
exec /bin/bash "$PWD/tools/selfcheck.sh" "$@"
