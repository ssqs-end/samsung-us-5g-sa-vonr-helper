# Samsung US Galaxy (U/U1) 5G SA + VoNR Recovery Helper (Non-Root / Keep OTA)
# 特点：
#   1. 基于 uiautomator 文本匹配（零盲点坐标），严格校验前台与唯一菜单项
#   2. 全程用 ServiceMode 右上角 ⋮ -> Back 导航，不中途 force-stop，
#      且进入每个目标页前强制校验 "ACTIVE STACK = SUB <Stack>"（解决双卡 SUB 2 漂移回 SUB 1 的坑）
#   3. 默认 DryRun 只读探测（不点任何修改项）；必须显式加 -Apply 并手动输入 YES 才点击
#   4. 兼容英文 / 简体中文 / 繁体中文系统，通过 adb pull + UTF-8 读取避免中文 Windows GBK 乱码
#   5. 绝不使用 AT/串口、不改 CSC、不清数据、不碰 GCF / RESET / EFS / DELETE 项
#
# 用法：
#   只读探测：powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\recover-5g-sa.ps1 -Stack 2 -EnableVoNR
#   执行恢复：powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\recover-5g-sa.ps1 -Stack 2 -EnableVoNR -Apply -Reboot

[CmdletBinding()]
param(
    [string]$Adb = '',
    [ValidateSet(1, 2)][int]$Stack = 2,
    [switch]$EnableVoNR,
    [switch]$Apply,
    [switch]$Reboot,
    [switch]$ForceModel
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'ensure-adb.ps1')
$Adb = Resolve-OrDownloadAdb -CustomAdb $Adb -RepoRoot (Split-Path $PSScriptRoot -Parent)

$script:Serial = $null
$script:RemoteXml = '/data/local/tmp/samsung_sm_ui.xml'
$script:LocalXml  = Join-Path $env:TEMP "samsung_sm_ui_$PID.xml"

function AdbRaw([string[]]$ArgsList, [switch]$AllowFail) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $Adb @ArgsList 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    if ($code -ne 0 -and -not $AllowFail) {
        throw "ADB 失败 (exit $code): $($ArgsList -join ' ')`n$($out -join "`n")"
    }
    return [pscustomobject]@{ Code = $code; Text = ($out -join "`n") }
}

function AdbS([string[]]$ArgsList, [switch]$AllowFail) {
    return AdbRaw (@('-s', $script:Serial) + $ArgsList) -AllowFail:$AllowFail
}

function Get-Prop([string]$Name) {
    return (AdbS @('shell', 'getprop', $Name)).Text.Trim()
}

function Norm([string]$Text) {
    if ($null -eq $Text) { return '' }
    $t = $Text -replace '^\s*\[\s*[0-9A-Za-z]\s*\]\s*', ''
    $t = $t -replace '\s+', ' '
    return $t.Trim().ToUpperInvariant()
}

function Get-ForegroundText {
    $r = AdbS @('shell', 'dumpsys', 'window') -AllowFail
    return (($r.Text -split "`r?`n") | Where-Object { $_ -match 'mCurrentFocus|mFocusedApp' }) -join "`n"
}

function Assert-ServiceModeForeground {
    $fg = Get-ForegroundText
    if ($fg -notmatch 'RilServiceModeApp|servicemodeapp') {
        throw "当前前台不是 ServiceMode（已停止以防误触）。"
    }
}

function Get-UiNodes {
    Assert-ServiceModeForeground
    $d = AdbS @('shell', 'uiautomator', 'dump', $script:RemoteXml) -AllowFail
    Remove-Item -LiteralPath $script:LocalXml -Force -ErrorAction SilentlyContinue
    [void](AdbS @('pull', $script:RemoteXml, $script:LocalXml) -AllowFail)
    if (-not (Test-Path -LiteralPath $script:LocalXml)) {
        throw "uiautomator 未能导出 ServiceMode 页面文本（当前系统可能限制了此方式）。输出：$($d.Text)"
    }
    $raw = Get-Content -LiteralPath $script:LocalXml -Raw -Encoding UTF8
    if (-not $raw -or $raw -notmatch '<hierarchy') {
        throw "uiautomator 导出的内容不是有效 XML。输出：$($d.Text)"
    }
    $xml = [xml]$raw
    return @($xml.SelectNodes('//node'))
}

