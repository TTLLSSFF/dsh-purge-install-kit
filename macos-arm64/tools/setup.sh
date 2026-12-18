#!/bin/bash
# setup.sh - dsh-purge 一键安装（macOS Apple Silicon / arm64）
#
# 用法：
#   ./tools/setup.sh                 # 自动找 /Applications 里的 DSH
#   ./tools/setup.sh --app "/path/DeepSeek Harness.app"
#   ./tools/setup.sh --dry-run       # 只打印将要做的事
#   ./tools/setup.sh --skip-host-process  # 不关/不启 DSH（排练用）
#
# 和 Windows 版同一套流程：装插件 → 注册 bundle → 解包 app.asar → 打宿主补丁 →
# 换包（app.asar 改名备份）→ ad-hoc 重签 → 启动 DSH。
# macOS 没有 cmd 的 936 代码页问题；分发包内所有脚本都是 UTF-8 + LF。

set -u
SELF="$0"
HERE=$(cd "$(dirname "$0")" && pwd -P)
KIT=$(cd "$HERE/.." && pwd -P)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

DRY=0
SKIP_HOST=0
APP_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run|-n) DRY=1 ;;
    --skip-host-process) SKIP_HOST=1 ;;
    --app) shift; APP_ARG="${1:-}" ;;
    --app=*) APP_ARG="${1#--app=}" ;;
    -h|--help)
      say "用法: setup.sh [--app /path/DeepSeek Harness.app] [--dry-run] [--skip-host-process]"
      exit 0 ;;
    *) warn "未知参数: $1" ;;
  esac
  shift
done

log_init
logline "setup.sh args: app=${APP_ARG:-auto} dry=$DRY skip_host=$SKIP_HOST"

say "============================================================"
say "  dsh-purge 一键安装 · macOS Apple Silicon (arm64)"
say "  DeepSeek Harness 桌面版：插件 + 宿主补丁 + 换包"
say "============================================================"
say ""

# ---------- 0. 找 DSH ----------
say "[0/7] 查找 DeepSeek Harness.app ..."
APP=$(find_app "$APP_ARG" || true)
if [ -z "$APP" ]; then
  bad "  没找到 DeepSeek Harness 桌面版。"
  say ""
  say "  请先确认："
  say "    [1] 已安装 macOS 版 DeepSeek Harness（不是网页版），并能正常打开一次"
  say "    [2] 装在自定义位置时，用参数指定："
  say "          ./tools/setup.sh --app \"/你的路径/DeepSeek Harness.app\""
  say "    [3] Apple Silicon 机器：本包只面向 arm64（M 系列）"
  say ""
  logline "ERR app not found"
  pause_end
  exit 1
fi
EXE=$(app_exe "$APP" || true)
if [ -z "$EXE" ]; then
  bad "  找到了 ${APP}，但读不出主可执行文件（Info.plist 缺 CFBundleExecutable）"
  logline "ERR exe not found in $APP"
  pause_end
  exit 1
fi
RES=$(app_resources "$APP")
ASAR="$RES/app.asar"
APPDIR="$RES/app"
VERSION=$(app_version "$APP")

ok "  app: $APP"
say "  版本: $VERSION"
say "  主程序: $EXE"
logline "APP=$APP"
logline "EXE=$EXE"

MACH=$(uname -m)
APP_ARCH=""
if [ -x /usr/bin/lipo ]; then APP_ARCH=$(/usr/bin/lipo -archs "$EXE" 2>/dev/null || true); fi
say "  架构: 本机=$MACH app=${APP_ARCH:-未知}"
logline "MACH=$MACH APP_ARCH=$APP_ARCH"
if [ "$MACH" != "arm64" ]; then
  warn "  [提示] 当前 shell 不是 arm64（可能开了 Rosetta）。本包面向 M 系列，继续但可能不适用。"
fi
if [ -n "$APP_ARCH" ] && ! printf '%s' "$APP_ARCH" | grep -q "arm64"; then
  warn "  [提示] 这个 app 里没有 arm64 切片（${APP_ARCH}）；这是 Intel 版，本包不适用。"
fi

# ---------- 0.2 权限 ----------
if ! probe_writable "$RES"; then
  reexec_as_root "$SELF" "$@"
  # 提权后如果还写不进去，说明真的没权限
  probe_writable "$RES" || { bad "  [错误] 仍然无法写入 $RES"; pause_end; exit 1; }
fi

# ---------- 0.5 载荷完整性 ----------
TGZ=$(ls "$PKG"/dsh-purge-community-*.tgz 2>/dev/null | head -n 1)
PLUGIN_SRC="$PKG/plugin-copy/dsh-purge-community"
YAML_SRC="$PKG/plugin-copy/yaml"
for need in "$PLUGIN_SRC/package.json" "$YAML_SRC/package.json" "$TGZ" "$HERE/register-bundle.mjs" "$HERE/apply-driver.mjs"; do
  if [ ! -e "$need" ]; then
    bad "  [错误] 安装包不完整，缺少: $need"
    logline "ERR missing $need"
    pause_end
    exit 1
  fi
