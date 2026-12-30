# Samsung US 5G SA + VoNR Helper

English version available [here](README.en.md).

美版三星 Galaxy（`U` / `U1`）在中国大陆插国内卡恢复 **5G SA** 与 **VoNR（通话不回落 4G）** 的 Windows ADB 自动化脚本，附带一份落盘前自动脱敏的只读诊断脚本。

**免 Root、不解锁 Bootloader、不改 CSC（保持 `XAA` 与官方在线 OTA）、不清数据、不碰 eSIM、Knox 保持 `0x0`。**

## 适用与实测状态

### 已实测通过

| 机型 | 固件 / 系统 | CSC | 运营商与卡槽 | 实测结果 |
|---|---|---|---|---|
| `SM-S931U1` (Galaxy S25 美版无锁) | Android 17 / One UI 9 (`2026-12-05`) | `XAA` | 双卡 DSDS：`SIM 1 (SUB 1)` 海外 eSIM + `SIM 2 (SUB 2)` 中国电信实体卡 | 中国电信 `n78` **5G SA (`NR_SA`)** + **VoNR** 通话正常，DryRun 与恢复流程通过 |

### 理论兼容（未逐一真机验证）

- **机型**：默认白名单覆盖美版高通 `S23 / S24 / S25 / S26` 系列（`SM-S711/721/731/911/916/918/921/926/928/931/936/937/938/941/942/947/948` 的 `U`/`U1`）。其他型号可加 `-ForceModel` 先跑只读 DryRun 确认菜单一致。
- **运营商**：除已实测的中国电信外，**中国移动、中国联通、中国广电**及其他非美区 5G SA 运营商原理完全相同（美版硬件支持 `n1/n3/n5/n28/n41/n78`，仅缺移动/广电的 `n79`）。

## 为什么美版机在国内卡 4G（原理）

在 `SM-S931U1`（`XAA`）上的只读诊断确认，卡 4G 通常**不是**硬件缺频段，也**不是** Android 框架层 `CarrierConfig` 被禁用：

1. `*#2263#` 里国内主力 Sub-6 频段（`n1/n3/n5/n28/n41/n78`）的 `NSA-SA` 掩码原本就是全开的，`CarrierConfig` 的 `carrier_nr_availabilities` 也默认是 `[1, 2]`（所以 Pixel IMS / Shizuku 覆盖框架配置对美版三星没用）。
2. 国内运营商大量区域已关闭或限制 NSA（实测小区 `*#0011#` 显示 `UPPERLAYER_IND_R15: Not Suppo`、`DCNR_RESTRICTION: TRUE`），网络侧主要走 **5G SA**。
3. 但美版 `XAA` 基带自带 **SA 白名单（`SA permit list`）** 和 **`NR5G PRUNE`**，本地直接跳过国内运营商（`460-00` / `460-01` / `460-11` / `460-15`）的 SA 注册；同时基带默认勾选 **`SUPPORT EPSFB`**，导致接打电话时回落到 4G VoLTE。

本脚本通过 ADB 驱动三星自带的 `ServiceMode`（`*#27663368378#`），只修改以下 3 个基带选项（绝不发串口 AT 指令，也不碰 `Change CSC`、`GCF`、`RESET`、`EFS`、`DELETE`）：

1. `NR5G -> SA/NSA Mode Control -> Remove SA permit list`（开启 5G SA 的关键）
2. `NR5G -> PRUNE STATUS -> Remove NR5G PRUNE`（已为 `removed (*)` 时自动跳过）
3. `NR5G -> NEXT PAGE -> NR5G VONR CONTROL -> SUPPORT VONR`（仅在传入 `-EnableVoNR` 时执行；已选中时自动跳过）

