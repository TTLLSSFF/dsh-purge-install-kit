# macOS（Apple Silicon）分发包 · 构建与验证记录

产物（工作区根目录）：

| 文件 | 大小（本地构建） | SHA256（本地构建；CI 侧以 Release 的 SHA256SUMS.txt 为准） |
|---|---|---|
| `dsh-purge-install-kit-macos-arm64.zip` | 10,672,384 B | `56e4d438d2e874d6a5c41adfd2bd6399e0edf453f47341608554f9eb6b450f4c` |
| `dsh-purge-install-kit-macos-arm64.tar.gz` | 9,973,775 B | `637d9bb2cfbb973d0d7210279f9a09b3604d1ed158fa4cd2c9f131cfd23817d6` |

源目录：`macos-arm64/`（1165 条目）。重打：`python tools/pack-macos.py`。

## 包内结构

```
dsh-purge-install-kit-macos-arm64/
  一键安装.command        双击 → tools/setup.sh
  自检.command            双击 → tools/selfcheck.sh（只读）
  换包并重启.command      双击 → tools/swap-asar.sh（官方更新后用）
  卸载.command            双击 → tools/uninstall.sh
  说明.txt                UTF-8 + LF
  tools/
    lib.sh                公共函数（找 app、退出、提权、属主归还）
    setup.sh              安装主脚本（7 步）
    uninstall.sh          卸载还原
    selfcheck.sh          只读自检
    swap-asar.sh          官方更新后换包
    apply-driver.mjs      解包 asar + 打补丁（mac 适配版）
    register-bundle.mjs / unregister-bundle.mjs
    pkg/
      dsh-purge-community-1.9.5.tgz
      plugin-copy/{dsh-purge-community,yaml}
      runtime-min/primary-runtime/dependencies/pnpm   （纯 JS，仅 pnpm）
```

## 与 Windows 版的对应

| Windows | macOS | 差异 |
|---|---|---|
| `一键安装.bat` (chcp 936) | `一键安装.command` | 无代码页问题；UTF-8 + LF |
| `setup.ps1` | `tools/setup.sh` | 注册表/快捷方式定位 → `.app` + Spotlight |
| `taskkill` | `osascript quit` + `pkill -f <exe>` | 先优雅退出，12 秒后强杀 |
| `Start-Process exe` (node 模式) | `ELECTRON_RUN_AS_NODE=1 "$EXE"` | 同一机制 |
| `%USERPROFILE%\.dsh` | `~/.dsh`（回退 `~/Library/Application Support/DeepSeek Harness/dsh-home`） | `apply-driver.mjs` 用 `os.homedir()` |
| `Move-Item app.asar` | `mv app.asar app.asar.bak-<5位>` | 同样在 node 进程退出后做 |
| 免签名 | `codesign --force --sign - --preserve-metadata=entitlements,flags,runtime` | 改过 Resources 必须 ad-hoc 重签，否则可能被 Gatekeeper 拒启 |
| Junction `app\runtime` | `ln -s ../runtime` | 同一目的：桌面 CLI 找到 pnpm |
| 管理员身份运行 | 自动 `sudo env HOME=... ORIG_USER=...` 重跑 | 不用 `sudo -E`（env_reset 可能拒绝） |
| — | `xattr -dr com.apple.quarantine` | 清掉下载标记，避免改完内容被拦 |

## 已验证（本机 Windows + 命令 shim 模拟 macOS）

- 全部 8 个 shell 脚本 `bash -n` 通过；3 个 `.mjs` `node --check` 通过。
- 用假的 `DeepSeek Harness.app` 树（`Contents/{MacOS,Resources,Info.plist}`）+ mac 命令 shim 跑通：
  - `setup.sh --dry-run` 退出 0，计划输出正确；
  - `setup.sh` 完整流程：补齐 runtime pnpm → 跳过退出 → 复制插件 → 注册 bundle 成功 → 调 driver（因平台不是 darwin，在定位宿主处按预期失败，退出码 1，错误信息清晰）；
  - `selfcheck.sh` 输出 8 段报告并写 `自检结果.txt`；
  - `uninstall.sh --skip-host-process` 正确移除注册与插件、走签名分支并退出 0。
