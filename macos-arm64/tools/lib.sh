#!/bin/bash
# lib.sh - dsh-purge macOS (Apple Silicon) 安装包公共函数
# 兼容 macOS 自带 bash 3.2：不用关联数组、mapfile、${var,,}、readlink -f、sed -i。
# 约定：本文件只定义函数与常量，不执行动作。

set -o pipefail 2>/dev/null || true

# KIT = 包根目录（tools 的上一级）。所有脚本都从自身位置推导，不依赖当前目录。
if [ -z "${KIT:-}" ]; then
  KIT=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd -P)
fi
TOOLS="$KIT/tools"
PKG="$TOOLS/pkg"
LOG="${LOG:-$KIT/install-log.txt}"

APP_NAME_DEFAULT="DeepSeek Harness"

say()  { printf '%s\n' "$*"; }
ok()   { printf '\033[32m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*"; }
bad()  { printf '\033[31m%s\033[0m\n' "$*"; }
logline() { printf '%s\n' "$*" >>"$LOG" 2>/dev/null || true; }

log_init() {
  : >"$LOG" 2>/dev/null || true
  logline "=== dsh-purge macOS install $(date '+%Y-%m-%d %H:%M:%S') ==="
  logline "kit=$KIT"
  logline "user=$(id -un) uid=$(id -u) arch=$(uname -m) macos=$(sw_vers -productVersion 2>/dev/null)"
}

# 找一个可用的 .app。优先参数/环境变量，其次标准位置，最后 Spotlight。
# 输出：绝对路径；找不到输出空。
find_app() {
  local cand=""
  if [ -n "${1:-}" ]; then cand="$1"; fi
  if [ -z "$cand" ] && [ -n "${DSH_APP:-}" ]; then cand="$DSH_APP"; fi
  if [ -n "$cand" ]; then
    cand="${cand%/}"
    case "$cand" in
      *.app) if [ -d "$cand" ]; then (cd "$cand" && pwd -P); return 0; fi ;;
      *) if [ -d "$cand" ] && [ -d "$cand/Contents" ]; then (cd "$cand" && pwd -P); return 0; fi ;;
    esac
    return 1
  fi
  local p
  for p in \
    "/Applications/DeepSeek Harness.app" \
    "/Applications/DSH Desktop.app" \
    "$HOME/Applications/DeepSeek Harness.app" \
    "$HOME/Applications/DSH Desktop.app" ; do
    if [ -d "$p" ]; then (cd "$p" && pwd -P); return 0; fi
  done
  # 用户把 app 拖到别处：Spotlight 兜底（只取第一条，且必须在本机卷上）
  local hit
  hit=$(mdfind "kMDItemFSName == \"DeepSeek Harness.app\"c" 2>/dev/null | head -n 1)
  if [ -z "$hit" ]; then
    hit=$(mdfind "kMDItemFSName == \"DSH Desktop.app\"c" 2>/dev/null | head -n 1)
  fi
  if [ -n "$hit" ] && [ -d "$hit" ]; then (cd "$hit" && pwd -P); return 0; fi
  return 1
}

