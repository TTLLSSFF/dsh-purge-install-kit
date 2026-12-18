#!/bin/bash
# selfcheck.sh - 只读自检：判断这台 Mac 能不能用 dsh-purge 一键安装包
# 不修改任何文件；结果同时打印并写入包根目录的 自检结果.txt

set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
KIT=$(cd "$HERE/.." && pwd -P)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

OUT="$KIT/自检结果.txt"
APP_ARG=""
case "${1:-}" in
  --app) shift; APP_ARG="${1:-}" ;;
  --app=*) APP_ARG="${1#--app=}" ;;
esac

LINES=""
add() { LINES="$LINES$1
"; say "$1"; }
t() { if [ "$1" = "1" ]; then add "  [OK]   $2"; else add "  [缺]   $2"; fi; }

add "============================================================"
add "  dsh-purge 一键安装包 · 安装前自检（只读，不改任何文件）"
add "  时间: $(date '+%Y-%m-%d %H:%M:%S')"
add "============================================================"
add ""
add "计算机      : $(scutil --get ComputerName 2>/dev/null || hostname)"
add "用户        : $(id -un)"
add "系统        : macOS $(sw_vers -productVersion 2>/dev/null) ($(sw_vers -buildVersion 2>/dev/null))"
add "芯片        : $(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -m)  /  uname -m = $(uname -m)"
add "终端架构    : $(arch 2>/dev/null)"
add ""

# ---------- 1. 定位 DSH ----------
add "[1] DSH 桌面版"
APP=$(find_app "$APP_ARG" || true)
RES=""
if [ -z "$APP" ]; then
  t 0 "常见位置都没找到 DeepSeek Harness.app"
  add "         装在别处时带参数重跑: ./tools/selfcheck.sh --app \"/路径/DeepSeek Harness.app\""
else
  t 1 "app: $APP"
  EXE=$(app_exe "$APP" || true)
  add "         版本: $(app_version "$APP")"
  add "         主程序: ${EXE:-（读不到）}"
  if [ -n "$EXE" ]; then
    add "         架构: $(/usr/bin/lipo -archs "$EXE" 2>/dev/null || echo 未知)"
    t 1 "app 内能找到主可执行文件"
  else
    t 0 "app 内找不到主可执行文件"
  fi
  RES=$(app_resources "$APP")
fi
add ""

if [ -n "$RES" ]; then
  # ---------- 2. 运行时 ----------
  add "[2] 桌面运行时 Contents/Resources/runtime（装/更新插件靠它跑 pnpm）"
  PNPM="$RES/runtime/primary-runtime/dependencies/pnpm/bin/pnpm.mjs"
  if [ -f "$PNPM" ]; then t 1 "pnpm 入口: $PNPM"; else t 0 "pnpm 入口: $PNPM"; fi
  [ -f "$RES/runtime/versions.json" ] && add "         $(tr -s ' \n' ' ' <"$RES/runtime/versions.json" | cut -c1-160)"
  add ""

  # ---------- 3. 宿主形态 ----------
  add "[3] 宿主形态（密封 asar / 已解包）"
  add "  app.asar   : $([ -f "$RES/app.asar" ] && echo yes || echo no)"
  add "  app 目录   : $([ -d "$RES/app" ] && echo yes || echo no)"
  if [ -L "$RES/app/runtime" ]; then
    add "  app/runtime: 符号链接 -> $(readlink "$RES/app/runtime" 2>/dev/null)"
  elif [ -d "$RES/app/runtime" ]; then
    add "  app/runtime: 目录（非链接）"
  else
    add "  app/runtime: 不存在（装插件时才会建）"
  fi
  add "  asar 备份  : $(ls -1 "$RES"/app.asar.bak-* "$RES"/app.asar.bak "$RES"/app.asar.purge-*.bak 2>/dev/null | wc -l | tr -d ' ') 个"
  add ""

  # ---------- 4. 权限 ----------
  add "[4] 权限"
  if probe_writable "$RES"; then
    t 1 "Contents/Resources 可写（换包/解包需要）"
    add "         -> 可直接安装，不需要管理员密码"
  else
    t 0 "Contents/Resources 不可写（换包/解包需要管理员权限）"
    add "         -> 一键安装会自动提权（sudo 提示输入登录密码）"
  fi
  DSH_HOME_PROBE=$(resolve_dsh_home)
  mkdir -p "$DSH_HOME_PROBE" 2>/dev/null || true
  if probe_writable "$DSH_HOME_PROBE"; then t 1 "DSH 数据目录可写: $DSH_HOME_PROBE"; else t 0 "DSH 数据目录不可写: $DSH_HOME_PROBE"; fi
  add ""

  # ---------- 5. 签名 ----------
  add "[5] 代码签名（改过 Resources 后需要重签）"
  add "  Bundle ID: $(app_bundle_id "$APP")"
  if command -v codesign >/dev/null 2>&1; then
    SIGN=$(codesign -dv "$APP" 2>&1 | grep -E 'Identifier=|Format=|Signature=|Authority=|TeamIdentifier=' | head -n 5 | tr '\n' ' ')
    add "  $SIGN"
    t 1 "codesign 可用"
  else
    t 0 "codesign 不可用（罕见，系统自带）"
  fi
  XQ=$(xattr "$APP" 2>/dev/null | tr '\n' ' ')
  add "  quarantine: ${XQ:-（无）}"
  add ""
fi

# ---------- 6. profile ----------
add "[6] 插件 profile"
DSH_HOME=$(resolve_dsh_home)
PROF="$DSH_HOME/profiles/desktop"
t "$([ -d "$PROF" ] && echo 1 || echo 0)" "profile 目录: $PROF"
PLUG="$PROF/node_modules/dsh-purge-community/package.json"
if [ -f "$PLUG" ]; then
  V=$(grep -m1 '"version"' "$PLUG" 2>/dev/null | sed -E 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/')
  add "         已装 dsh-purge-community 版本: $V"
else
  add "         未装 dsh-purge-community（这次会装）"
fi
PJF="$PROF/package.json"
if [ -f "$PJF" ]; then
  if grep -q '"dsh-purge-community"' "$PJF" 2>/dev/null; then
    REG="已注册"
  else
    REG="未注册"
  fi
  add "         bundle 注册: $REG"
fi
add ""

# ---------- 7. 磁盘 ----------
add "[7] 磁盘"
DF=$(df -h / 2>/dev/null | tail -n 1)
add "  / 剩余: $(printf '%s' "$DF" | awk '{print $4}')"
add ""

# ---------- 8. 结论 ----------
add "[8] 结论"
if [ -n "$RES" ]; then
  add "  可以双击「一键安装.command」安装。"
  add "  若双击没反应：在「终端」里 cd 到本目录后执行 ./一键安装.command"
else
  add "  先安装 macOS 版 DeepSeek Harness 并打开一次，再跑一键安装包。"
fi
add ""
add "把这份 自检结果.txt 发回即可判断对方能否安装。"
add ""

printf '%s' "$LINES" >"$OUT" 2>/dev/null && say "已写入: $OUT"