- 分发包校验：
  - 1056 条目，所有 `.command` / `.sh` 的 unix 权限位为 `0755`（zip 里写 `external_attr`，Archive Utility 解压会恢复执行位）；
  - 所有脚本 UTF-8 无 BOM、LF；zip 条目全部带 UTF-8 文件名标志；
  - 全包搜索 `15613`、`C:\Users`、`D:\Files`、`AppData\Local\Programs` 均 0 命中；
  - 包内无 `install-log.txt`；pnpm 载荷已剔除 `.exe/.cmd/.bat/.ps1` 与 `win32-x64` 原生模块。

## 真机记录（2026-12-18）

一台 Apple Silicon Mac（Apple M1 Pro，macOS 15.7.9，DSH 0.3.0-rc.2 装在 `/Applications`）跑 `自检.command` 的结果：

- 8 段自检全部 `[OK]`：主程序与外层都是 arm64；`Contents/Resources/runtime` 自带 pnpm 11.28.5（node 24.22.3），安装时不需要补 pnpm。
- `app.asar` 密封、`app` 目录不存在、无 asar 备份 —— 首次安装前状态。
- `Contents/Resources` 与 `~/.dsh` 均可写 → 免管理员密码，不会走 `reexec_as_root` 提权分支。
- `codesign -dv`：`Identifier=com.deepseek.dsh`、`Format=app bundle with Mach-O thin (arm64)`；quarantine 只有 `com.apple.macl com.apple.provenance`。
- 磁盘剩余 14Gi。

据此修正：`lib.sh` 的 `quit_app` 原先兜底 bundle id 写成 `com.deepseek.harness`（并不存在），改为从 `Info.plist` 读 `CFBundleIdentifier`（真机为 `com.deepseek.dsh`）并排在 app 名之前；`selfcheck.sh` 增加 Bundle ID 行与 `Signature/Authority` 摘要。

另：同日 16:19 安装日志（v1.7.24）走到 `[2/6]` 解包时失败：`unexpected entry type, size or link target: lib/native/darwin-arm64/frame-forwarding.node`。原因与 Windows 0.3.0-rc.2 相同——官方构建先写 asar 头、后替换 `app.asar.unpacked` 里的原生模块，头里记录的 size/integrity 是旧值。已把 `lib/extract-asar.js` 的 `verifyStagedAsar` 改为：`unpacked` 条目「存在且是普通文件」即通过（有签名 sidecar 时仍校验摘要），packed 条目仍严格比对 size；两份 plugin-copy 与 `dsh-purge-community-1.7.22.tgz` 同步重打。最小 asar 单测：unpacked 尺寸过期通过、packed 尺寸不符仍报错。

另：同日真机首跑 `一键安装.command` 暴露了 macOS bash 3.2 下 `"$APP）"` 的变量粘连（`line 123: APP… unbound variable`），已在 v1.7.23 修复（全量改 `${VAR}` + `tools/ci/check-bash-utf8.py` 静态守卫）。

## 未验证（必须真机确认）

这台打包机是 Windows，没有 macOS 真机，以下只在代码层面对齐、未端到端跑过：

1. ~~官方 macOS 版 `Contents/Resources` 是否也是 `app.asar` 结构~~ → 真机自检已确认 `app.asar` 在 `Contents/Resources`（密封态）；解包、补丁是否能被 Electron 加载仍待安装验证。
2. `osascript` 退出与 `pkill -f <exe>` 的匹配（按完整主可执行路径，理论上不会误杀）。
3. ad-hoc 重签是否足以让改过 `Resources` 的官方 app 正常启动（失败时脚本会回退 `--deep`，再失败给出手动命令）。
4. `/Applications` 下 app 的提权路径（`sudo env HOME=...`）与 `sudo -u <user> open` 的真实行为。
5. ~~DSH 自带 `resources/runtime` 是否缺 pnpm~~ → 真机自带 pnpm 11.28.5，不缺。

## 真机首跑建议

```bash
cd ~/Downloads/dsh-purge-install-kit-macos-arm64
xattr -dr com.apple.quarantine .          # 去下载标记
chmod +x *.command tools/*.sh            # zip 丢权限时兜底
./自检.command                            # 先只读体检
./一键安装.command                        # 再安装（会要登录密码）
```

