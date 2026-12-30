# 更新日志 / Changelog

记录本项目各公开版本的主要变更。所有版本均保持免 Root、不改 CSC（保 `XAA` / 官方 OTA）、不清数据、不碰 eSIM。

---

## v1.1.2 (2026-12-30)

**当前推荐版本**（已在 `SM-S931U1` / Android 17 / `XAA` / `SUB 2` 真机完成端到端 `-Apply` 与自动重启全流程验证）。

### 修复 / Fixed
- 修复从 `NR5G PRUNE STATUS MENU` 返回时，因页面标题包含 `PRUNE STATUS` 导致模糊匹配误判已回到 `NR5G CONFIGURATION` 主页的问题；改为精确双匹配 `NR5G CONFIGURATION` + `PRUNE STATUS`。
- 修复中文 Windows PowerShell 5.1 控制台读取 `adb` 输出时，国内运营商名称（如“中国电信”）可能显示为 GBK 乱码的问题；增加控制台 UTF-8 设置与 `460xx` 运营商中文名称映射。

---

## v1.1.1 (2026-12-30)

### 修复 / Fixed
- 修复首次运行 `一键启动.cmd` 时，`adb` 拉起守护进程向 stderr 输出 `* daemon not running; starting now at tcp:5037` 在 PowerShell 5.1 严格模式下直接中止的问题。
- 修复真机执行 `-Apply` 点完 `Remove SA permit list` 进入 `please reboot the ue` 终点提示页后，右上角菜单无 `Back` 按钮导致中止的问题：
  - 将操作顺序调整为 `Remove NR5G PRUNE` -> `SUPPORT VONR` -> `Remove SA permit list`（把进入终点提示页的项放到最后）。
  - 为返回导航增加兜底：遇到无 `Back` 按钮的结果页时自动重进 `ServiceMode` 并重新锁定目标 `SUB 1/2`。
- 优化启动器非交互输入边界与重复标题显示。

---

## v1.1.0 (2026-12-30)

### 新增 / Added
- 新增 **`一键启动.cmd`** 与 `scripts/launcher.ps1`：全中文交互菜单，自动检查手机连接与 USB 调试授权状态，**自动识别国内卡（MCC `460`）所在卡槽（`SUB 1` / `SUB 2`）**，内置首次解锁 `*#27663368378#` 暗码说明与 VoNR 回滚说明。
- 新增 `scripts/ensure-adb.ps1`：自动查找本地 `adb.exe`；若缺失则自动从 Google 官方地址下载 `platform-tools` 并校验 `Google LLC` 数字签名。
- Releases 新增开箱即用的便携完整包（`*-portable-with-adb.zip`，内置已验签 `Google LLC` 官方 `platform-tools` 与 `NOTICE.txt`），并新增 `THIRD_PARTY_NOTICES.md`。

---

## v1.0.0 (2026-12-28)

首个公开版本 / Initial public release.

### 新增 / Added
- `scripts/recover-5g-sa.ps1`：基于 ADB + `uiautomator dump` 文本唯一匹配的美版三星 `U/U1` 5G SA + 可选 VoNR 恢复脚本；默认只读 DryRun，全程用 `⋮ -> Back` 导航不中途 `force-stop`，每页强制校验 `ACTIVE STACK = SUB <1|2>`，兼容英文 / 简体中文 / 繁体中文界面与 Windows PowerShell 5.1 UTF-8 读取。
- `scripts/readonly-diag.ps1`：纯只读 5G 诊断脚本，落盘前自动将 IMEI、ICCID、IMSI、EID、序列号与手机号脱敏为 `[REDACTED]`。
- `01-dryrun-probe.cmd`、`02-apply-5g-sa-vonr.cmd`、`03-readonly-diag.cmd`：Windows 快捷批处理入口。
- `README.md`、`README.en.md`、`LICENSE`（MIT）：中英双语文档，包含底层原理、首次解锁 `*#27663368378#` 步骤、验证方法与 VoNR 回滚指引。