function Get-AllLabels([object[]]$Nodes) {
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($n in $Nodes) {
        foreach ($v in @([string]$n.text, [string]$n.'content-desc')) {
            $t = $v.Trim()
            if ($t) { $list.Add($t) }
        }
    }
    return $list
}

function Find-UniqueNode {
    param(
        [object[]]$Nodes,
        [string]$Label,
        [switch]$AllowContains
    )
    $want = Norm $Label
    $exact = @()
    $part = @()
    foreach ($n in $Nodes) {
        foreach ($v in @([string]$n.text, [string]$n.'content-desc')) {
            $nv = Norm $v
            if (-not $nv) { continue }
            if ($nv -eq $want) { $exact += $n; break }
            if ($AllowContains -and $nv.Contains($want)) { $part += $n; break }
        }
    }
    if ($exact.Count -eq 1) { return $exact[0] }
    if ($exact.Count -gt 1) { throw "匹配到多个同名菜单项 '$Label'，为安全起见停止。" }
    if ($AllowContains -and $part.Count -eq 1) { return $part[0] }
    if ($AllowContains -and $part.Count -gt 1) { throw "模糊匹配到多个菜单项 '$Label'，为安全起见停止。" }
    return $null
}

function Tap-Node($Node, [string]$Desc, [int]$WaitMs = 900) {
    Assert-ServiceModeForeground
    $b = [string]$Node.bounds
    if ($b -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') {
        throw "无法解析按钮坐标 '$Desc': $b"
    }
    $x = [math]::Floor(([int]$Matches[1] + [int]$Matches[3]) / 2)
    $y = [math]::Floor(([int]$Matches[2] + [int]$Matches[4]) / 2)
    Write-Host "  -> 点击: $Desc ($x,$y)"
    [void](AdbS @('shell', 'input', 'tap', "$x", "$y"))
    Start-Sleep -Milliseconds $WaitMs
}

function Tap-MenuLabel([string]$Label, [switch]$AllowContains, [int]$WaitMs = 900) {
    $nodes = Get-UiNodes
    $node = Find-UniqueNode -Nodes $nodes -Label $Label -AllowContains:$AllowContains
    if (-not $node) {
        $seen = (Get-AllLabels $nodes | Select-Object -First 20) -join ' | '
        throw "未找到菜单项 '$Label'。当前页文字：$seen"
    }
    Tap-Node $node $Label $WaitMs
}

function Go-BackViaMenu {
    # 只使用 ServiceMode 右上角菜单里的 Back，绝不按系统返回键
    # 若当前处于结果终点页（如 please reboot the ue，菜单里没有 Back），返回 $false 由上层重进并重选 Stack
    $nodes = Get-UiNodes
    $more = Find-UniqueNode -Nodes $nodes -Label 'More options' -AllowContains
    if (-not $more) { $more = Find-UniqueNode -Nodes $nodes -Label '更多选项' -AllowContains }
    if (-not $more) { $more = Find-UniqueNode -Nodes $nodes -Label '更多選項' -AllowContains }
    if (-not $more) { return $false }
    Tap-Node $more '⋮ (More options)' 700
    $nodes2 = Get-UiNodes
    $back = Find-UniqueNode -Nodes $nodes2 -Label 'Back'
    if (-not $back) { $back = Find-UniqueNode -Nodes $nodes2 -Label '返回' }
    if (-not $back) { return $false }
    Tap-Node $back 'Back' 800
    return $true
}

function Enter-Nr5gWithStack([int]$TargetStack) {
    Open-ServiceModeMain
    foreach ($step in 'UE SETTING & INFO', 'SETTING', 'PROTOCOL', 'NR5G') {
        Tap-MenuLabel -Label $step
    }
    Write-Host "`n[*] 切换并校验 Stack $TargetStack" -ForegroundColor Cyan
    Tap-MenuLabel -Label 'Stack Selection'
    $stackNodes = Get-UiNodes
    $stackHit = Find-UniqueNode -Nodes $stackNodes -Label "STACK $TargetStack" -AllowContains
    if (-not $stackHit) {
        $seen = (Get-AllLabels $stackNodes) -join ' | '
        throw "未找到 Stack $TargetStack 选项，当前页：$seen"
    }
    Tap-Node $stackHit "Stack $TargetStack" 700
    $afterStack = Get-UiNodes
    $selected = (Get-AllLabels $afterStack) | Where-Object { $_ -match "SUB\s*$TargetStack\b" }
    if (-not $selected) {
        throw "未能确认已选中 SUB $TargetStack，已停止。"
    }
    if (-not (Go-BackViaMenu)) {
        throw "选中 Stack $TargetStack 后未能点 Back 返回。"
    }
    Return-ToNr5gConfig -TargetStack $TargetStack -NoReopen
}

