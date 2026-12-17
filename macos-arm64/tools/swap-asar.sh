#!/bin/bash
# swap-asar.sh - 官方更新 DSH 后重新换包（不重装插件、不改 profile）
# 场景：DSH 自动更新把 resources/app.asar 重新封包，之前解包出来的 resources/app 不再被加载。
# 做法：确认解包目录里有补丁 → 退出 DSH → app.asar 改名备份 → 重签 → 启动。

set -u
SELF="$0"
HERE=$(cd "$(dirname "$0")" && pwd -P)
KIT=$(cd "$HERE/.." && pwd -P)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

APP_ARG=""
case "${1:-}" in
  --app) shift; APP_ARG="${1:-}" ;;
  --app=*) APP_ARG="${1#--app=}" ;;
esac

log_init
say "============================================================"
say "  dsh-purge 换包并重启 · macOS arm64"
say "  官方更新后：让解包目录重新接管（补丁立即生效）"
say "============================================================"
say ""

APP=$(find_app "$APP_ARG" || true)
if [ -z "$APP" ]; then
  bad "  没找到 DeepSeek Harness.app。"
  say "  用参数指定：./tools/swap-asar.sh --app \"/路径/DeepSeek Harness.app\""
  pause_end
  exit 1
fi
EXE=$(app_exe "$APP" || true)
RES=$(app_resources "$APP")
ASAR="$RES/app.asar"
APPDIR="$RES/app"
AI_BASE=$(ls -d "$APPDIR"/*/node_modules/@deepseek-ai "$APPDIR"/node_modules/@deepseek-ai 2>/dev/null | head -n 1)

ok "  app: $APP"
say "  主程序: $EXE"

if ! probe_writable "$RES"; then
  reexec_as_root "$SELF" "$@"
fi

if [ -z "$AI_BASE" ]; then
  bad "  解包目录里没有 @deepseek-ai：$APPDIR"
  say "  先把补丁打到宿主上（双击「一键安装.command」），再来换包。"
  logline "ERR ai base missing under $APPDIR"
  pause_end
  exit 1
fi
say "  ai_base: $AI_BASE"

if [ ! -f "$ASAR" ]; then
  ok "  app.asar 已不在，当前就是解包运行，无需换包。"
else
  say "[1/3] 关闭 DSH ..."
  quit_app "$APP" "$EXE" || { pause_end; exit 1; }

  say "[2/3] 备份并改名 app.asar ..."
  BAK="$RES/app.asar.bak-$(( (RANDOM % 90000) + 10000 ))"
  if mv "$ASAR" "$BAK" 2>>"$LOG"; then
    ok "  已备份到 $BAK"
  else
    bad "  [错误] 改名失败（可能还被占用）。彻底退出 DSH 后重试。"
    logline "ERR rename asar"
    pause_end
    exit 1
  fi
fi

say "[3/3] 重签并启动 DSH ..."
if command -v codesign >/dev/null 2>&1; then
  if codesign --force --sign - --preserve-metadata=entitlements,flags,runtime "$APP" 2>>"$LOG" \
    || codesign --force --deep --sign - "$APP" 2>>"$LOG"; then
    ok "  签名完成"
  else
    warn "  签名失败；若打不开请手动：sudo codesign --force --deep --sign - \"$APP\""
  fi
fi
xattr -dr com.apple.quarantine "$APP" >/dev/null 2>&1 || true
open_app "$APP"
sleep 3
if app_running "$EXE"; then ok "  DSH 已启动"; else warn "  没检测到 DSH 进程，请手动打开应用"; fi

say ""
say "完成后可在 DSH 里跑一次自检："
say "  ELECTRON_RUN_AS_NODE=1 \"$EXE\" \"$HOME/.dsh/profiles/desktop/node_modules/dsh-purge-community/bin/community.js\" selfcheck"
logline "DONE"
pause_end
exit 0
