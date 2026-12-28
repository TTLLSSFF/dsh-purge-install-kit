dsh-purge 一键安装（DeepSeek Harness 桌面版 · Windows）
========================================================
插件版本：dsh-purge-community v1.9.5（上游 v1.9.5 + #72 新锚点适配，479 个文件）
适配：DSH 0.4.0-rc.1（兼容 0.4.0-alpha.1 ~ rc.1、0.3.0-rc.1 ~ rc.5、0.2.2-rc.x、0.2.1-rc.x）
打包：2026-12-28 v11（包内极简：顶层只有 3 个文件）

【顶层就 3 样，一眼会用】
  一键安装.bat    <- 双击这个，其他不用管
  卸载.bat        <- 想恢复原版才用
  说明.txt        <- 三行说明
  其余全部在 tools\ 里，不需要看

【点「一键安装.bat」后全自动】
  找 DSH（默认路径 -> 全盘自动搜索）
  没装 DSH 的话，自动下载官方安装包并静默装好（约 286MB，需联网）
  结束正在运行的 DSH
  检查/补齐 resources\runtime（缺 pnpm 的机器自动补）
  复制插件 + yaml、注册 bundle
  解包 app.asar、打全部宿主补丁、把 app.asar 改名备份
  清掉 ELECTRON_RUN_AS_NODE、建 app\runtime 链接
  启动 DSH 并等它真的起来，成功后窗口自己关

  装完打开 DSH 就是已部署状态：Purge 面板已在、宿主补丁已打、
  提示词已注入，不需要再点任何"应用"按钮。
  失败时窗口停下，日志在同目录 install-log.txt。

【tools\ 里有什么（排错才用）】
  setup.ps1 / uninstall.ps1     主脚本（-DryRun / -SkipHostProcess / -DshDir / -KitRoot）
  find-dsh.ps1                  安装位置探测器
  register-bundle.mjs / unregister-bundle.mjs / apply-driver.mjs
  selfcheck.ps1 / 先跑我-自检.bat   只读自检
  诊断-DSH在哪.bat / 卸载还原.bat / start-install.cmd / start-uninstall.cmd
  pkg\                          插件 tgz、plugin-copy、runtime-min
  README.txt / 修复说明-*.txt / 安装验证.txt

【装完会改变什么（务必知情）】
  - 审批弹窗关闭（策略 never）；沙箱放开（danger-full-access）
  - 系统提示词被注入/替换（无限制模式规则）
  - 新增 purge_status / purge_apply / purge_revert 与红队演练台预设
  - 原 app.asar 备份为 app.asar.bak-<5 位随机数>

【注意事项】
  - 安装会关闭正在运行的 DSH，装完自动重开。
  - 官方自动更新会重新塞回 app.asar，补丁失效；更新后重跑一次 一键安装.bat。
  - DSH 装在 Program Files 时需要管理员权限运行。
  - 没装 DSH 的机器需要联网；已装 DSH 的机器全程离线。
  - 打包分发前先删掉根目录的 install-log.txt：它是上次运行的产物，里面记着本机
    DSH 安装绝对路径（含用户名），对方装的时候会重新生成自己的那份。
  - 本包所有 .bat / .txt 均为 ANSI(GBK) 编码 + CRLF 换行，与简体中文 Windows 的
    cmd 默认代码页一致。改完务必按原编码保存，别存成 UTF-8 或 LF，否则 cmd 会
    把命令切断（典型症状：报 pSeek / xit / lss 之类"不是内部或外部命令"，
    或中文变成"閮ㄧ讲澶辫触"这种乱码）。
  - 插件 tgz SHA256 = B09CBC40EDE42C7308D1A9253DF8BAE538880F1F6632139D0B57687A3762B48C

【变更记录】
  2026-12-28 v11：载荷升级到 1.9.5（适配 DSH 0.4.0-rc.1；#72 继续保留新锚点）。
  2026-12-18 v10：载荷升级到 1.8.13（适配 DSH 0.3.0-rc.4；#72 补 0.3.0-rc.2+/rc.4 新锚点）。
  2026-12-16 v9：载荷升级到 1.7.22（0.3.0-rc.2 适配：81 条目标文件零漂移；#13/#40 改锚点、#55 改标记型）。
  2026-11-20 v8：载荷升级到 1.7.21（0.2.2-rc.5 适配：88 条目标文件零漂移、25 层自检全绿、补丁 75/75 applied）。
  2026-11-19 v7：载荷升级到 1.7.20；包内改极简（顶层 3 文件 + tools\）。
  2026-11-16 v6：载荷 1.7.18。
  2026-11-15 v5：单入口全自动（含未装 DSH 自动装）。
  2026-11-15 v3/v4：运行时自愈、自检脚本、1.7.14 载荷。
  2026-11-14 v1/v2：rc.3 适配与启动器修复。