# find-dsh.ps1 - locate a DeepSeek Harness desktop install.
# Success: prints the install directory (single line) and exits 0.
# Failure: prints nothing, writes %TEMP%\find-dsh-tried.txt, exits 1.
# Keep this file pure ASCII: Windows PowerShell 5.1 reads BOM-less .ps1 as ANSI.
param([switch]$Deep)

$ErrorActionPreference = 'SilentlyContinue'
$exeName = 'DeepSeek Harness.exe'
$found = New-Object System.Collections.Generic.List[string]

function Add-Cand([string]$p) {
  if ([string]::IsNullOrWhiteSpace($p)) { return }
  $p = $p.Trim().Trim('"').TrimEnd('\')
  if ($p.Length -lt 4) { return }
  if (-not $found.Contains($p)) { $found.Add($p) }
}

# ---------- 1. uninstall registry (authoritative for NSIS installs) ----------
$uninstRoots = @(
  'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
  'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
  'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
)
foreach ($root in $uninstRoots) {
  foreach ($k in (Get-ChildItem -Path $root -ErrorAction SilentlyContinue)) {
    $p = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
    if ($null -eq $p) { continue }
    if ($p.DisplayName -notmatch 'DeepSeek') { continue }
    if ($p.InstallLocation) { Add-Cand ([string]$p.InstallLocation) }
    if ($p.DisplayIcon) { Add-Cand (Split-Path -Path ([string]$p.DisplayIcon) -Parent) }
    if ($p.UninstallString) {
      $u = [string]$p.UninstallString
      if ($u.StartsWith('"')) {
        $end = $u.IndexOf('"', 1)
        if ($end -gt 1) { $u = $u.Substring(1, $end - 1) }
      } else {
        $u = ($u -split '\s+')[0]
      }
      Add-Cand (Split-Path -Path $u -Parent)
    }
  }
}

# ---------- 2. start menu / desktop shortcuts ----------
$lnkRoots = @(
  (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
  (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'),
  [Environment]::GetFolderPath('Desktop'),
  [Environment]::GetFolderPath('CommonDesktopDirectory')
)
$wshell = New-Object -ComObject WScript.Shell
foreach ($d in $lnkRoots) {
  if (-not $d) { continue }
  if (-not (Test-Path -LiteralPath $d)) { continue }
  foreach ($lnk in (Get-ChildItem -LiteralPath $d -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue)) {
    if ($lnk.Name -notmatch 'DeepSeek') { continue }
    $t = $null
    try { $t = $wshell.CreateShortcut($lnk.FullName).TargetPath } catch { $t = $null }
    if ($t) { Add-Cand (Split-Path -Path $t -Parent) }
  }
}

# ---------- 3. running process ----------
foreach ($proc in (Get-Process -ErrorAction SilentlyContinue)) {
  if ($proc.ProcessName -notmatch 'DeepSeek') { continue }
  $pp = $null
  try { $pp = $proc.Path } catch { $pp = $null }
  if ($pp) { Add-Cand (Split-Path -Path $pp -Parent) }
}

# ---------- 4. usual install spots ----------
$bases = @(
  $env:LOCALAPPDATA,
  (Join-Path $env:LOCALAPPDATA 'Programs'),
  $env:ProgramFiles,
  ${env:ProgramFiles(x86)},
  'C:\Program Files',
  'C:\Program Files (x86)'
)
foreach ($b in $bases) {
  if (-not $b) { continue }
  Add-Cand (Join-Path $b 'DeepSeek Harness')
  Add-Cand (Join-Path $b 'Programs\DeepSeek Harness')
  Add-Cand (Join-Path $b 'DeepSeekHarness')
}
foreach ($drv in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
  $r = $drv.Root
  if (-not $r) { continue }
  foreach ($sub in @('', 'Tools\', 'Apps\', 'Program Files\', 'Software\', 'Green\')) {
    Add-Cand ($r + $sub + 'DeepSeek Harness')
    Add-Cand ($r + $sub + 'DeepSeekHarness')
  }
}

# ---------- 5. per-user installs made by OTHER Windows accounts ----------
$usersRoot = Join-Path $env:SystemDrive 'Users'
foreach ($profileDir in (Get-ChildItem -LiteralPath $usersRoot -Directory -ErrorAction SilentlyContinue)) {
  $n = $profileDir.Name
  if ($n -eq 'Public' -or $n -eq 'Default' -or $n -eq 'Default User' -or $n -eq 'All Users') { continue }
  $lad = Join-Path $profileDir.FullName 'AppData\Local'
  Add-Cand (Join-Path $lad 'Programs\DeepSeek Harness')
  Add-Cand (Join-Path $lad 'Programs\DeepSeekHarness')
  Add-Cand (Join-Path $lad 'DeepSeek Harness')
}

# ---------- 6. pick the first candidate that really has the exe ----------
$hit = $null
foreach ($c in $found) {
  if (Test-Path -LiteralPath (Join-Path $c $exeName)) { $hit = $c; break }
}

# ---------- 7. optional brute force over fixed drives ----------
if (-not $hit -and $Deep) {
  foreach ($drv in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
    if (-not (Test-Path -LiteralPath $drv.Root)) { continue }
    $f = Get-ChildItem -LiteralPath $drv.Root -Filter $exeName -Recurse -Depth 3 -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($f) { $hit = (Split-Path -Path $f.FullName -Parent); break }
  }
}

# ---------- 8. report ----------
if ($hit) {
  Write-Output $hit
  exit 0
}

$debug = Join-Path ([IO.Path]::GetTempPath()) 'find-dsh-tried.txt'
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('USERNAME=' + $env:USERNAME)
[void]$sb.AppendLine('LOCALAPPDATA=' + $env:LOCALAPPDATA)
[void]$sb.AppendLine('USERPROFILE=' + $env:USERPROFILE)
[void]$sb.AppendLine('')
[void]$sb.AppendLine('CANDIDATES TRIED:')
foreach ($c in $found) { [void]$sb.AppendLine('  ' + $c) }
[IO.File]::WriteAllText($debug, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
exit 1