装完在 DSH 里让 AI 跑 `purge_status`：补丁应为 `applied`，`layout` 不再是 `asar still sealed`。
失败时回滚：`./卸载.command`（把 `app.asar.bak-*` 改回 `app.asar` 并重签）。

## 2026-12-18 升级插件到 1.8.13 · 适配 DSH 0.3.0-rc.4

- 载荷从 dsh-purge-community 1.7.22 升级到上游 v1.8.13（440 文件、tgz 2,222,824B、sha256 `c23bd17d…`；上游已适配 0.3.0-rc.4 的 rc.1–rc.4 布局与签名原生模块登记）。旧的 1.7.22 tgz 从两份 `tools/pkg` 中移除，两份 plugin-copy 与两份新 tgz 保持一致。
- 从 GitHub 拉取 `deepseek-ai/deepseek-harness` tag `dsh-v0.3.0-rc.4` 源码（clone 在 `_dsh-work/dsh-src`，较工作区外）：`0.3.0-rc.4`。
- 修 #72 `MESSAGES_SYSTEM_CURRENT`：0.3.0-rc.2 与 rc.4 的 `@deepseek-ai/dsh-llm-deepseek/lib/index.js` 已是新结构（`if (text.length === 0) continue;` + `systemUpdates.push` + `else historySystem = [...].join("\n\n")`），旧锚点（`return unsupported("empty in-history system update")`）在 Mac 与 Windows 上都不再匹配（Mac 干净宿主显示 skipped）。在 #72 的 replacements 里**保留旧锚点并新增 0.3.0 新锚点**，替换为同一 marker `// [dsh-purge] messages system field keeps the current prompt`。
- rc.4 验证（Windows x64 官方 0.3.0-rc.4 stable 安装器，sha512 与官方 feed 一致，用 7za 解出 app 并用插件 extract-asar 解包）：`compatibility()` → qualified=true / host_version=0.3.0-rc.4；未打补丁宿主 `patchDrift` → checked 73 / drifted 0 / optionalDrift 0 / chained 1(#88) / missing 1(#83，解包路径非标准布局所致)；`applyPatches` → applied=49 already=8 failed=0 soft=73，之后 #72=applied。
- 在 `@deepseek-ai/dsh-llm-deepseek@0.3.0-rc.4` 与 `0.3.0-rc.2` 的 npm 包上分别验证：新锚点命中且替换文本正确、二次应用幂等、旧锚点仍可用；两个版本的该 `lib/index.js` 字节完全相同（sha256 `01957ea1…`）。

## 2026-12-28 升级插件到 1.9.5 · 适配 DSH 0.4.0-rc.1

- 载荷从 1.8.13 升级到上游 v1.9.5（479 文件、tgz 2,621,928B、sha256 `b09cbc40…`）；上游 1.9.1 起声明适配 DSH Desktop 0.4.0-rc.1（0.4.0 会话模块布局、official stable/develop 归档核对与 sidecar 校验、0.4.0-rc.1 Windows runtime 登记）。旧 1.8.13 tgz 从两份 `tools/pkg` 移除。
- 从 GitHub 拉取 `deepseek-ai/deepseek-harness` tag `dsh-v0.4.0-rc.1` 源码（clone 在 `_dsh-work/dsh-src-040`）；`@deepseek-ai/dsh-llm-deepseek@0.4.0-rc.1` 的 `lib/index.js` 仍为 `if (text.length === 0) continue;` + `systemUpdates.push` 结构，新 #72 锚点精确命中 1 次 → 在 1.9.5 的 new-tools.mjs 上保留旧锚点并追加新锚点。
- 0.4.0-rc.1 隔离验证（官方 Windows x64 stable 安装器 313,304,568B、sha512 与 feed 一致；7za 解包 + extract-asar）：`compatibility()` → qualified=true / host_version=0.4.0-rc.1；未打补丁 `patchDrift` → checked 73 / drifted 0 / optionalDrift 0 / chained 1(#88) / missing 1(#83 非标准布局)；`applyPatches` → applied=49 already=8 failed=0 soft=73，之后 #72=applied。

