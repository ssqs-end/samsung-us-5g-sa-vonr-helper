# 美版三星 Galaxy (U/U1) 5G SA + VoNR 全中文一键交互启动器
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$Host.UI.RawUI.WindowTitle = '美版三星 5G SA + VoNR 一键工具'

$repoRoot = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'ensure-adb.ps1')

function Show-Banner {
    Clear-Host
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host "   美版三星 Galaxy (U/U1) 5G SA + VoNR 一键工具" -ForegroundColor Cyan
    Write-Host "   免 Root · 不改 CSC · 保官方 OTA · 不清数据 / 不碰 eSIM" -ForegroundColor DarkCyan
    Write-Host "================================================================" -ForegroundColor Cyan
}

function Invoke-AdbSafe([string]$Adb, [string[]]$ArgsList) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $raw = & $Adb @ArgsList 2>&1
        return ($raw | Out-String)
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Get-DeviceSummary([string]$Adb) {
    $out = Invoke-AdbSafe $Adb @('devices')
    $lines = @($out -split "`r?`n")
    $unauth = @($lines | Where-Object { $_ -match '^\S+\s+unauthorized$' })
    if ($unauth.Count -gt 0) {
        return [pscustomobject]@{ State = 'unauthorized' }
    }
    $devs = @($lines | Where-Object { $_ -match '^\S+\s+device$' })
    if ($devs.Count -eq 0) {
        return [pscustomobject]@{ State = 'none' }
    }
    if ($devs.Count -gt 1) {
        return [pscustomobject]@{ State = 'multiple'; Count = $devs.Count }
    }
    $serial = ($devs[0] -split '\s+')[0].Trim()
    function Prop($k) { (Invoke-AdbSafe $Adb @('-s', $serial, 'shell', 'getprop', $k)).Trim() }

    $model = Prop 'ro.product.model'
    $rel   = Prop 'ro.build.version.release'
    $patch = Prop 'ro.build.version.security_patch'
    $csc   = Prop 'ro.csc.sales_code'
    $net   = Prop 'gsm.network.type'
    $simNums  = (Prop 'gsm.sim.operator.numeric') -split ','
    $simNames = (Prop 'gsm.sim.operator.alpha') -split ','

    $cnMap = @{
        '46000'='中国移动'; '46002'='中国移动'; '46004'='中国移动'; '46007'='中国移动'; '46008'='中国移动'
        '46001'='中国联通'; '46006'='中国联通'; '46009'='中国联通'
        '46003'='中国电信'; '46005'='中国电信'; '46011'='中国电信'
        '46015'='中国广电'
    }
    $suggestedStack = $null
    $cnInfo = @()
    for ($i = 0; $i -lt $simNums.Count; $i++) {
        $num = $simNums[$i].Trim()
        $nm  = if ($cnMap.ContainsKey($num)) { $cnMap[$num] } elseif ($i -lt $simNames.Count) { $simNames[$i].Trim() } else { '' }
        $slot = $i + 1
        if ($num -match '^460') {
            if (-not $suggestedStack) { $suggestedStack = $slot }
            $cnInfo += "卡槽 $slot (SUB $slot): $nm ($num)"
        }
    }
    if (-not $suggestedStack) { $suggestedStack = 2 }

    return [pscustomobject]@{
        State          = 'ready'
        Model          = $model
        Android        = $rel
        Patch          = $patch
        Csc            = $csc
        Network        = $net
        SuggestedStack = $suggestedStack
        CnSims         = $cnInfo
    }
}

function Prompt-Stack([int]$DefaultStack) {
    $ans = Read-Host "请输入目标卡槽编号 Stack [1 或 2，直接回车默认 $DefaultStack]"
    if ([string]::IsNullOrWhiteSpace($ans)) { return $DefaultStack }
    if ($ans -eq '1' -or $ans -eq '2') { return [int]$ans }
    Write-Host "输入无效，已使用默认值 $DefaultStack。" -ForegroundColor Yellow
    return $DefaultStack
}