function Test-IsNr5gConfigPage([object[]]$Nodes) {
    return ($null -ne (Find-UniqueNode -Nodes $Nodes -Label 'NR5G CONFIGURATION')) -and
           ($null -ne (Find-UniqueNode -Nodes $Nodes -Label 'PRUNE STATUS'))
}

function Return-ToNr5gConfig {
    param(
        [int]$TargetStack = 2,
        [switch]$NoReopen
    )
    for ($i = 0; $i -lt 8; $i++) {
        $nodes = Get-UiNodes
        if (Test-IsNr5gConfigPage $nodes) {
            return
        }
        $nNr = Find-UniqueNode -Nodes $nodes -Label 'NR5G'
        if ($nNr) { Tap-Node $nNr 'NR5G' 800; continue }

        $nProto = Find-UniqueNode -Nodes $nodes -Label 'PROTOCOL'
        if ($nProto) { Tap-Node $nProto 'PROTOCOL' 800; continue }

        $nSet = Find-UniqueNode -Nodes $nodes -Label 'SETTING'
        if ($nSet) { Tap-Node $nSet 'SETTING' 800; continue }

        $nUe = Find-UniqueNode -Nodes $nodes -Label 'UE SETTING & INFO'
        if ($nUe) { Tap-Node $nUe 'UE SETTING & INFO' 800; continue }

        if (-not (Go-BackViaMenu)) {
            if ($NoReopen) { break }
            Write-Host "  [提示] 当前页为结果提示页（无 Back 按钮），将自动重进 ServiceMode 并重新锁定 SUB $TargetStack ..." -ForegroundColor Yellow
            [void](AdbS @('shell', 'am', 'force-stop', 'com.sec.android.RilServiceModeApp') -AllowFail)
            Start-Sleep -Milliseconds 600
            Enter-Nr5gWithStack -TargetStack $TargetStack
            return
        }
    }
    $finalNodes = Get-UiNodes
    if (-not (Test-IsNr5gConfigPage $finalNodes)) {
        $seen = (Get-AllLabels $finalNodes | Select-Object -First 20) -join ' | '
        throw "未能回到 NR5G CONFIGURATION 页面，已停止。当前页：$seen"
    }
}

function Assert-ActiveStack([object[]]$Nodes, [int]$ExpectedStack) {
    $labels = Get-AllLabels $Nodes
    $hit = $labels | Where-Object { $_ -match "ACTIVE\s+STACK\s*=\s*SUB\s*$ExpectedStack\b" }
    if (-not $hit) {
        $actual = ($labels | Where-Object { $_ -match 'ACTIVE\s+STACK|STACK\s+Selected' }) -join ', '
        throw "卡槽栈校验失败！期望 SUB $ExpectedStack，实际看到：[$actual]。已立刻停止！"
    }
    Write-Host "  [OK] 卡槽校验通过: SUB $ExpectedStack" -ForegroundColor Green
}