done
say "  载荷: $(basename "$TGZ")"

DSH_HOME=$(resolve_dsh_home)
export DSH_HOME
PROFILE="$DSH_HOME/profiles/desktop"
say "  DSH_HOME: $DSH_HOME"
logline "DSH_HOME=$DSH_HOME"

say ""
say "  将要执行："
say "    1) 检查/补齐 resources/runtime 的 pnpm（缺才补）"
say "    2) 退出 DSH（${APP}）"
say "    3) 安装插件到 $PROFILE/node_modules"
say "    4) 注册 profile bundle"
say "    5) 解包 app.asar 并打补丁（约 3-10 分钟）"
say "    6) 换包：app.asar -> app.asar.bak-<5位>，并 ad-hoc 重签"
say "    7) 启动 DSH 并自检"
say ""

if [ "$DRY" = "1" ]; then
  ok "DRY RUN：以上为计划，未修改任何文件。"
  logline "DRY RUN end"
  exit 0
fi

# ---------- 1. 运行时 pnpm ----------
say "[1/7] 检查桌面运行时 resources/runtime ..."
RT="$RES/runtime"
PNPM_ENTRY="$RT/primary-runtime/dependencies/pnpm/bin/pnpm.mjs"
if [ -f "$PNPM_ENTRY" ]; then
  ok "  运行时已就绪（官方 pnpm 入口存在）"
else
  SRC_RT="$PKG/runtime-min/primary-runtime/dependencies/pnpm"
  if [ -f "$SRC_RT/bin/pnpm.mjs" ]; then
    mkdir -p "$RT/primary-runtime/dependencies" 2>/dev/null || true
    rm -rf "$RT/primary-runtime/dependencies/pnpm" 2>/dev/null || true
    cp -R "$SRC_RT" "$RT/primary-runtime/dependencies/pnpm" 2>>"$LOG" || true
    if [ -f "$PNPM_ENTRY" ]; then
      ok "  已补齐最小运行时（pnpm 11.28.5，只补插件安装要用的 pnpm）"
    else
      warn "  [注意] 运行时缺失且没补上；插件仍会装好，但以后在面板里装/更新插件可能报 pnpm entry missing"
    fi
  else
    warn "  [注意] 本机 runtime 缺 pnpm，包内也没有可用载荷；插件功能不受影响，面板装插件可能失败"
  fi
fi

# ---------- 2. 退出 DSH ----------
say "[2/7] 结束正在运行的 DSH ..."
if [ "$SKIP_HOST" = "1" ]; then
  say "  演练模式：跳过退出。"
else
  quit_app "$APP" "$EXE" || { pause_end; exit 1; }
fi

# ---------- 3. 安装插件 ----------
say "[3/7] 安装插件到 profile（离线副本）..."
mkdir -p "$PROFILE/node_modules" "$DSH_HOME/local-plugins" 2>>"$LOG"
DEST_PLUGIN="$PROFILE/node_modules/dsh-purge-community"
DEST_YAML="$PROFILE/node_modules/yaml"
rm -rf "$DEST_PLUGIN" "$DEST_YAML" 2>/dev/null || true
cp -R "$PLUGIN_SRC" "$DEST_PLUGIN" 2>>"$LOG" || { bad "  [错误] 复制插件失败"; pause_end; exit 1; }
cp -R "$YAML_SRC" "$DEST_YAML" 2>>"$LOG" || { bad "  [错误] 复制 yaml 失败"; pause_end; exit 1; }
cp -f "$TGZ" "$DSH_HOME/local-plugins/" 2>>"$LOG" || true
ok "  插件已复制: $DEST_PLUGIN"
say "  本地插件包: $DSH_HOME/local-plugins/$(basename "$TGZ")"
# 提权跑时这些文件属主会变成 root：交还给登录用户，否则 DSH 以后改不动。
fix_user_owner "$DEST_PLUGIN" "$DEST_YAML" "$DSH_HOME/local-plugins/$(basename "$TGZ")"

# ---------- 4. 注册 bundle ----------
say "[4/7] 注册 profile bundle ..."
dsh_node "$EXE" "$HERE/register-bundle.mjs" "$PROFILE" "$DSH_HOME/local-plugins/$(basename "$TGZ")" 2>&1 | tee -a "$LOG"
RC=${PIPESTATUS[0]:-1}
if [ "$RC" != "0" ]; then
  bad "  [错误] 注册 bundle 失败，退出码 $RC"
  logline "ERR register exit=$RC"
  pause_end
  exit 1
