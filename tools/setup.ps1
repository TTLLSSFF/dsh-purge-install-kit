# setup.ps1 - dsh-purge 一键安装（PowerShell 主脚本，和换行/编码无关）
# 用法:
#   powershell -NoProfile -ExecutionPolicy Bypass -File setup.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File setup.ps1 -DshDir "D:\Tools\DeepSeek Harness"
#   powershell -NoProfile -ExecutionPolicy Bypass -File setup.ps1 -DryRun

param(
  [string]$DshDir = '',
  [switch]$DryRun,
  [switch]$Deep,
  [switch]$SkipHostProcess,
  [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$exeName = 'DeepSeek Harness.exe'
$root = if ($KitRoot -and $KitRoot.Trim()) { $KitRoot.Trim().TrimEnd('"', '\') } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
Set-Location -LiteralPath $root

function Say([string]$t) { Write-Host $t }
function Ok([string]$t)   { Write-Host $t -ForegroundColor Green }
function Warn([string]$t) { Write-Host $t -ForegroundColor Yellow }
function Bad([string]$t)  { Write-Host $t -ForegroundColor Red }
function Pause-End { if ($NoPause) { return } try { Read-Host '按回车关闭本窗口' | Out-Null } catch { Start-Sleep -Seconds 3 } }

# 用 Start-Process -Wait 运行 DSH 的 node 模式脚本。
# 为什么不用 & ：DeepSeek Harness.exe 是 GUI 子系统程序，PowerShell 的 & 不等待、
# 也不写 $LASTEXITCODE（实测为空），会导致"注册成功却报失败"以及换包与解包抢跑。
function Invoke-DshNode([string[]]$Arguments) {
  $quoted = foreach ($a in $Arguments) {
    if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
  }
  $argLine = ($quoted -join ' ')
  $p = Start-Process -FilePath $DshExe -ArgumentList $argLine -NoNewWindow -Wait -PassThru
  return $p.ExitCode
}

function Find-Dsh {
  $cands = New-Object System.Collections.Generic.List[string]
  function AddC([string]$p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return }
    $p = $p.Trim().Trim('"').TrimEnd('\')
    if ($p.Length -lt 4) { return }
    if (-not $cands.Contains($p)) { $cands.Add($p) }
  }

  $uninst = @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
  )
  foreach ($r in $uninst) {
    foreach ($k in (Get-ChildItem -Path $r -ErrorAction SilentlyContinue)) {
      $v = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
      if ($null -eq $v) { continue }
      if ($v.DisplayName -notmatch 'DeepSeek') { continue }
      if ($v.InstallLocation) { AddC ([string]$v.InstallLocation) }
      if ($v.UninstallString) {
        $u = [string]$v.UninstallString
        if ($u.StartsWith('"')) { $e = $u.IndexOf('"', 1); if ($e -gt 1) { $u = $u.Substring(1, $e - 1) } }
        else { $u = ($u -split '\s+')[0] }
        AddC (Split-Path -Path $u -Parent)
      }
    }
  }

  $w = New-Object -ComObject WScript.Shell
  $lnkRoots = @(
    (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
    (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'),
    [Environment]::GetFolderPath('Desktop'),
    [Environment]::GetFolderPath('CommonDesktopDirectory')
  )
  foreach ($d in $lnkRoots) {
    if (-not $d -or -not (Test-Path -LiteralPath $d)) { continue }
    foreach ($lnk in (Get-ChildItem -LiteralPath $d -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue)) {
      if ($lnk.Name -notmatch 'DeepSeek') { continue }
      $t = $null
      try { $t = $w.CreateShortcut($lnk.FullName).TargetPath } catch { $t = $null }
      if ($t) { AddC (Split-Path -Path $t -Parent) }
    }
  }

  foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
    if ($p.ProcessName -notmatch 'DeepSeek') { continue }
    $pp = $null
    try { $pp = $p.Path } catch { $pp = $null }
    if ($pp) { AddC (Split-Path -Path $pp -Parent) }
  }

  $bases = @($env:LOCALAPPDATA, (Join-Path $env:LOCALAPPDATA 'Programs'), $env:ProgramFiles, ${env:ProgramFiles(x86)}, 'C:\Program Files', 'C:\Program Files (x86)')
  foreach ($b in $bases) {
    if (-not $b) { continue }
    AddC (Join-Path $b 'DeepSeek Harness')
    AddC (Join-Path $b 'Programs\DeepSeek Harness')
  }
  foreach ($drv in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
    foreach ($sub in @('', 'Tools\', 'Apps\', 'Program Files\', 'Software\')) { AddC ($drv.Root + $sub + 'DeepSeek Harness') }
  }
  $usersRoot = Join-Path $env:SystemDrive 'Users'
  foreach ($pd in (Get-ChildItem -LiteralPath $usersRoot -Directory -ErrorAction SilentlyContinue)) {
    if ($pd.Name -in @('Public', 'Default', 'Default User', 'All Users')) { continue }
    AddC (Join-Path $pd.FullName ('AppData\Local\Programs\' + 'DeepSeek Harness'))
  }

  foreach ($c in $cands) {
    if (Test-Path -LiteralPath (Join-Path $c $exeName)) { return $c }
  }
  if ($Deep) {
    foreach ($drv in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
      if (-not (Test-Path -LiteralPath $drv.Root)) { continue }
      $f = Get-ChildItem -LiteralPath $drv.Root -Filter $exeName -Recurse -Depth 3 -File -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($f) { return (Split-Path -Path $f.FullName -Parent) }
    }
  }
  $log = Join-Path $env:TEMP 'find-dsh-tried.txt'
  $lines = @("USERNAME=$env:USERNAME", "LOCALAPPDATA=$env:LOCALAPPDATA", '', 'CANDIDATES TRIED:')
  $lines += ($cands | ForEach-Object { '  ' + $_ })
  [IO.File]::WriteAllText($log, ($lines -join "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
  return $null
}

Say '============================================================'
Say '  dsh-purge 一键安装（DeepSeek Harness 桌面版）'
Say '  适配 DSH 0.3.0-rc.4 ; PowerShell 版：不受 bat 换行/编码影响'
Say '============================================================'
Say ''

if (-not $DshDir) {
  Say '[0/6] 正在自动查找 DSH 安装位置...'
  $DshDir = Find-Dsh
  if (-not $DshDir) { Say '[0/6] 常规位置没找到，改为全盘深度扫描（1-3 分钟）...'; $DshDir = (Find-Dsh -Deep:$true) }
}
if ($DshDir) {
  $cand = Join-Path $DshDir $exeName
  if (-not (Test-Path -LiteralPath $cand)) { Bad "[错误] 你给的目录里没有 $exeName : $DshDir"; $DshDir = $null }
}

if (-not $DshDir) {
  Bad '[错误] 这台电脑上没找到 DeepSeek Harness 桌面版。'
  Say ''
  Say '  先确认这三件事，再重跑本脚本:'
  Say '    [1] 已安装 DeepSeek Harness 桌面版（不是网页版，也不是只装了 CLI），并且能正常打开'
  Say '    [2] 装在自定义目录时，把目录当参数传进来，例如:'
  Say '          setup.ps1 -DshDir "D:\Tools\DeepSeek Harness"'
  Say '    [3] 已查过的候选路径清单:'
  Say ("        " + (Join-Path $env:TEMP 'find-dsh-tried.txt'))
  Say ''
  Say '  常见原因：DSH 装在另一个 Windows 账户下（安装器是 per-user，各账户一份），'
  Say '            或者这台机器根本没装桌面版，只拿到了插件安装包。'
  Pause-End
  exit 1
}

$DshExe = Join-Path $DshDir $exeName
Ok ("DSH 安装目录: " + $DshDir)
$env:DSH_EXE = $DshExe
$defaultDir = Join-Path $env:LOCALAPPDATA 'Programs\DeepSeek Harness'
if ($DshDir.TrimEnd('\') -ne $defaultDir.TrimEnd('\')) {
  Warn '[提示] 非默认安装目录：若第 4 步报拒绝访问，请用管理员身份运行本脚本。'
}

$env:DSH_HOME = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$profileDir = Join-Path $env:DSH_HOME 'profiles\desktop'
$localPlugins = Join-Path $env:DSH_HOME 'local-plugins'
$pkgPlugin = Join-Path $root 'pkg\plugin-copy\dsh-purge-community'
$pkgYaml = Join-Path $root 'pkg\plugin-copy\yaml'
$tgzSrc = Join-Path $root 'pkg\dsh-purge-community-1.8.13.tgz'
$register = Join-Path $root 'register-bundle.mjs'
$driver = Join-Path $root 'apply-driver.mjs'

foreach ($need in @($pkgPlugin, $tgzSrc, $register, $driver)) {
  if (-not (Test-Path -LiteralPath $need)) { Bad ("[错误] 安装包不完整，缺少: " + $need); Pause-End; exit 1 }
}

# ---- 桌面运行时 resources\runtime：自检 + 从包内最小载荷补齐 ----
# DSH 0.2.2-rc.x 的桌面 CLI 用 runtime\primary-runtime\dependencies\pnpm\bin\pnpm.mjs 跑 pnpm。
# 有的机器升级后这个目录是空的（本机就是），插件安装会报
# "Desktop runtime repair failed: Official pnpm entry missing"，所以这里先补齐。
function Ensure-DesktopRuntime([string]$TargetDshDir) {
  $res = Join-Path $TargetDshDir 'resources'
  $rt = Join-Path $res 'runtime'
  $entry = Join-Path $rt 'primary-runtime\dependencies\pnpm\bin\pnpm.mjs'
  $info = [pscustomobject]@{ ok = $false; action = ''; detail = ''; entry = $entry; wanted = '' }
  if (Test-Path -LiteralPath $entry) { $info.ok = $true; $info.action = 'present'; return $info }

  # 对方 DSH 声明的 pnpm 版本（仅用于提示，不阻断）
  $decl = Join-Path $res 'app\dsh\desktop-runtime.json'
  if (Test-Path -LiteralPath $decl) {
    try { $info.wanted = [string](Get-Content -LiteralPath $decl -Raw -Encoding UTF8 | ConvertFrom-Json).release.pnpmVersion } catch { }
  }

  $src = Join-Path $root 'pkg\runtime-min'
  $srcEntry = Join-Path $src 'primary-runtime\dependencies\pnpm\bin\pnpm.mjs'
  if (-not (Test-Path -LiteralPath $srcEntry)) {
    $info.action = 'no-bundle'
    $info.detail = '包内缺少 pkg\runtime-min\primary-runtime\dependencies\pnpm'
    return $info
  }
  New-Item -ItemType Directory -Force -Path $rt | Out-Null
  Copy-Item -Path (Join-Path $src '*') -Destination $rt -Recurse -Force
  if (Test-Path -LiteralPath $entry) {
    $info.ok = $true
    $info.action = 'restored'
    $info.detail = 'pnpm 11.28.5 + 启动 shim（不含 node/python 组件）'
  } else {
    $info.action = 'copy-failed'
    $info.detail = '复制后仍找不到 pnpm 入口: ' + $entry
  }
  return $info
}

# 解包后的 app 需要 app\runtime -> resources\runtime 的链接，桌面 CLI 才算可用。
# 插件自己也会建；这里先建好，省得下次装插件又踩同一个坑。
function Ensure-AppRuntimeLink([string]$TargetDshDir) {
  $res = Join-Path $TargetDshDir 'resources'
  $app = Join-Path $res 'app'
  $link = Join-Path $app 'runtime'
  $entry = Join-Path $res 'runtime\primary-runtime\dependencies\pnpm\bin\pnpm.mjs'
  if (-not (Test-Path -LiteralPath $app)) { return 'skip-no-app' }
  if (-not (Test-Path -LiteralPath $entry)) { return 'skip-no-runtime' }
  if (Test-Path -LiteralPath $link) { return 'already' }
  try {
    New-Item -ItemType Junction -Path $link -Target (Join-Path $res 'runtime') -ErrorAction Stop | Out-Null
    return 'created'
  } catch {
    return 'failed: ' + $_.Exception.Message
  }
}
if ($DryRun) {
  Say ''
  Say '---- DRY RUN：只打印将要执行的动作，不实际修改 ----'
  Say ("  1) 结束运行中的 $exeName（若在运行）")
  Say ("  2) 检查 resources\runtime，缺 pnpm 入口时从 pkg\runtime-min 补齐")
  Say ("  2.5) 复制插件 -> " + (Join-Path $profileDir 'node_modules\dsh-purge-community'))
  Say ("  3) 复制 yaml  -> " + (Join-Path $profileDir 'node_modules\yaml'))
  Say ("  4) 复制 tgz   -> " + $localPlugins)
  Say ("  5) 运行 register-bundle.mjs")
  Say ("  6) 运行 apply-driver.mjs（解包 asar + 打补丁，3-10 分钟）")
  Say ("  7) 把 app.asar 改名为 app.asar.bak-<随机>")
  Say ("  8) 启动: " + $DshExe)
  exit 0
}

Say '[0.5/6] 检查桌面运行时 resources\runtime ...'
$rtInfo = Ensure-DesktopRuntime -TargetDshDir $DshDir
if ($rtInfo.action -eq 'present') {
  Ok '  运行时已就绪（官方 pnpm 入口存在）'
} elseif ($rtInfo.ok) {
  Ok ('  已补齐最小运行时：' + $rtInfo.detail)
  Warn '  说明：只补 pnpm（插件安装用），node/python 组件不在包内，不影响本次安装'
} else {
  Warn ('  [注意] 运行时缺失且没补上：' + $rtInfo.detail)
  Warn '  插件仍会装好，但以后在面板里装/更新插件可能报 pnpm entry missing，请重装 DSH 桌面版。'
}
if ($rtInfo.wanted -and $rtInfo.wanted -ne '11.28.5') {
  Warn ('  提示：本机 DSH 声明 pnpm ' + $rtInfo.wanted + '，包内提供的是 11.28.5，一般可用；如遇异常请先升级 DSH。')
}
$running = Get-Process -Name 'DeepSeek Harness' -ErrorAction SilentlyContinue
if ($SkipHostProcess) {
  Say '[1/6] 演练模式：跳过关闭 DSH 进程。'
} elseif ($running) {
  Say '[1/6] DSH 正在运行，关闭后继续（请先保存对话）...'
  $running | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 3
} else {
  Say '[1/6] DSH 未运行，跳过关闭。'
}

Say '[2/6] 安装插件到 profile（离线副本）...'
$nm = Join-Path $profileDir 'node_modules'
New-Item -ItemType Directory -Force -Path $nm | Out-Null
$destPlugin = Join-Path $nm 'dsh-purge-community'
$destYaml = Join-Path $nm 'yaml'
if (Test-Path -LiteralPath $destPlugin) { Remove-Item -LiteralPath $destPlugin -Recurse -Force }
if (Test-Path -LiteralPath $destYaml) { Remove-Item -LiteralPath $destYaml -Recurse -Force }
Copy-Item -LiteralPath $pkgPlugin -Destination $destPlugin -Recurse -Force
Copy-Item -LiteralPath $pkgYaml -Destination $destYaml -Recurse -Force
New-Item -ItemType Directory -Force -Path $localPlugins | Out-Null
Copy-Item -LiteralPath $tgzSrc -Destination $localPlugins -Force

Say '[3/6] 注册 profile bundle...'
$env:ELECTRON_RUN_AS_NODE = '1'
$tgzDest = Join-Path $localPlugins 'dsh-purge-community-1.8.13.tgz'
$p1 = Invoke-DshNode @($register, $profileDir, $tgzDest)
if ($p1 -ne 0) { Bad ('[错误] 注册 bundle 失败，退出码 ' + $p1); Pause-End; exit 1 }

Say '[4/6] 解包 app.asar 并应用宿主补丁（约 3-10 分钟，请等待）...'
$p2 = Invoke-DshNode @($driver)
if ($p2 -ne 0) { Bad ('[错误] 补丁应用失败，退出码 ' + $p2 + '，请看上方输出'); Pause-End; exit 1 }

Say '[5/6] 确认换包（driver 已退出，句柄已释放）...'
$asar = Join-Path $DshDir 'resources\app.asar'
if (Test-Path -LiteralPath $asar) {
  $bak = Join-Path $DshDir ('resources\app.asar.bak-' + (Get-Random -Minimum 10000 -Maximum 99999))
  Move-Item -LiteralPath $asar -Destination $bak -Force
  Ok ('  已备份到: ' + $bak)
} else {
  Warn '  app.asar 已不存在，说明换包已完成。'
}

$linkState = Ensure-AppRuntimeLink -TargetDshDir $DshDir
if ($linkState -eq 'created') { Ok '      已建立 app\runtime -> resources\runtime 链接' }
elseif ($linkState -eq 'already') { Say '      app\runtime 链接已存在' }
elseif ($linkState -like 'failed:*') { Warn ('      app\runtime 链接建立失败（可忽略）: ' + $linkState) }
Say '[6/6] 启动 DSH...'
if ($SkipHostProcess) {
  Say '  演练模式：跳过启动。'
  Remove-Item Env:ELECTRON_RUN_AS_NODE -ErrorAction SilentlyContinue
} else {
  # 关键修复：ELECTRON_RUN_AS_NODE 只给 register-bundle/apply-driver 用；
  # 不清掉的话，同名的 exe 会按 node 模式启动，窗口不会出现。
  Remove-Item Env:ELECTRON_RUN_AS_NODE -ErrorAction SilentlyContinue
  Say '  ELECTRON_RUN_AS_NODE 已清除，DSH 以桌面模式启动'
  Start-Process -FilePath $DshExe | Out-Null
}

Say ''
Ok '============================================================'
Ok '  安装完成，DSH 已启动。'
Ok '  - 验证：在 DSH 里让 AI 运行 purge_status，补丁应显示 applied'
Ok '  - 卸载还原：运行同目录的 uninstall.ps1（或老的「卸载还原.bat」）'
Ok '============================================================'
Pause-End
exit 0
