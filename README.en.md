# Samsung US 5G SA + VoNR Helper

中文说明请看 [这里](README.md).

Windows ADB automation scripts to restore **5G SA** and optional **VoNR** on US Samsung Galaxy (`U`/`U1`) devices used outside North America (tested with mainland China carriers), along with a privacy-redacted read-only diagnostic script.

**No root, no bootloader unlock, no CSC change (keeps `XAA` and official OTA updates), no factory reset, untouched eSIM profiles, Knox remains `0x0`.**

## Compatibility

### Verified

| Model | OS / Security Patch | CSC | SIM Setup | Verified Result |
|---|---|---|---|---|
| `SM-S931U1` (US Unlocked Galaxy S25) | Android 17 / One UI 9 (`2026-12-05`) | `XAA` | DSDS: `SIM 1 (SUB 1)` roaming eSIM + `SIM 2 (SUB 2)` China Telecom pSIM | China Telecom `n78` **5G SA (`NR_SA`)** + **VoNR** calls working; DryRun & recovery verified |

### Expected to work (untested per-model)

- **Models**: The default allowlist covers US Qualcomm `S23 / S24 / S25 / S26` `U`/`U1` variants (`SM-S711/721/731/911/916/918/921/926/928/931/936/937/938/941/942/947/948`). Other models can be tested safely in DryRun mode with `-ForceModel`.
- **Carriers**: Applies equally to **China Mobile, China Unicom, China Telecom, China Broadnet (CBN)**, and other non-US 5G SA carriers (US hardware supports `n1/n3/n5/n28/n41/n78`; only `n79` is absent in hardware).

## How it works

Read-only diagnostics on `SM-S931U1` (`XAA`) showed that being stuck on 4G LTE in mainland China is usually **not** a missing RF band mask or an Android framework `CarrierConfig` block:

1. `*#2263#` already has `NSA-SA` band masks enabled for `n1/n3/n5/n28/n41/n78`, and `CarrierConfig` already has `carrier_nr_availabilities = [1, 2]` (which is why Pixel IMS / Shizuku `overrideConfig` patches do not help here).
2. Many Chinese 5G towers have disabled NSA (`*#0011#` reports `UPPERLAYER_IND_R15: Not Suppo` and `DCNR_RESTRICTION: TRUE`), leaving **5G SA** as the only path to 5G.
3. US `XAA` modem defaults enforce an **SA permit list** and **NR5G PRUNE**, causing the modem to skip non-US SA PLMNs locally, while **`SUPPORT EPSFB`** drops voice calls back to 4G VoLTE.

This script drives Samsung's built-in `ServiceMode` (`*#27663368378#`) via ADB and only touches three items (no raw AT/serial writes, no `Change CSC`, no `GCF` / `RESET` / `EFS` / `DELETE` entries):

1. `NR5G -> SA/NSA Mode Control -> Remove SA permit list` (enables 5G SA)
2. `NR5G -> PRUNE STATUS -> Remove NR5G PRUNE` (auto-skipped if already `removed (*)`)
3. `NR5G -> NEXT PAGE -> NR5G VONR CONTROL -> SUPPORT VONR` (opt-in via `-EnableVoNR`; auto-skipped if already selected `(*)`)

Safety guardrails:
- **DryRun by default**: walks and verifies every page without tapping any setting unless `-Apply` is passed and you type `YES`.
- **Unique text matching (no hardcoded coordinates)**: reads live UI XML via `uiautomator dump` (pulled and parsed as UTF-8 to avoid Windows PowerShell 5.1 GBK issues) and aborts if `ServiceMode` loses focus or a label is missing/ambiguous.
- **Dual-SIM `SUB 2` safe**: never calls `force-stop` mid-run (which resets `ServiceMode` back to `SUB 1`). Navigates via `⋮ -> Back` (supports English, Simplified Chinese, and Traditional Chinese) and asserts `ACTIVE STACK = SUB <N>` on every target page.

## Instructions

### Prerequisites

