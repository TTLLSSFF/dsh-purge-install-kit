$ErrorActionPreference = 'Stop'

# DSH 官方更新后：app.asar 会重新封包，之前写进 resources\app 的补丁不会被加载。
# 本脚本只做一件事：确认解包目录存在 → 关闭 DSH → 把 app.asar 改名备份 → 重新启动。
# 不重装插件、不改提示词、不动 profile。

$root = Split-Path -Parent $PSScriptRoot
$dsh = Join-Path $env:LOCALAPPDATA 'Programs\DeepSeek Harness'
if ($args.Count -ge 1 -and $args[0]) { $dsh = $args[0] }

$exe = Join-Path $dsh 'DeepSeek Harness.exe'
if (-not (Test-Path -LiteralPath $exe)) {
    Write-Host "[错误] 找不到 DSH: $exe" -ForegroundColor Red
    Write-Host "       可在命令行传入安装目录：swap-asar.ps1 `"D:\你的\DeepSeek Harness`""
    exit 1
}

$res = Join-Path $dsh 'resources'
$asar = Join-Path $res 'app.asar'
$app = Join-Path $res 'app'
$aiBase = Join-Path $app 'dsh\node_modules\@deepseek-ai'

if (-not (Test-Path -LiteralPath $aiBase)) {
    Write-Host "[错误] 解包目录不存在：$aiBase" -ForegroundColor Red
    Write-Host "       先把补丁打到宿主上（双击 一键安装.bat），再来换包。"
    exit 1
}

if (-not (Test-Path -LiteralPath $asar)) {
    Write-Host "[完成] app.asar 已不在，当前就是解包运行。" -ForegroundColor Green
} else {
    Write-Host "[1/3] 关闭正在运行的 DSH ..."
    $running = Get-Process -Name 'DeepSeek Harness' -ErrorAction SilentlyContinue
    if ($running) {
        $running | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    } else {
        Write-Host "      DSH 未运行"
    }

    Write-Host "[2/3] 备份并改名 app.asar ..."
    $bak = Join-Path $res ('app.asar.bak-' + (Get-Random -Minimum 10000 -Maximum 99999))
    try {
        Move-Item -LiteralPath $asar -Destination $bak -Force
    } catch {
        Write-Host "[错误] 改名失败（文件仍被占用？先彻底退出 DSH 再试）：$($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
    Write-Host "      已备份到 $bak"
}

Write-Host "[3/3] 启动 DSH ..."
Start-Process -FilePath $exe
Write-Host ""
Write-Host "完成。DSH 启动后在任意会话里跑一次自检确认：" -ForegroundColor Green
Write-Host '  node "%USERPROFILE%\.dsh\profiles\desktop\node_modules\dsh-purge-community\bin\community.js" selfcheck --json'
