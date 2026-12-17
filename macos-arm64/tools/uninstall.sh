#!/bin/bash
# uninstall.sh - dsh-purge 卸载还原（macOS / arm64）
# 恢复原版 DSH：删掉解包目录、把 app.asar.bak-* 改回 app.asar、移除插件注册、重签、重启。
# 不做任何联网动作，也不动 prompt-inject.md（那是用户文件）。

set -u
SELF="$0"
HERE=$(cd "$(dirname "$0")" && pwd -P)
KIT=$(cd "$HERE/.." && pwd -P)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

SKIP_HOST=0
APP_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --skip-host-process) SKIP_HOST=1 ;;
    --app) shift; APP_ARG="${1:-}" ;;
    --app=*) APP_ARG="${1#--app=}" ;;
    -h|--help) say "用法: uninstall.sh [--app /path/DeepSeek Harness.app] [--skip-host-process]"; exit 0 ;;
    *) warn "未知参数: $1" ;;
  esac
  shift
done

log_init
logline "uninstall.sh app=${APP_ARG:-auto} skip_host=$SKIP_HOST"

say "============================================================"
say "  dsh-purge 卸载还原（恢复原版 DSH）· macOS arm64"
say "============================================================"
say ""

APP=$(find_app "$APP_ARG" || true)
if [ -z "$APP" ]; then
  bad "  没找到 DeepSeek Harness.app。"
  say "  装在自定义位置时：./tools/uninstall.sh --app \"/你的路径/DeepSeek Harness.app\""
  pause_end
  exit 1
fi
EXE=$(app_exe "$APP" || true)
if [ -z "$EXE" ]; then
  bad "  读不出主可执行文件: $APP"
  pause_end
  exit 1
fi
RES=$(app_resources "$APP")
ASAR="$RES/app.asar"
APPDIR="$RES/app"
ok "  app: $APP"
logline "APP=$APP"

if ! probe_writable "$RES"; then
  reexec_as_root "$SELF" "$@"
  probe_writable "$RES" || { bad "  [错误] 仍然无法写入 $RES"; pause_end; exit 1; }
fi

DSH_HOME=$(resolve_dsh_home)
export DSH_HOME
PROFILE="$DSH_HOME/profiles/desktop"

# ---------- 1. 退出 ----------
say "[1/5] 关闭 DSH ..."
if [ "$SKIP_HOST" = "1" ]; then
  say "  演练模式：跳过。"
else
  quit_app "$APP" "$EXE" || { pause_end; exit 1; }
fi

# ---------- 2. 恢复 app.asar ----------
say "[2/5] 恢复原始 app.asar ..."
# 多个备份时取最新修改的那个（官方更新可能留下旧的 .bak）
BAK=$(ls -t "$RES"/app.asar.purge-*.bak "$RES"/app.asar.bak-* "$RES"/app.asar.bak 2>/dev/null | head -n 1)

if [ -n "$BAK" ] && [ -f "$BAK" ]; then
  say "  使用备份: $BAK"
  if [ -d "$APPDIR" ]; then
    say "  删除补丁目录 resources/app ..."
    rm -rf "$APPDIR" 2>>"$LOG" || warn "  删除失败（可手动删）: $APPDIR"
  fi
  if [ -f "$ASAR" ]; then
    rm -f "$ASAR" 2>>"$LOG" || true
  fi
  if mv "$BAK" "$ASAR" 2>>"$LOG"; then
    ok "  已还原 app.asar"
    logline "restored asar from $BAK"
  else
    bad "  [错误] 还原失败；请手动把 $BAK 改名为 app.asar"
    logline "ERR restore asar"
  fi
else
  warn "  没发现 app.asar 备份（可能从未换包），跳过。"
fi
for stale in "$RES/app.dshpurge-prev" "$RES/app.dshpurge-next"; do
  if [ -e "$stale" ]; then
    rm -rf "$stale" 2>/dev/null && ok "  已清理解包残留 $(basename "$stale")" || warn "  清理失败（可手动删）: $stale"
  fi
done

# ---------- 3. 移除插件与注册 ----------
say "[3/5] 移除插件与注册 ..."
if [ -f "$HERE/unregister-bundle.mjs" ] && [ -f "$PROFILE/package.json" ]; then
  dsh_node "$EXE" "$HERE/unregister-bundle.mjs" "$PROFILE" 2>&1 | tee -a "$LOG"
  fix_user_owner "$PROFILE/package.json"
fi
NM_PLUGIN="$PROFILE/node_modules/dsh-purge-community"
if [ -d "$NM_PLUGIN" ]; then
  rm -rf "$NM_PLUGIN" 2>>"$LOG" && ok "  已移除 profile 里的插件副本" || warn "  移除失败（可手动删）: $NM_PLUGIN"
fi
LP="$DSH_HOME/local-plugins"
if [ -d "$LP" ]; then
  for f in "$LP"/dsh-purge-community-*.tgz; do
    [ -f "$f" ] || continue
    rm -f "$f" 2>/dev/null && ok "  已删除本地插件包 $(basename "$f")" || warn "  删除失败（可手动删）: $f"
  done
fi
[ -d "$PROFILE/node_modules/yaml" ] && say "  注：node_modules/yaml 保留（可能被其他插件共用）"
[ -f "$DSH_HOME/prompt-inject.md" ] && say "  注：保留 $DSH_HOME/prompt-inject.md（用户文件，不需要可手动删）"

# ---------- 4. 重签 ----------
say "[4/5] 重做 ad-hoc 签名 ..."
if command -v codesign >/dev/null 2>&1; then
  if codesign --force --sign - --preserve-metadata=entitlements,flags,runtime "$APP" 2>>"$LOG" \
    || codesign --force --deep --sign - "$APP" 2>>"$LOG"; then
    ok "  签名完成"
  else
    warn "  签名失败；若 DSH 打不开，手动执行：sudo codesign --force --deep --sign - \"$APP\""
  fi
else
  warn "  没有 codesign，跳过"
fi
xattr -dr com.apple.quarantine "$APP" >/dev/null 2>&1 || true

# ---------- 5. 启动 ----------
say "[5/5] 启动 DSH ..."
if [ "$SKIP_HOST" = "1" ]; then
  say "  演练模式：跳过启动。"
else
  open_app "$APP"
  sleep 3
  if app_running "$EXE"; then ok "  DSH 已启动"; else warn "  没检测到 DSH 进程，请手动打开应用"; fi
fi

say ""
ok "============================================================"
ok "  卸载还原完成：DSH 已回到原版（app.asar + 原签名）。"
ok "  若要彻底清除：删 $DSH_HOME/prompt-inject.md 与 $DSH_HOME/dsh-purge*"
ok "============================================================"
logline "DONE"
pause_end
exit 0