function Show-UnlockGuide {
    Write-Host ""
    Write-Host "---------------- 首次解锁 *#27663368378# 暗码说明 ----------------" -ForegroundColor Cyan
    Write-Host "注意：这不是解锁 Bootloader（免 Root、不改 CSC、Knox 保持 0x0）。"
    Write-Host ""
    Write-Host "1. 先关闭手机「自动拦截程序」（设置 -> 安全和隐私 -> 自动拦截程序）。"
    Write-Host "2. 在三星自带电话拨号盘输入 *#27663368378#："
    Write-Host "   - 如果直接弹出 ServiceMode 主菜单：说明已解锁，无需再操作。"
    Write-Host "   - 如果提示“无效的 MMI 码”："
    Write-Host "     a) 先拨 *#0808# 确认能打开 USB Settings 后退出（作为退路）；"
    Write-Host "     b) 安装三星官方 USB 驱动，从 samfw.com 下载新版 SamFw Tool；"
    Write-Host "     c) 打开 SamFw -> Samsung -> MTP，只点 [Enable Secret code for Verizon]"
    Write-Host "        （注意：正上方是 Factory Reset，下方是 Change CSC，千万别点错！）；"
    Write-Host "     d) 若卡在 Waiting for DIAG，手机拨 *#0808# 选 [DM + MODEM + ADB] 点 OK；"
    Write-Host "     e) 跑完关掉 SamFw，手机拨 *#0808# 确认切回 [MTP + ADB] 点 OK 即可。"
    Write-Host ""
    Write-Host "---------------- VoNR 通话异常处理（一键回滚） ----------------" -ForegroundColor Cyan
    Write-Host "开启 VoNR 后请务必测试一次呼出（如 10000/10086/10010）和一次他人呼入。"
    Write-Host "若遇到打不通、没声音或漏接，手动回滚："
    Write-Host "  *#27663368378# -> UE SETTING & INFO -> SETTING -> PROTOCOL -> NR5G"
    Write-Host "  -> Stack Selection（选对应卡槽）-> 返回 -> NEXT PAGE -> NR5G VONR CONTROL"
    Write-Host "  -> 点回 [1] SUPPORT EPSFB -> 正常重启手机即可完全还原。"
    Write-Host "------------------------------------------------------------------" -ForegroundColor Cyan
    Write-Host ""
}