# .app 内的主可执行文件。
app_exe() {
  local app="$1" name=""
  if [ -f "$app/Contents/Info.plist" ] && [ -x /usr/libexec/PlistBuddy ]; then
    name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist" 2>/dev/null | tr -d '\r')
  fi
  if [ -n "$name" ] && [ -x "$app/Contents/MacOS/$name" ]; then
    printf '%s\n' "$app/Contents/MacOS/$name"
    return 0
  fi
  # 回退：Contents/MacOS 下第一个可执行普通文件
  local f
  for f in "$app"/Contents/MacOS/*; do
    if [ -f "$f" ] && [ -x "$f" ]; then printf '%s\n' "$f"; return 0; fi
  done
  return 1
}

app_resources() { printf '%s\n' "$1/Contents/Resources"; }

app_version() {
  local app="$1" v=""
  if [ -f "$app/Contents/Info.plist" ] && [ -x /usr/libexec/PlistBuddy ]; then
    v=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null | tr -d '\r')
  fi
  printf '%s\n' "${v:-未知}"
}

# 从 Info.plist 取 CFBundleIdentifier（真机实测官方 app 是 com.deepseek.dsh）。
app_bundle_id() {
  local app="$1" id=""
  if [ -f "$app/Contents/Info.plist" ] && [ -x /usr/libexec/PlistBuddy ]; then
    id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null | tr -d '\r')
  fi
  printf '%s\n' "${id:-com.deepseek.dsh}"
}

# 用 app 自带的 Electron 以 node 模式跑脚本（macOS 没有 guaranteed 的独立 node）。
# 用法：dsh_node "$EXE" script.mjs [args...]
dsh_node() {
  local exe="$1"; shift
  ELECTRON_RUN_AS_NODE=1 "$exe" "$@"
}

# 精确判断 app 是否在运行（按主可执行路径匹配，避免误杀同名进程）。
app_pids() {
  local exe="$1"
  pgrep -f "$exe" 2>/dev/null || true
}

app_running() { [ -n "$(app_pids "$1")" ]; }

# 优雅退出：先 AppleScript，等 12 秒，再按 exe 精确 kill。
quit_app() {
  local app="$1" exe="$2" i=0
  if ! app_running "$exe"; then
    say "      DSH 未运行"
    return 0
  fi
  say "      正在请求 DSH 退出（请先保存对话）..."
  local aname bid
  aname=$(basename "$app" .app)
  bid=$(app_bundle_id "$app")
  # 先按 bundle id（真机实测 com.deepseek.dsh），再按 app 名兜底；都失败就等 12 秒后 kill。
  osascript -e "tell application id \"$bid\" to quit" >/dev/null 2>&1 || \
    osascript -e "tell application \"$aname\" to quit" >/dev/null 2>&1 || true
  while [ "$i" -lt 24 ]; do
    if ! app_running "$exe"; then
      say "      DSH 已退出"
      return 0
    fi
    sleep 0.5
    i=$((i + 1))
  done
  warn "      12 秒内没退出，强制结束进程"
  pkill -f -- "$exe" 2>/dev/null || true
  sleep 2
  if app_running "$exe"; then
    pkill -9 -f -- "$exe" 2>/dev/null || true
    sleep 1
  fi
  if app_running "$exe"; then
    bad "      [错误] 无法结束 DSH 进程，请手动退出后重跑"
    return 1
  fi
  return 0
}

# 启动 app（sudo 场景下交回原用户，避免 app 以 root 运行）。
open_app() {
  local app="$1"
  if [ "$(id -u)" -eq 0 ] && [ -n "${ORIG_USER:-}" ]; then
    sudo -u "$ORIG_USER" open "$app" 2>/dev/null || open "$app"
  else
    open "$app"
  fi
}

# 目标目录可写性探测（真正写一个临时文件，比 -w 准）。
probe_writable() {
  local dir="$1" f
  [ -d "$dir" ] || return 1
  f="$dir/.dsh-purge-probe-$$"
  if ( : >"$f" ) 2>/dev/null; then rm -f "$f" 2>/dev/null; return 0; fi
  return 1
}

# 需要管理员权限时原地提权重跑。
# 不用 sudo -E（macOS 默认 env_reset，普通用户可能被拒），改用 `sudo env VAR=... cmd`
# —— env 作为 sudo 的子进程显式赋值，不依赖 sudoers 的 SETENV 权限。
reexec_as_root() {
  local self="$1"; shift
  if [ "$(id -u)" -eq 0 ]; then return 0; fi
  local abs="$self"
  case "$self" in
    /*) : ;;
    *) abs="$(cd "$(dirname "$self")" && pwd -P)/$(basename "$self")" ;;
  esac
  say ""
  warn "  DSH 装在系统目录，修改需要管理员权限；下面会提示输入你的登录密码。"
  logline "reexec with sudo: $abs"
  # 用 /bin/bash 显式启动，避免解压丢了脚本执行位时提权重跑失败
  exec sudo env "HOME=$HOME" "ORIG_USER=$(id -un)" "DSH_HOME=${DSH_HOME:-}" /bin/bash "$abs" "$@"
}

# 提权跑完后，把本次写进用户目录的文件交还用户（否则以后 DSH/pnpm 改不动）。
fix_user_owner() {
  [ "$(id -u)" -eq 0 ] || return 0
  [ -n "${ORIG_USER:-}" ] || return 0
  local g p
  g=$(id -gn "$ORIG_USER" 2>/dev/null || echo staff)
  for p in "$@"; do
    if [ -e "$p" ]; then chown -R "$ORIG_USER:$g" "$p" 2>/dev/null || true; fi
  done
}

# DSH 数据目录：优先 DSH_HOME，其次 ~/.dsh，最后官方桌面壳的 dsh-home。
resolve_dsh_home() {
  if [ -n "${DSH_HOME:-}" ]; then printf '%s\n' "$DSH_HOME"; return 0; fi
  if [ -d "$HOME/.dsh" ]; then printf '%s\n' "$HOME/.dsh"; return 0; fi
  local alt="$HOME/Library/Application Support/DeepSeek Harness/dsh-home"
  if [ -d "$alt" ]; then printf '%s\n' "$alt"; return 0; fi
  printf '%s\n' "$HOME/.dsh"
}

# 播放结束提示：双击运行时窗口不会自动关，等用户看完。
pause_end() {
  if [ "${NO_PAUSE:-}" = "1" ]; then return 0; fi
  if [ -t 0 ]; then
    printf '\n按回车关闭本窗口 ...'
    read -r _ || true
  fi
}