fi
fix_user_owner "$PROFILE/package.json"

# ---------- 5. 解包 + 打补丁 ----------
say "[5/7] 解包 app.asar 并应用宿主补丁（约 3-10 分钟，请等待）..."
say ""
export DSH_EXE="$EXE"
export DSH_SURFACE="desktop"
export PURGE_PLUGIN_DIR="$DEST_PLUGIN"
dsh_node "$EXE" "$HERE/apply-driver.mjs" 2>&1 | tee -a "$LOG"
RC=${PIPESTATUS[0]:-1}
say ""
if [ "$RC" != "0" ]; then
  bad "  [错误] 补丁应用失败，退出码 ${RC}（详情见上方输出与 ${LOG}）"
  logline "ERR apply exit=$RC"
  pause_end
  exit 1
fi

# ---------- 6. 换包 + 重签 ----------
say "[6/7] 换包（解包目录优先于 app.asar）..."
if [ ! -d "$APPDIR" ]; then
  bad "  [错误] 解包目录不存在：$APPDIR"
  bad "          换包会让 DSH 无应用可加载，已停止。请重跑安装并保留完整输出。"
  logline "ERR app dir missing: $APPDIR"
  pause_end
  exit 1
fi
if [ -f "$ASAR" ]; then
  BAK="$RES/app.asar.bak-$(( (RANDOM % 90000) + 10000 ))"
  if mv "$ASAR" "$BAK" 2>>"$LOG"; then
    ok "  已备份到: $BAK"
    logline "BAK=$BAK"
  else
    bad "  [错误] app.asar 改名失败（还是被占用？先彻底退出 DSH 再重跑）"
    logline "ERR rename asar"
    pause_end
    exit 1
  fi
else
  warn "  app.asar 已不在，说明当前就是解包运行（换包已完成）"
fi

# app/runtime -> resources/runtime（桌面 CLI / 插件安装用）
if [ -d "$APPDIR" ] && [ -f "$PNPM_ENTRY" ] && [ ! -e "$APPDIR/runtime" ]; then
  if ln -s ../runtime "$APPDIR/runtime" 2>>"$LOG"; then
    ok "  已建立 app/runtime -> ../runtime 链接"
  else
    warn "  app/runtime 链接建立失败（可忽略）"
  fi
fi

# 改过 Resources 后原签名失效：ad-hoc 重签，避免 Gatekeeper 拒绝启动。
if command -v codesign >/dev/null 2>&1; then
  say "  重做 ad-hoc 签名（改过 Resources，必须重签）..."
  if codesign --force --sign - --preserve-metadata=entitlements,flags,runtime "$APP" 2>>"$LOG"; then
    ok "  签名完成（保留 entitlements / runtime 标志）"
  elif codesign --force --deep --sign - "$APP" 2>>"$LOG"; then
    ok "  签名完成（--deep 回退）"
  else
    warn "  [注意] 签名失败。若 DSH 打不开，手动执行："
    warn "          sudo codesign --force --deep --sign - \"$APP\""
    logline "WARN codesign failed"
  fi
else
  warn "  没有 codesign，跳过签名"
fi
# 下载来的 app 可能带 quarantine 标记，改完内容会被拦；清掉。
xattr -dr com.apple.quarantine "$APP" >/dev/null 2>&1 || true

# ---------- 7. 启动 + 自检 ----------
fix_user_owner "$DSH_HOME/prompt-inject.md" "$DSH_HOME/dsh-purge" "$PROFILE" "$LOG"
say "[7/7] 启动 DSH ..."
if [ "$SKIP_HOST" = "1" ]; then
  say "  演练模式：跳过启动。"
else
  open_app "$APP"
  sleep 3
  if app_running "$EXE"; then
    ok "  DSH 已启动"
  else
    warn "  没检测到 DSH 进程；请手动双击应用图标，若提示「已损坏」请重跑本脚本的签名步骤"
  fi
fi

say ""
say "------------------------------------------------------------"
say "自检（只读）..."
unset ELECTRON_RUN_AS_NODE 2>/dev/null || true
dsh_node "$EXE" "$DEST_PLUGIN/bin/community.js" selfcheck 2>&1 | tee -a "$LOG" | tail -n 40
say "------------------------------------------------------------"

say ""
ok "============================================================"
ok "  安装完成。"
ok "  - 打开 DSH 后应能看到 Purge 面板（无需再点「应用」）"
ok "  - 验证：在 DSH 里让 AI 运行 purge_status，补丁应显示 applied"
ok "  - 卸载还原：双击同目录的「卸载.command」"
ok "  - 日志：$LOG"
ok "============================================================"
logline "DONE"
pause_end
exit 0