try {
    $adb = Resolve-OrDownloadAdb -RepoRoot $repoRoot

    while ($true) {
        Show-Banner
        Write-Host "正在检查手机连接状态..." -ForegroundColor DarkGray
        $dev = Get-DeviceSummary -Adb $adb

        Write-Host ""
        switch ($dev.State) {
            'ready' {
                Write-Host "  已连接手机: $($dev.Model) | Android $($dev.Android) ($($dev.Patch)) | CSC=$($dev.Csc)" -ForegroundColor Green
                Write-Host "  当前网络制式: $($dev.Network)" -ForegroundColor Green
                if ($dev.CnSims.Count -gt 0) {
                    Write-Host "  自动识别到国内卡: $($dev.CnSims -join ' ; ')" -ForegroundColor Green
                } else {
                    Write-Host "  未自动识别到 460 国内卡，默认卡槽设为 Stack $($dev.SuggestedStack)（可手动改）" -ForegroundColor Yellow
                }
            }
            'unauthorized' {
                Write-Host "  手机已连接，但尚未授权 USB 调试（unauthorized）！" -ForegroundColor Yellow
                Write-Host "  请解锁手机看屏幕，点【允许 USB 调试】（可勾选始终允许），然后按 [R] 刷新。" -ForegroundColor Yellow
            }
            'none' {
                Write-Host "  未检测到手机连接。请检查：" -ForegroundColor Yellow
                Write-Host "    1) 数据线已插稳且手机已亮屏解锁；"
                Write-Host "    2) 手机开发者选项已开启【USB 调试】；"
                Write-Host "    3) 电脑已安装三星官方 USB 驱动。准备好后按 [R] 刷新。"
            }
            'multiple' {
                Write-Host "  检测到 $($dev.Count) 台 ADB 设备，请只保留要操作的那一台手机后按 [R] 刷新。" -ForegroundColor Red
            }
        }

        Write-Host ""
        Write-Host "请选择要执行的操作：" -ForegroundColor White
        Write-Host "  [1] 一键恢复 5G SA + VoNR（推荐，通话不掉 4G，完成后自动重启）"
        Write-Host "  [2] 一键仅恢复 5G SA（不开 VoNR，通话走 4G 回落最稳）"
        Write-Host "  [3] 只读探测 DryRun（仅检查脚本能否认出菜单，绝不点击任何开关）"
        Write-Host "  [4] 导出脱敏只读诊断日志（排查为什么卡在 4G，自动隐藏隐私标识）"
        Write-Host "  [5] 查看首次解锁暗码（*#27663368378#）与 VoNR 回滚说明"
        Write-Host "  [R] 刷新手机连接状态"
        Write-Host "  [0] 退出"
        Write-Host ""

        $rawChoice = Read-Host "请输入编号并回车"
        if ($null -eq $rawChoice) { break }
        $choice = $rawChoice.Trim().ToUpperInvariant()
        if ($choice -eq '0') { break }
        if ($choice -eq 'R' -or $choice -eq '') { continue }
        if ($choice -eq '5') {
            Show-UnlockGuide
            Read-Host "按回车返回主菜单" | Out-Null
            continue
        }

        if ($dev.State -ne 'ready') {
            Write-Host "`n手机尚未就绪，请先连好手机并允许 USB 调试后再试。" -ForegroundColor Red
            Read-Host "按回车返回主菜单" | Out-Null
            continue
        }

        $recoverScript = Join-Path $PSScriptRoot 'recover-5g-sa.ps1'
        $diagScript    = Join-Path $PSScriptRoot 'readonly-diag.ps1'

        switch ($choice) {
            '1' {
                $stack = Prompt-Stack $dev.SuggestedStack
                Write-Host "`n请保持手机亮屏解锁，执行期间（约 1 分钟）不要碰屏幕！" -ForegroundColor Yellow
                try {
                    & $recoverScript -Adb $adb -Stack $stack -EnableVoNR -Apply -Reboot
                } catch {
                    Write-Host "`n执行中止：$($_.Exception.Message)" -ForegroundColor Red
                }
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '2' {
                $stack = Prompt-Stack $dev.SuggestedStack
                Write-Host "`n请保持手机亮屏解锁，执行期间（约 1 分钟）不要碰屏幕！" -ForegroundColor Yellow
                try {
                    & $recoverScript -Adb $adb -Stack $stack -Apply -Reboot
                } catch {
                    Write-Host "`n执行中止：$($_.Exception.Message)" -ForegroundColor Red
                }
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '3' {
                $stack = Prompt-Stack $dev.SuggestedStack
                Write-Host "`n开始只读探测（不会点任何修改开关），期间请勿碰屏幕..." -ForegroundColor Green
                try {
                    & $recoverScript -Adb $adb -Stack $stack -EnableVoNR
                } catch {
                    Write-Host "`n探测中止：$($_.Exception.Message)" -ForegroundColor Red
                }
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '4' {
                Write-Host "`n开始运行纯只读脱敏诊断..." -ForegroundColor Cyan
                try {
                    & $diagScript -Adb $adb
                } catch {
                    Write-Host "`n诊断失败：$($_.Exception.Message)" -ForegroundColor Red
                }
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            default {
                Write-Host "无效选项，请重新输入。" -ForegroundColor Yellow
                Start-Sleep -Seconds 1
            }
        }
    }
} catch {
    Write-Host ""
    Write-Host "发生错误：$($_.Exception.Message)" -ForegroundColor Red
    Read-Host "按回车退出" | Out-Null
    exit 1
}
