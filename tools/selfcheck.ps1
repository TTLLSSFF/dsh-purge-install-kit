# selfcheck.ps1 - 只读自检：判断这台机器能不能用 dsh-purge 一键安装包
# 不做任何修改；结果同时打印并写入脚本同目录的 自检结果.txt
param([string]$DshDir = '', [string]$OutFile = '')

$ErrorActionPreference = 'Continue'
$exeName = 'DeepSeek Harness.exe'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $OutFile) { $OutFile = Join-Path $root '自检结果.txt' }
$lines = New-Object System.Collections.Generic.List[string]
function L([string]$t) { $lines.Add($t); Write-Host $t }
function T([bool]$ok, [string]$t) { if ($ok) { L ('  [OK]   ' + $t) } else { L ('  [缺]   ' + $t) } }

L '============================================================'
L '  dsh-purge 一键安装包 · 安装前自检（只读，不改任何文件）'
L ('  时间: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
L '============================================================'
L ''
L ('计算机      : ' + $env:COMPUTERNAME)
L ('用户        : ' + $env:USERNAME)
L ('系统        : ' + [string](Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption)
L ('PowerShell  : ' + $PSVersionTable.PSVersion.ToString())
$isAdmin = $false
try { $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { }
L ('管理员权限  : ' + $isAdmin)
L ''

# ---------- 1. 定位 DSH ----------
L '[1] DSH 桌面版'
$cands = New-Object System.Collections.Generic.List[string]
if ($DshDir) { $cands.Add($DshDir) }
$cands.Add((Join-Path $env:LOCALAPPDATA 'Programs\DeepSeek Harness'))
$cands.Add((Join-Path $env:ProgramFiles 'DeepSeek Harness'))
$cands.Add((Join-Path ${env:ProgramFiles(x86)} 'DeepSeek Harness'))
$found = ''
foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath (Join-Path $c $exeName))) { $found = $c; break } }
if (-not $found) {
  L '  [缺]   常见位置都没找到 DeepSeek Harness.exe'
  L '         如果装在别的盘/别的账户，请带参数重跑: selfcheck.ps1 -DshDir "D:\Tools\DeepSeek Harness"'
  $res = $null
} else {
  T $true ('安装目录: ' + $found)
  $exe = Join-Path $found $exeName
  try { L ('         exe 版本: ' + (Get-Item -LiteralPath $exe).VersionInfo.FileVersion) } catch { }
  $res = Join-Path $found 'resources'
}
L ''

