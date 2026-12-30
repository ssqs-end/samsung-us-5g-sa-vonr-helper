# 自动查找或从 Google 官方下载并验签 platform-tools (adb.exe)
function Resolve-OrDownloadAdb {
    param(
        [string]$CustomAdb = '',
        [string]$RepoRoot = (Split-Path $PSScriptRoot -Parent)
    )

    if ($CustomAdb) {
        if (Test-Path -LiteralPath $CustomAdb) { return $CustomAdb }
        throw "指定的 adb.exe 不存在：$CustomAdb"
    }

    $candidates = @(
        (Join-Path $RepoRoot 'platform-tools\adb.exe'),
        (Join-Path $PSScriptRoot 'platform-tools\adb.exe')
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) { return $c }
    }

    $inPath = Get-Command adb -ErrorAction SilentlyContinue
    if ($inPath -and (Test-Path -LiteralPath $inPath.Source)) {
        return $inPath.Source
    }

    Write-Host ""
    Write-Host "未检测到本地 adb.exe，正在从 Google 官方地址自动下载 platform-tools..." -ForegroundColor Yellow
    Write-Host "来源: https://dl.google.com/android/repository/platform-tools-latest-windows.zip" -ForegroundColor DarkGray

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $zip = Join-Path $env:TEMP "platform-tools-$PID.zip"
    try {
        Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $zip -UseBasicParsing -TimeoutSec 120
        Expand-Archive -Path $zip -DestinationPath $RepoRoot -Force
    } catch {
        throw "自动下载 platform-tools 失败（可能无法直连 dl.google.com）：$($_.Exception.Message)`n建议直接从 GitHub Releases 下载带 adb 的便携完整包（with-adb.zip），或手动解压 platform-tools 到本目录。"
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    }

    $adbPath = Join-Path $RepoRoot 'platform-tools\adb.exe'
    if (-not (Test-Path -LiteralPath $adbPath)) {
        throw "解压完成但未找到 $adbPath。"
    }

    $sig = Get-AuthenticodeSignature -LiteralPath $adbPath
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Google LLC') {
        Remove-Item -LiteralPath (Join-Path $RepoRoot 'platform-tools') -Recurse -Force -ErrorAction SilentlyContinue
        throw "下载的 adb.exe 数字签名校验未通过（$($sig.Status)），已自动删除以策安全。"
    }

    Write-Host "Google 官方 platform-tools 下载并验签通过（Google LLC）。" -ForegroundColor Green
    return $adbPath
}