为避免误触和双卡错槽，脚本做了三道保护：
- **默认只读 DryRun**：不加 `-Apply` 只走菜单校验，不点击任何修改项；加 `-Apply` 后仍需手动输入大写 `YES`。
- **文本唯一匹配**：每步用 `uiautomator dump` 拉取当前页 XML（UTF-8 读取，解决中文 Windows GBK 乱码），不写死坐标；找不到、重名或前台离开 `ServiceMode` 立刻退出。
- **不中途 `force-stop`**：很多同类脚本每步重启 `ServiceMode`，在双卡机上会导致基带栈重置回 `SUB 1`。本脚本全程走右上角 `⋮ -> Back`（兼容英文 / 简体 / 繁体），且每进一个设置页前强制校验屏幕出现 `ACTIVE STACK = SUB <N>`。

## 使用方法

### 准备环境

1. **Windows 电脑**（PowerShell 5.1+）与数据线。
2. **[Samsung Android USB Driver](https://developer.samsung.com/android-usb-driver)**：下载安装三星官方驱动。
3. **下载本工具**：直接到 [Releases](https://github.com/ssqs-end/samsung-us-5g-sa-vonr-helper/releases) 下载 **`portable-with-adb.zip`**（已内置校验过 `Google LLC` 签名的官方 `platform-tools`，解压即用，无需另下 ADB）。  
   *如果只下了精简源码包，脚本也会在缺少 `adb.exe` 时自动从 Google 官方下载并验签。*
4. **手机端**：
   - 关闭「自动拦截程序（Auto Blocker）」（设置 -> 安全和隐私 -> 自动拦截程序）。
   - 开启 **USB 调试**，插线后在手机上点允许。
   - *注：双击 `一键启动.cmd` 后会自动识别国内卡（`460`）在卡槽 1 还是卡槽 2，一般无需手动查；也可拨 `*#0011#` 核对。*

### 第一步：首次解开拨号暗码 `*#27663368378#`（通常只需一次）

> 注意：这不是解锁 Bootloader，无需 Root，也不改 CSC。

先在三星自带拨号盘输入 `*#27663368378#`：
- **能直接弹出 `ServiceMode`** -> 跳过此步，直接看「第二步」。
- **提示“无效的 MMI 码”** -> 按下面做一次：
  1. 先在拨号盘试 `*#0808#`，确认能打开 `USB Settings` 后退出（留好退路，防止卡在 DIAG 模式）。
  2. 安装三星官方 USB 驱动，自行从 `samfw.com` 下载最新版 **SamFw Tool**（闭源工具，本仓库不内置；操作前建议备份重要数据）。
  3. 手机解锁亮屏连电脑，打开 SamFw，确认识别到 `SAMSUNG Mobile USB Modem (COMx)`，切到 **`Samsung -> MTP`**，**只点 `Enable Secret code for Verizon`**（名字带 Verizon，美版 U/U1 通用）。
     - **注意防误触**：它正上方紧挨着 **`Factory Reset`**，下方有 `Change CSC` / `KG Unlock`，切勿点错。
  4. 如日志停在 `Waiting for DIAG...`，手机拨 `*#0808#` -> 选 **`DM + MODEM + ADB`** -> 点 `OK`（不要点 `REBOOT`），等待跑完 `Enabling secret code... OK` 与 `Disable DIAG... OK`。
  5. 关掉 SamFw，手机拨 `*#0808#` 确认已切回 **`MTP + ADB`**（否则手动选回点 `OK`）。再拨 `*#27663368378#`，能进主菜单即可（不行先重启一次再试）。

### 第二步：先探测，再恢复

手机保持**解锁亮屏**，执行期间（约 1 分钟）**不要触碰屏幕**。

**方式 A：全中文一键菜单（最推荐）**
直接双击根目录的 **`一键启动.cmd`**，会自动识别手机状态和国内卡所在卡槽：
- 先按 **`3`** 跑一遍只读探测（不改任何设置），确认通过；
- 再按 **`1`** 一键恢复 **5G SA + VoNR**（或按 **`2`** 仅恢复 5G SA），输入大写 `YES`，完成后自动重启。
- 需要排错时按 **`4`** 导出自动脱敏的只读诊断日志；忘记解锁暗码或回滚 VoNR 步骤可按 **`5`** 查看。

*(原独立快捷脚本 `01-dryrun-probe.cmd` / `02-apply-5g-sa-vonr.cmd` / `03-readonly-diag.cmd` 也保留可用。)*

**方式 B：PowerShell 命令行**
```powershell
# 1. 只读探测（不点击任何修改项）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\recover-5g-sa.ps1 -Stack 2 -EnableVoNR

# 2. 探测通过后执行恢复并重启
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\recover-5g-sa.ps1 -Stack 2 -EnableVoNR -Apply -Reboot

# 3. 脱敏只读诊断
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\readonly-diag.ps1
```

参数：` -Stack 1|2`（默认 `2`）、`-EnableVoNR`（开启 VoNR）、`-Apply`（实际点击）、`-Reboot`（完成后重启）、`-Adb <路径>`、`-ForceModel`。

## 如何确认已经生效

1. 重启开机后等 20–30 秒，状态栏应出现 `5G` 图标。
2. 拨 **`*#0011#`** 选择对应卡槽，看到 **`MM5G(REGISTERED)`** 与具体频段（如 `NR_BAND: n78`、`NR_BW: 100 MHz`）即确认已真正驻留在 5G SA。
3. **开启 VoNR 后务必实测通话**：打一次客服号（如 `10000` / `10086` / `10010`）看通话时是否保持 `5G` 且声音正常，再找另一部手机**呼入**测试一次确保不漏接。

## 常见问题 (FAQ)

### 开了 VoNR 后打不通电话或漏接怎么回滚？

拨 `*#27663368378#` -> `UE SETTING & INFO` -> `SETTING` -> `PROTOCOL` -> `NR5G` -> `Stack Selection`（选对应卡槽）-> 返回 -> `NEXT PAGE` -> `NR5G VONR CONTROL`，点回 **`[1] SUPPORT EPSFB`** 并重启手机，即可 100% 恢复成 4G 回落通话。

### 重启手机或系统更新后会失效吗？

- **正常重启 / 修改常规系统设置**：一般不会失效。
- **热插拔 SIM 卡、频繁开关 eSIM、重置网络设置，或大版本/基带 OTA 更新**：可能触发高通 MBN 回写导致回到 4G。正常插拔卡不会重新锁住 `*#27663368378#`，直接重跑一次脚本即可；仅当大版本补丁重锁暗码时需要重做一次「第一步」。

### 会影响官方 OTA、Knox 或手机里的 eSIM 吗？

不会。CSC 保持原版 `XAA`，不刷机、不解锁 BL、不改系统分区，官方在线 OTA 与 Knox `0x0` 均不受影响，也不触碰 eUICC 里的 eSIM 配置文件。

### 为什么连上 5G SA 了，千兆套餐测速只有 300–400 Mbps？

美版 `XAA` 固件的底层 MBN 能力表主要针对北美频段组合，通常不含国内运营商的 `n78+n78` / `n41+n28` 等跨区 5G-A 载波聚合组合，因此大多停留在单载波（如 `n78` / `n41`）。本仓库不建议为了追求跑分去改 `GCF` CSC（会断官方 OTA）或盲刷底层 EFS。

### 反馈问题与隐私提醒

提 Issue 时请附上机型、Android/补丁版本、运营商以及脱敏后的日志。`readonly-diag.ps1` 落盘前会自动替换 IMEI、ICCID、IMSI、EID、序列号和手机号，但公开发布前仍请人工复查并遮挡小区位置信息（`TAC` / `PCI` / `GUTI`）。

## 致谢与协议

本仓库参考了 [byzosc/s25edge-usa](https://github.com/byzosc/s25edge-usa) 与 [hyh9335/galaxy-nr-tools](https://github.com/hyh9335/galaxy-nr-tools) 的自动化与安全校验思路。

[MIT License](LICENSE) · [更新日志 (CHANGELOG)](CHANGELOG.md)
