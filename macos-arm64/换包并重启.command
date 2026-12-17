#!/bin/bash
# 官方更新后重新换包
# 双击即可运行；Terminal 会打开并显示过程。
cd "$(dirname "$0")" || exit 1
exec /bin/bash "$PWD/tools/swap-asar.sh" "$@"
