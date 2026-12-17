#!/bin/bash
# 双击安装 dsh-purge（macOS arm64）
# 双击即可运行；Terminal 会打开并显示过程。
cd "$(dirname "$0")" || exit 1
exec /bin/bash "$PWD/tools/setup.sh" "$@"
