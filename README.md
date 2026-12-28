# dsh-purge 一键安装包（Windows + macOS）

[![build-install-kits](https://github.com/TTLLSSFF/dsh-purge-install-kit/actions/workflows/build.yml/badge.svg)](https://github.com/TTLLSSFF/dsh-purge-install-kit/actions/workflows/build.yml)
[![release](https://img.shields.io/github/v/release/TTLLSSFF/dsh-purge-install-kit?include_prereleases&label=release)](https://github.com/TTLLSSFF/dsh-purge-install-kit/releases)

给 DeepSeek Harness 桌面版装 [dsh-purge-community](https://www.npmjs.com/package/dsh-purge-community) 的可分发包：
**Windows 双击 `.bat`、macOS（Apple Silicon）双击 `.command`**，自动完成「找 DSH → 装插件 → 解包 app.asar → 打宿主补丁 → 换包 → 启动」。

- 插件版本：`1.9.5`（上游 v1.9.5 + 本地 #72 新锚点适配）
- 适配宿主：DSH `0.4.0-rc.1`（兼容 `0.4.0-alpha.1 ~ rc.1`、`0.3.0-rc.1 ~ rc.5`、`0.2.2-rc.x`、`0.2.1-rc.x`）
- 构建产物不入库，由 GitHub Actions 统一打包

## 用哪一个

| 平台 | 包 | 入口 |
|---|---|---|
| Windows | `dsh-purge-install-kit.zip` | `一键安装.bat` |
| macOS Apple Silicon | `dsh-purge-install-kit-macos-arm64.zip`（或 `.tar.gz`） | `一键安装.command` |
| 两端整合 | `dsh-purge-install-kit-all.zip` | `Windows/` 或 `macOS-arm64/` |

Release 页面（[releases](https://github.com/TTLLSSFF/dsh-purge-install-kit/releases)）附带 `SHA256SUMS.txt`；每次 push 的构建产物在 Actions 的 artifacts 里。

## 仓库结构

```
.
├─ 一键安装.bat / 卸载.bat / 换包并重启.bat / 说明.txt   Windows 入口（GBK + CRLF）
├─ tools/                         Windows 实现（PowerShell + mjs），含 pkg 载荷
│   ├─ setup.ps1 / uninstall.ps1 / selfcheck.ps1 / swap-asar.ps1
│   ├─ apply-driver.mjs           解包 asar + 打补丁（由 setup 调用）
│   ├─ pack-windows.py            打 Windows 包（CI 与本地共用）
│   └─ pkg/                       dsh-purge-community 1.9.5 + yaml + 最小 pnpm 运行时
├─ macos-arm64/                   macOS 实现（bash 3.2 + 同一套 mjs）
│   ├─ 一键安装.command / 自检.command / 卸载.command / 换包并重启.command
│   ├─ tools/{lib,setup,uninstall,selfcheck,swap-asar}.sh
│   └─ tools/{apply-driver,register-bundle,unregister-bundle}.mjs
├─ tools/pack-macos.py            打 macOS 包（zip 写 0755 + tar.gz）
├─ tools/pack-all.py              合成跨平台整合包
├─ tools/ci/                      CI 守卫与校验
└─ .github/workflows/build.yml    两端构建 → 整合包 → tag 发布
```

## 本地构建

需要 Python 3.10+（两端打包都只依赖标准库）。

```bash
python tools/pack-windows.py --out dist
python tools/pack-macos.py   --out dist
python tools/pack-all.py --windows dist/dsh-purge-install-kit.zip \
                        --macos   dist/dsh-purge-install-kit-macos-arm64.zip --out dist
python tools/ci/sums.py dist
```

macOS 上也可以直接跑（`python3`），产物与 CI 一致。

## CI 做了什么

`.github/workflows/build.yml`，push / PR / 手动触发：

1. **Windows job**（`windows-latest`）
   - 编码守卫：所有 `.bat` / `.cmd` / 用户可见 `.txt` 必须是 **GBK + CRLF**（UTF-8 会被 cmd 按 936 解析成乱码并吞字，2026-12-16 踩过）
   - PowerShell 语法检查（`Parser::ParseFile`）
   - 打包 + 校验（必需文件、tgz 唯一、无 `install-log.txt`、无本机绝对路径）
2. **macOS 校验 job**（`ubuntu-latest`）
   - 不用 `macos-*` runner：本仓库下 arm64 配置不可用、`macos-13` 已退役；
     这里做的是脚本语法 + 纯 Python 打包，与 runner 架构无关
   - `bash -n`（runner 自带 bash）+ Docker `bash:3.2` 再验一遍（失败不阻断）
   - 冒烟：`setup.sh --app /nonexistent` 必须在参数校验阶段干净退出 1
   - 打包 + 校验（`.command`/`.sh` 权限位 0755、UTF-8 无 BOM、无 CRLF）
3. **整合包 job**（`ubuntu-latest`，依赖前两个）
   - 从源码重打两端（不从 artifact 解压，避免上传下载丢 unix 权限位）
   - `pack-all.py` 合成 `dsh-purge-install-kit-all.zip`，生成 `SHA256SUMS.txt`
   - **打 tag（`v*`）时**发布 GitHub Release

## 安装包里发生了什么

两端流程一致，都是可逆的：

1. 定位 `.app` / `DeepSeek Harness.exe`
2. 缺 `resources/runtime` 时补最小 pnpm（只补插件安装要用的部分）
3. 复制插件到 `~/.dsh/profiles/desktop/node_modules/dsh-purge-community`，登记 profile bundle
4. 用宿主自带的 Electron（`ELECTRON_RUN_AS_NODE=1`）跑 `apply-driver.mjs`：把 `resources/app.asar` 解包成 `resources/app` 并写入宿主补丁
5. 换包：原 `app.asar` 改名 `app.asar.bak-<5位>`，让解包目录生效
6. macOS 额外做 ad-hoc 重签（`codesign --force --sign - --preserve-metadata=entitlements,flags,runtime`）并清 `com.apple.quarantine`，否则 Gatekeeper 会拒绝启动改过内容的 app
7. 启动 DSH，跑一次只读自检

卸载只需要把 `app.asar.bak-*` 改回 `app.asar`、删掉 `resources/app` 和插件副本（脚本已封装）。

## 已知限制

- **macOS / 0.4.0-rc.1 验证范围**：2026-12-18 在 Apple M1 Pro / macOS 15.7.9 / DSH 0.3.0-rc.2 上完成过真机安装（当时插件 1.7.22，补丁 63/72 applied、0 pending；#72 已在 1.8.13 起补 0.3.0 新锚点）。2026-12-28 插件 1.9.5 + DSH 0.4.0-rc.1 在官方 Windows x64 rc.1 解包副本上回归通过（drifted 0、apply failed 0、#72 applied）；arm64 Mac + 0.4.0-rc.1 真机未复测。构建记录见 `macOS打包说明.md`。
- macOS 只支持 Apple Silicon（arm64）；Intel 机器不适用。
- 修改官方 app 内部文件会让原签名失效，安装脚本会 ad-hoc 重签；如果 DSH 后续自动更新，需要重新双击「换包并重启」。
- 安装需要关闭正在运行的 DSH（会提示保存对话）。

## 许可

分发脚本 MIT。`tools/pkg/` 下的 `dsh-purge-community` 与 `yaml` 载荷遵循其各自许可证（见包内 `LICENSE` / `NOTICE.md`）。
