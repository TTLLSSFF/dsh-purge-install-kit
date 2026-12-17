# uninstall.ps1 - dsh-purge 卸载还原（PowerShell 版，和 setup.ps1 同一套接口）
# 用法:
#   powershell -NoProfile -ExecutionPolicy Bypass -File uninstall.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File uninstall.ps1 -DshDir "D:\Tools\DeepSeek Harness"

param(
  [string]$DshDir = '',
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

function Invoke-DshNode([string[]]$Arguments) {
  $quoted = foreach ($a in $Arguments) {
    if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
  }
  $p = Start-Process -FilePath $DshExe -ArgumentList ($quoted -join ' ') -NoNewWindow -Wait -PassThru
  return $p.ExitCode
}

function Resolve-Dsh {
  $cands = New-Object System.Collections.Generic.List[string]
  function AddC([string]$p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return }
    $p = $p.Trim().Trim('"').TrimEnd('\')
    if ($p.Length -lt 4) { return }
    if (-not $cands.Contains($p)) { $cands.Add($p) }
  }
  foreach ($r in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
    foreach ($k in (Get-ChildItem -Path $r -ErrorAction SilentlyContinue)) {
      $v = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
      if ($null -eq $v) { continue }
      if ($v.DisplayName -notmatch 'DeepSeek') { continue }
      if ($v.InstallLocation) { AddC ([string]$v.InstallLocation) }
    }
  }
  foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
    if ($p.ProcessName -notmatch 'DeepSeek') { continue }
    $pp = $null
    try { $pp = $p.Path } catch { $pp = $null }
    if ($pp) { AddC (Split-Path -Path $pp -Parent) }
  }
  foreach ($b in @($env:LOCALAPPDATA, (Join-Path $env:LOCALAPPDATA 'Programs'), $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
    if (-not $b) { continue }
    AddC (Join-Path $b 'DeepSeek Harness')
    AddC (Join-Path $b 'Programs\DeepSeek Harness')
  }
  foreach ($c in $cands) { if (Test-Path -LiteralPath (Join-Path $c $exeName)) { return $c } }
  return $null
}

Say '============================================================'
Say '  dsh-purge 卸载还原（恢复原版 DSH）'
Say '============================================================'
Say ''

if (-not $DshDir) { $DshDir = Resolve-Dsh }
if ($DshDir) {
  $DshExe = Join-Path $DshDir $exeName
  if (-not (Test-Path -LiteralPath $DshExe)) { Bad ("[错误] 目录里没有 $exeName : " + $DshDir); $DshDir = $null }
}
if (-not $DshDir) {
  Bad '[错误] 没找到 DeepSeek Harness 桌面版。'
  Say ('  装在自定义目录时请带参数：uninstall.ps1 -DshDir "D:\Tools\DeepSeek Harness"')
  Pause-End
  exit 1
}
$env:DSH_EXE = $DshExe
Ok ('DSH 安装目录: ' + $DshDir)

$env:DSH_HOME = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$profileDir = Join-Path $env:DSH_HOME 'profiles\desktop'
$resDir = Join-Path $DshDir 'resources'

Say '[1/4] 关闭 DSH...'
if ($SkipHostProcess) {
  Say '  演练模式：跳过关闭进程。'
} else {
  Get-Process -Name 'DeepSeek Harness' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 3
}

Say '[2/4] 恢复原始 app.asar（若存在备份）...'
$bak = $null
foreach ($pat in @('app.asar.purge-*.bak', 'app.asar.bak-*', 'app.asar.bak')) {
  $hit = Get-ChildItem -LiteralPath $resDir -Filter $pat -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($hit) { $bak = $hit; break }
}
if ($bak) {
  Say ('  发现备份: ' + $bak.FullName)
  $appDir = Join-Path $resDir 'app'
  if (Test-Path -LiteralPath $appDir) {
    Say '  删除补丁目录 resources\app ...'
    Remove-Item -LiteralPath $appDir -Recurse -Force
  }
  $asar = Join-Path $resDir 'app.asar'
  if (Test-Path -LiteralPath $asar) { Remove-Item -LiteralPath $asar -Force }
  Move-Item -LiteralPath $bak.FullName -Destination $asar -Force
  Ok '  已还原 app.asar'
} else {
  Warn '  未发现 app.asar 备份（可能从未换包），跳过。'
}
foreach ($stale in @('app.dshpurge-prev', 'app.dshpurge-next')) {
  $stalePath = Join-Path $resDir $stale
  if (Test-Path -LiteralPath $stalePath) {
    try { Remove-Item -LiteralPath $stalePath -Recurse -Force; Ok ('  已清理解包残留 ' + $stale) }
    catch { Warn ('  清理失败（可手动删）: ' + $stalePath) }
  }
}
Say '[3/4] 移除插件与注册...'
$env:ELECTRON_RUN_AS_NODE = '1'
$unreg = Join-Path $root 'unregister-bundle.mjs'
if (Test-Path -LiteralPath $unreg) {
  $code = Invoke-DshNode @($unreg, $profileDir)
  if ($code -ne 0) { Warn ('  移除注册返回 ' + $code + '（可忽略）') }
}
$nmPlugin = Join-Path $profileDir 'node_modules\dsh-purge-community'
if (Test-Path -LiteralPath $nmPlugin) { Remove-Item -LiteralPath $nmPlugin -Recurse -Force; Ok '  已移除 profile 里的插件副本' }
$lpDir = Join-Path $env:DSH_HOME 'local-plugins'
if (Test-Path -LiteralPath $lpDir) {
  foreach ($tgz in (Get-ChildItem -LiteralPath $lpDir -Filter 'dsh-purge-community-*.tgz' -File -ErrorAction SilentlyContinue)) {
    try { Remove-Item -LiteralPath $tgz.FullName -Force; Ok ('  已删除本地插件包 ' + $tgz.Name) } catch { Warn ('  删除失败（可手动删）: ' + $tgz.FullName) }
  }
}
$nmYaml = Join-Path $profileDir 'node_modules\yaml'
if (Test-Path -LiteralPath $nmYaml) { Say '  注：node_modules\yaml 保留（可能被其他插件共用，删掉有风险）' }
$inject = Join-Path $env:DSH_HOME 'prompt-inject.md'
if (Test-Path -LiteralPath $inject) { Say ('  注：保留 ' + $inject + '（用户文件，不需要可手动删除）') }

Say '[4/4] 启动 DSH...'
if ($SkipHostProcess) {
  Say '  演练模式：跳过启动。'
  Remove-Item Env:ELECTRON_RUN_AS_NODE -ErrorAction SilentlyContinue
} else {
  # 关键修复：清掉 node 模式开关，否则 DSH 会按 node 模式启动，窗口不会出现。
  Remove-Item Env:ELECTRON_RUN_AS_NODE -ErrorAction SilentlyContinue
  Say '  ELECTRON_RUN_AS_NODE 已清除，DSH 以桌面模式启动'
  Start-Process -FilePath $DshExe | Out-Null
}

Say ''
Ok '============================================================'
Ok '  卸载还原完成：DSH 已回到原版（app.asar + 原提示词）。'
Ok '  - prompt-inject.md 与 ~\.dsh\dsh-purge* 状态目录需手动清理（如需彻底清除）'
Ok '============================================================'
Pause-End
exit 0