1. **Windows PC** (PowerShell 5.1+) and a USB data cable.
2. **[Samsung Android USB Driver](https://developer.samsung.com/android-usb-driver)**: install the official driver.
3. **Download**: grab **`*-portable-with-adb.zip`** from [Releases](https://github.com/ssqs-end/samsung-us-5g-sa-vonr-helper/releases) (bundles official `Google LLC`-signed `platform-tools` + `NOTICE.txt`, ready out of the box).  
   *If you use the slim source zip without `adb.exe`, the scripts will automatically download and verify official `platform-tools` from `dl.google.com` on first run.*
4. **On your phone**:
   - Turn off **Auto Blocker** (*Settings -> Security and privacy -> Auto Blocker*).
   - Enable **USB Debugging** and authorize your PC.
   - *Tip: `一键启动.cmd` automatically detects which SIM slot holds your `460` carrier card; you can also verify manually via `*#0011#` (`SIM1` = `-Stack 1`, `SIM2` = `-Stack 2`).*

### Step 1: Unblock `*#27663368378#` (one-time)

> Note: This is not a bootloader unlock. No root, no CSC change, Knox stays `0x0`.

Dial `*#27663368378#` in the stock Samsung Phone app first:
- **If `ServiceMode` opens** -> skip to Step 2.
- **If you get an "Invalid MMI code" error**:
  1. Dial `*#0808#` first to verify `USB Settings` opens, then exit (fallback in case DIAG mode hangs).
  2. Install the official Samsung USB Driver and download the latest **SamFw Tool** from `samfw.com` (closed-source third-party tool, not bundled here; back up important data first).
  3. Keep the phone unlocked, connect via USB, open SamFw, confirm `SAMSUNG Mobile USB Modem (COMx)` is detected, go to **`Samsung -> MTP`**, and click **only `Enable Secret code for Verizon`** (applies to US `U`/`U1` variants despite the name).
     - **Be careful**: **`Factory Reset`** is right above it, and `Change CSC` / `KG Unlock` are right below it. Do not click anything else.
  4. If the log stalls at `Waiting for DIAG...`, dial `*#0808#` -> choose **`DM + MODEM + ADB`** -> tap `OK` (not `REBOOT`). Wait for `Enabling secret code... OK` and `Disable DIAG... OK`.
  5. Close SamFw, dial `*#0808#`, and confirm USB mode is back on **`MTP + ADB`** (switch back and tap `OK` if not). Test `*#27663368378#` again (reboot once if needed).

### Step 2: DryRun first, then Apply

Keep the phone **unlocked and awake** and **do not touch the screen** while it runs (~1 minute).

**Option A: Interactive launcher (easiest)**
Double-click **`一键启动.cmd`** (Chinese interactive menu with automatic SIM stack detection):
- Choose **`3`** for a read-only DryRun probe first;
- Choose **`1`** for **5G SA + VoNR** (or **`2`** for 5G SA only), type `YES`, and let it reboot.
- Individual launchers (`01-dryrun-probe.cmd`, `02-apply-5g-sa-vonr.cmd`, `03-readonly-diag.cmd`) also remain available.

**Option B: PowerShell CLI**
```powershell
# 1. Read-only DryRun probe (taps no toggles)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\recover-5g-sa.ps1 -Stack 2 -EnableVoNR

# 2. Apply and reboot after DryRun succeeds
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\recover-5g-sa.ps1 -Stack 2 -EnableVoNR -Apply -Reboot

# 3. Redacted read-only diagnostics
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\readonly-diag.ps1
```

Flags: `-Stack 1|2` (default `2`), `-EnableVoNR`, `-Apply`, `-Reboot`, `-Adb <path>`, `-ForceModel`.

## How to verify it worked

1. Wait 20–30 seconds after reboot for the `5G` icon to appear.
2. Dial **`*#0011#`** and open your target SIM: look for **`MM5G(REGISTERED)`** and an active NR band (e.g., `NR_BAND: n78`, `NR_BW: 100 MHz`).
3. **If you enabled VoNR, test calls immediately**: place an outgoing test call (watch that `5G` stays active and audio works) and have another phone **call you** to make sure incoming calls ring cleanly.

## FAQ

### Calls fail or miss after enabling VoNR—how do I revert?

Dial `*#27663368378#` -> `UE SETTING & INFO` -> `SETTING` -> `PROTOCOL` -> `NR5G` -> `Stack Selection` (your stack) -> Back -> `NEXT PAGE` -> `NR5G VONR CONTROL`, tap **`[1] SUPPORT EPSFB`**, and reboot. This restores 4G EPS Fallback completely.

### Do I have to re-run this after reboots or updates?

- **Normal reboots / regular Android settings changes**: generally no.
- **SIM ejection, frequent eSIM toggling, network resets, or major/baseband OTA updates**: Qualcomm MCFG may rewrite defaults and drop you back to 4G. Normal SIM swaps do not re-lock `*#27663368378#`, so you only need to re-run Step 2; only some major OS/security updates may require repeating Step 1.

### Does this break official OTA updates, Knox, or eSIMs?

No. CSC stays `XAA`, no partitions are modified, bootloader stays locked (`Knox 0x0`), official OTA updates keep working, and eUICC/eSIM profiles are untouched.

### Why am I getting ~300–400 Mbps on a gigabit plan even on 5G SA?

US `XAA` modem MBNs are tuned for North American band combinations and typically lack non-US 5G-A CA combos (such as `n78+n78` or `n41+n28`), so the phone usually stays on a single NR carrier (e.g., `n78` or `n41`). Switching CSC to `GCF` breaks official OTAs and is not recommended here.

### Bug reports & privacy

When opening an issue, include your model, Android/security patch version, carrier, and redacted logs. `readonly-diag.ps1` redacts IMEI, ICCID, IMSI, EID, serial numbers, and phone numbers before writing to disk, but always review logs and mask cell location identifiers (`TAC` / `PCI` / `GUTI`) before posting publicly.

## Credits & License

Built on ideas from [byzosc/s25edge-usa](https://github.com/byzosc/s25edge-usa) and [hyh9335/galaxy-nr-tools](https://github.com/hyh9335/galaxy-nr-tools).

[MIT License](LICENSE) · [Changelog](CHANGELOG.md)