function Open-ServiceModeMain {
    if ((Get-ForegroundText) -match 'RilServiceModeApp|servicemodeapp') {
        $n = Get-UiNodes
        if (Find-UniqueNode -Nodes $n -Label 'UE SETTING & INFO') {
            return
        }
        Write-Host "检测到 ServiceMode 停在子页面，先重启该诊断界面..."
        [void](AdbS @('shell', 'am', 'force-stop', 'com.sec.android.RilServiceModeApp') -AllowFail)
        Start-Sleep -Milliseconds 600
    }

    Write-Host "正在通过拨号器打开 *#27663368378# ..."
    [void](AdbS @('shell', 'am', 'broadcast', '-a', 'com.samsung.android.action.SECRET_CODE', '-d', 'android_secret_code://27663368378') -AllowFail)
    Start-Sleep -Seconds 2
    if ((Get-ForegroundText) -match 'RilServiceModeApp|servicemodeapp') { return }

    [void](AdbS @('shell', 'am', 'start', '-W', '-a', 'android.intent.action.DIAL') -AllowFail)
    Start-Sleep -Milliseconds 700
    foreach ($ev in 'KEYCODE_STAR', 'KEYCODE_POUND') {
        [void](AdbS @('shell', 'input', 'keyevent', $ev) -AllowFail)
    }
    [void](AdbS @('shell', 'input', 'text', '27663368378') -AllowFail)
    [void](AdbS @('shell', 'input', 'keyevent', 'KEYCODE_POUND') -AllowFail)
    Start-Sleep -Seconds 2

    if ((Get-ForegroundText) -notmatch 'RilServiceModeApp|servicemodeapp') {
        throw "未能自动进入 ServiceMode。请先解锁手机，确认原生拨号盘能打开 *#27663368378#（可手动拨开停在主菜单再重跑）。"
    }
}

