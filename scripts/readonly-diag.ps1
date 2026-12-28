# Samsung 5G 只读诊断脚本 —— 纯只读 + 落盘前自动脱敏
# 仅使用只读命令：getprop / dumpsys / settings list / pm list / cmd phone get-* / logcat -d / ls / get-serialno
# 不包含任何 setprop / settings put / service call / set-* / AT 串口写入。
# 所有输出先在内存中脱敏（替换为 [REDACTED]）再写入文件，控制台不回显原始敏感信息。

[CmdletBinding()]
param([string]$Adb = '')

$ErrorActionPreference = 'Continue'
if (-not $Adb) {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $c = Join-Path $repoRoot 'platform-tools\adb.exe'
    if (Test-Path -LiteralPath $c) {
        $Adb = $c
    } else {
        $cmd = Get-Command adb -ErrorAction SilentlyContinue
        if ($cmd) { $Adb = $cmd.Source }
    }
}
if (-not $Adb -or -not (Test-Path -LiteralPath $Adb)) {
    throw "未找到 adb.exe！请从 Google 官方下载 platform-tools 解压到仓库根目录 platform-tools\ 下，或通过 -Adb 指定路径。"
}

$out = Join-Path (Split-Path $PSScriptRoot -Parent) ('diag_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Path $out -Force | Out-Null
$R = '[REDACTED]'

$literals = New-Object System.Collections.Generic.List[string]
$sn = (& $Adb get-serialno 2>$null | Out-String).Trim()
if ($sn -and $sn -ne 'unknown') { $literals.Add($sn) }
foreach ($p in 'ro.serialno', 'ro.boot.serialno', 'ril.serialnumber') {
    $v = (& $Adb shell getprop $p 2>$null | Out-String).Trim()
    if ($v.Length -ge 6) { $literals.Add($v) }
}

$sensitiveKey = '(?:imei\w*|meid\w*|iccid\w*|mIccId|iccIdToPrint|imsi\w*|msisdn\w*|mdn|line1Number\w*|phoneNumber\w*|mNumber|number|displayNumber|cardString|mCardString|cardId|eid\w*|mEid|serialno|serialnumber|serial)'

function Redact([string]$text) {
    if ([string]::IsNullOrEmpty($text)) { return $text }
    $text = [regex]::Replace($text, '(?im)(\[[^\]]*(?:serial|imei|meid|iccid|imsi|msisdn|eid|line1|phone_?number)[^\]]*\]:\s*\[)[^\]]*(\])', "`$1$R`$2")
    foreach ($l in $literals) { $text = $text.Replace($l, $R) }
    $text = [regex]::Replace($text, "(?i)(\b$sensitiveKey\s*[=:]\s*\[?)([^\s,;\]\}\)\[]+)", "`$1$R")
    $text = [regex]::Replace($text, '(?i)89\d{16,18}[0-9A-F]?', $R)
    $text = [regex]::Replace($text, '\d{11,}', $R)
    $text = [regex]::Replace($text, '\+\d[\d\- ]{6,}\d', $R)
    $text = [regex]::Replace($text, '(?<!\d)1[3-9]\d[\- ]\d{4}[\- ]\d{4}(?!\d)', $R)
    return $text
}

function Save($name, [string]$text) {
    (Redact $text) | Out-File -Encoding utf8 (Join-Path $out "$name.txt")
}

function Run($name, [string[]]$cmdArgs, [string]$filter = $null) {
    Write-Host ">> $name"
    $raw = (& $Adb @cmdArgs 2>&1 | Out-String)
    if ($filter) {
        $raw = (($raw -split "`r?`n") | Where-Object { $_ -match $filter }) -join "`n"
    }
    Save $name $raw
}

Run '00_devices'            @('devices', '-l')
Run '01_getprop_all'        @('shell', 'getprop')
Run '02_telephony_registry' @('shell', 'dumpsys', 'telephony.registry')
Run '03_dumpsys_phone'      @('shell', 'dumpsys', 'phone')
Run '04_carrier_config'     @('shell', 'dumpsys', 'carrier_config')
Run '05_isub'               @('shell', 'dumpsys', 'isub')
Run '06_cmd_phone_help'     @('shell', 'cmd', 'phone', 'help')
foreach ($s in 0, 1) {
    Run "07_allowed_types_slot$s" @('shell', 'cmd', 'phone', 'get-allowed-network-types-for-users', '-s', "$s")
    Run "08_cc_get_slot$s"        @('shell', 'cmd', 'phone', 'cc', 'get-value', '-s', "$s")
}
Run '09_settings_global'    @('shell', 'settings', 'list', 'global')
Run '10_settings_secure'    @('shell', 'settings', 'list', 'secure')
Run '11_settings_system'    @('shell', 'settings', 'list', 'system')
Run '12_packages'           @('shell', 'pm', 'list', 'packages', '-s')
Run '13_pkg_rilservicemode' @('shell', 'dumpsys', 'package', 'com.sec.android.RilServiceModeApp')
Run '14_optics_ls'          @('shell', 'ls', '-lR', '/optics/configs/carriers')
Run '15_logcat_radio'       @('logcat', '-b', 'radio', '-d')

$kw = '(?i)\bNR\b|5G|EN-?DC|ENDC|\bNSA\b|\bSA\b|NR_?SA|nrMode|NrMode|allowed.?network|preferred.?network|NetworkType|CarrierConfig|carrier_config|\bOMC\b|SalesCode|sales_code|DSDS|PhoneSwitcher'
Run '16_logcat_main_filtered' @('logcat', '-b', 'main,system', '-d') $kw

$residual = 0
$redCount = 0
Get-ChildItem $out -Filter *.txt | ForEach-Object {
    $c = Get-Content $_.FullName -Raw -Encoding UTF8
    if ($c) {
        $residual += ([regex]::Matches($c, '\d{11,}')).Count
        $redCount += ([regex]::Matches($c, [regex]::Escape($R))).Count
    }
}
Write-Host ""
Write-Host "完成，输出目录：$out"
Write-Host "脱敏替换次数：$redCount；残留 11 位以上数字串：$residual（应为 0）"