if ($res) {
  # ---------- 2. 运行时 ----------
  L '[2] 桌面运行时 resources\runtime（装/更新插件靠它跑 pnpm）'
  $pnpm = Join-Path $res 'runtime\primary-runtime\dependencies\pnpm\bin\pnpm.mjs'
  $hasPnpm = Test-Path -LiteralPath $pnpm
  T $hasPnpm ('pnpm 入口: ' + $pnpm)
  $verFile = Join-Path $res 'runtime\versions.json'
  if (Test-Path -LiteralPath $verFile) { try { L ('         ' + ((Get-Content -LiteralPath $verFile -Raw -Encoding UTF8) -replace '\s+', ' ')) } catch { } }
  $decl = Join-Path $res 'app\dsh\desktop-runtime.json'
  if (Test-Path -LiteralPath $decl) { try { $j = Get-Content -LiteralPath $decl -Raw -Encoding UTF8 | ConvertFrom-Json; L ('         DSH 声明: node ' + $j.release.nodeVersion + ' / pnpm ' + $j.release.pnpmVersion + ' / ' + $j.release.version) } catch { } }
  if (-not $hasPnpm) { L '         -> 一键安装包会自动从 pkg\runtime-min 补齐（只补 pnpm）' }
  L ''

  # ---------- 3. 宿主形态 ----------
  L '[3] 宿主形态（密封 asar / 已解包）'
  $asar = Join-Path $res 'app.asar'
  $appDir = Join-Path $res 'app'
  $appRuntime = Join-Path $appDir 'runtime'
  L ('  app.asar  : ' + (Test-Path -LiteralPath $asar))
  L ('  app 目录  : ' + (Test-Path -LiteralPath $appDir))
  if (Test-Path -LiteralPath $appRuntime) {
    $lt = (Get-Item -LiteralPath $appRuntime -Force).LinkType
    $ltText = if ($lt) { $lt } else { '目录（非链接）' }
    L ('  app\runtime: ' + $ltText)
  } else { L '  app\runtime: 不存在（装插件时才会建）' }
  $baks = @(Get-ChildItem -LiteralPath $res -Filter 'app.asar.bak*' -Force -ErrorAction SilentlyContinue)
  L ('  asar 备份 : ' + $baks.Count + ' 个')
  L ''

  # ---------- 4. 可写性 ----------
  L '[4] 权限'
  $probe = Join-Path $res ('.selfcheck-' + [guid]::NewGuid().ToString('N') + '.tmp')
  $w = $false
  try { Set-Content -LiteralPath $probe -Value 'x' -ErrorAction Stop; Remove-Item -LiteralPath $probe -Force; $w = $true } catch { }
  T $w ('DSH resources 目录可写（换包/解包需要）')
  if (-not $w) { L '         -> 装在 Program Files 时请右键「以管理员身份运行」' }
  $homeDir = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
  $pw = $false
  try { New-Item -ItemType Directory -Force -Path $homeDir -ErrorAction Stop | Out-Null; $tf = Join-Path $homeDir ('.selfcheck-' + [guid]::NewGuid().ToString('N') + '.tmp'); Set-Content -LiteralPath $tf -Value 'x' -ErrorAction Stop; Remove-Item -LiteralPath $tf -Force; $pw = $true } catch { }
  T $pw ('DSH 数据目录可写: ' + $homeDir)
  L ''
}

# ---------- 5. profile ----------
L '[5] 插件 profile'
$homeDir2 = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$prof = Join-Path $homeDir2 'profiles\desktop'
T (Test-Path -LiteralPath $prof) ('profile 目录: ' + $prof)
$plug = Join-Path $prof 'node_modules\dsh-purge-community\package.json'
if (Test-Path -LiteralPath $plug) {
  try { $pj = Get-Content -LiteralPath $plug -Raw -Encoding UTF8 | ConvertFrom-Json; L ('         已装 dsh-purge-community 版本: ' + $pj.version) } catch { L '         已装 dsh-purge-community（版本读不到）' }
} else { L '         未装 dsh-purge-community（这次会装）' }
$pjf = Join-Path $prof 'package.json'
if (Test-Path -LiteralPath $pjf) {
  try {
    $p = Get-Content -LiteralPath $pjf -Raw -Encoding UTF8 | ConvertFrom-Json
    $declared = @($p.dsh.profile.bundles)
    L ('         bundle 注册: ' + ($(if ($declared -contains 'dsh-purge-community') { '已注册' } else { '未注册' })) + '（共 ' + $declared.Count + ' 项）')
  } catch { }
}
L ''

# ---------- 6. 磁盘 ----------
L '[6] 磁盘'
try { $d = Get-PSDrive C; L ('  C: 剩余 ' + [math]::Round($d.Free / 1GB, 1) + ' GB') } catch { }
L ''

# ---------- 7. 结论 ----------
L '[7] 结论'
if ($res -and $found) {
  $pp = Join-Path $res 'runtime\primary-runtime\dependencies\pnpm\bin\pnpm.mjs'
  if (Test-Path -LiteralPath $pp) { L '  可以直接双击 一键安装.bat 安装。' }
  else { L '  可以直接双击 一键安装.bat 安装（缺的 runtime 会由安装包自动补齐）。' }
} else {
  L '  先安装 DeepSeek Harness 桌面版并打开一次，再跑一键安装包。'
}
L ''
L '把这份 自检结果.txt 发回即可判断对方能否安装。'
L ''

try {
  [IO.File]::WriteAllText($OutFile, ($lines -join "`r`n"), (New-Object System.Text.UTF8Encoding($true)))
  Write-Host ('已写入: ' + $OutFile)
} catch { Write-Host ('写入失败: ' + $_.Exception.Message) }
exit 0