try {
    $devLines = @((AdbRaw @('devices')).Text -split "`r?`n")
    $unauth = @($devLines | Where-Object { $_ -match '^\S+\s+unauthorized$' })
    if ($unauth.Count -gt 0) {
        throw "手机已连接但尚未授权 USB 调试（unauthorized），请看手机屏幕点 [允许] 后再重跑。"
    }
    $devs = @($devLines | Where-Object { $_ -match '^\S+\s+device$' })
    if ($devs.Count -ne 1) {
        throw "需要且仅需要连接 1 台已授权的 ADB 手机（当前：$($devs.Count) 台）。请解锁手机并插稳数据线。"
    }
    $script:Serial = ($devs[0] -split '\s+')[0].Trim()

    $model = Get-Prop 'ro.product.model'
    $csc   = Get-Prop 'ro.csc.sales_code'
    $net   = Get-Prop 'gsm.network.type'
    $rel   = Get-Prop 'ro.build.version.release'
    Write-Host "设备: $model | Android $rel | CSC=$csc | 当前制式=$net | 目标栈=SUB $Stack" -ForegroundColor Cyan

    if ((-not $ForceModel) -and ($model -notmatch '^SM-S(711|721|731|911|916|918|921|926|928|931|936|937|938|941|942|947|948)(U|U1)$')) {
        throw "机型 '$model' 不在美版 Galaxy S23-S26 U/U1 白名单内。如确认菜单结构一致，请先跑 DryRun 或显式加 -ForceModel。"
    }

    if ($Apply) {
        Write-Host ""
        Write-Host "即将执行修改（只操作 SUB $Stack，不改 CSC、不清数据、不碰 GCF/RESET/EFS/DELETE）：" -ForegroundColor Yellow
        Write-Host "  1) PRUNE STATUS -> Remove NR5G PRUNE（若已 removed 则跳过）"
        if ($EnableVoNR) {
            Write-Host "  2) NR5G VONR CONTROL -> SUPPORT VONR（若已带 (*) 则跳过）"
            Write-Host "  3) SA/NSA Mode Control -> Remove SA permit list"
        } else {
            Write-Host "  2) SA/NSA Mode Control -> Remove SA permit list"
        }
        $ans = Read-Host "确认请手动输入大写 YES"
        if ($ans -cne 'YES') { throw "已取消，未对手机做任何修改。" }
    } else {
        Write-Host "模式: DryRun 只读探测（不会点击任何修改项）" -ForegroundColor Green
    }

    # 1. 打开主菜单、进入 NR5G CONFIGURATION 并锁定目标 Stack
    Enter-Nr5gWithStack -TargetStack $Stack

    # 2. PRUNE STATUS -> Remove NR5G PRUNE（如未移除）
    Write-Host "`n[1] 检查 PRUNE STATUS" -ForegroundColor Cyan
    Tap-MenuLabel -Label 'PRUNE STATUS'
    $prNodes = Get-UiNodes
    Assert-ActiveStack $prNodes $Stack
    $alreadyRm = (Get-AllLabels $prNodes) | Where-Object { $_ -match 'is removed\s*\(\*\)|Restore NR5G PRUNE' }
    if ($alreadyRm) {
        Write-Host "  [OK] NR5G PRUNE 已经是 removed 状态，跳过。" -ForegroundColor Green
    } else {
        $rmPrune = Find-UniqueNode -Nodes $prNodes -Label 'Remove NR5G PRUNE'
        if (-not $rmPrune) { throw "未找到 'Remove NR5G PRUNE'。" }
        if ($Apply) {
            Tap-Node $rmPrune 'Remove NR5G PRUNE' 1000
        } else {
            Write-Host "  [DryRun] 已定位到 'Remove NR5G PRUNE'（未点击）" -ForegroundColor Green
        }
    }
    Return-ToNr5gConfig -TargetStack $Stack

    # 3. 可选：NR5G VONR CONTROL -> SUPPORT VONR
    if ($EnableVoNR) {
        Write-Host "`n[2] 检查 NR5G VONR CONTROL" -ForegroundColor Cyan
        Tap-MenuLabel -Label 'NEXT PAGE' -AllowContains
        $vNodes = Get-UiNodes
        $vonrMenu = Find-UniqueNode -Nodes $vNodes -Label 'VONR CONTROL' -AllowContains
        if (-not $vonrMenu) {
            $next2 = Find-UniqueNode -Nodes $vNodes -Label 'NEXT PAGE' -AllowContains
            if ($next2) {
                Tap-Node $next2 'NEXT PAGE' 800
                $vNodes = Get-UiNodes
                $vonrMenu = Find-UniqueNode -Nodes $vNodes -Label 'VONR CONTROL' -AllowContains
            }
        }
        if (-not $vonrMenu) { throw "未找到 'VONR CONTROL' 菜单。" }
        Tap-Node $vonrMenu 'VONR CONTROL' 900
        $vcNodes = Get-UiNodes
        Assert-ActiveStack $vcNodes $Stack
        $alreadyVonr = (Get-AllLabels $vcNodes) | Where-Object { $_ -match 'SUPPORT\s+VONR\s*\(\*\)' }
        if ($alreadyVonr) {
            Write-Host "  [OK] SUPPORT VONR 已经是选中状态，跳过。" -ForegroundColor Green
        } else {
            $supVonr = Find-UniqueNode -Nodes $vcNodes -Label 'SUPPORT VONR'
            if (-not $supVonr) { throw "未找到 'SUPPORT VONR'。" }
            if ($Apply) {
                Tap-Node $supVonr 'SUPPORT VONR' 1000
            } else {
                Write-Host "  [DryRun] 已定位到 'SUPPORT VONR'（未点击）" -ForegroundColor Green
            }
        }
        Return-ToNr5gConfig -TargetStack $Stack
    }

    # 4. SA/NSA Mode Control -> Remove SA permit list（放最后，因为点完会停在 please reboot the ue 提示页）
    Write-Host "`n[3] 检查 SA/NSA Mode Control" -ForegroundColor Cyan
    Tap-MenuLabel -Label 'SA/NSA Mode Control'
    $saNodes = Get-UiNodes
    Assert-ActiveStack $saNodes $Stack
    $rmSa = Find-UniqueNode -Nodes $saNodes -Label 'Remove SA permit list'
    if (-not $rmSa) { throw "未找到 'Remove SA permit list'。" }
    if ($Apply) {
        Tap-Node $rmSa 'Remove SA permit list' 1000
    } else {
        Write-Host "  [DryRun] 已定位到 'Remove SA permit list'（未点击）" -ForegroundColor Green
    }

    Write-Host "`n全部完成！" -ForegroundColor Green
    if ($Apply -and $Reboot) {
        Write-Host "正在重启手机..."
        [void](AdbS @('reboot'))
    } elseif ($Apply) {
        Write-Host "请手动正常重启手机以使修改生效。" -ForegroundColor Yellow
    }
} finally {
    Remove-Item -LiteralPath $script:LocalXml -Force -ErrorAction SilentlyContinue
    if ($script:Serial) {
        [void](AdbS @('shell', 'rm', '-f', $script:RemoteXml) -AllowFail)
    }
}
