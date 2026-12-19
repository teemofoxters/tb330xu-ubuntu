[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Ubuntu 24.04 (GNOME Wayland) for Lenovo Tab M11 LTE (`TB330XU`)

Open-source port of Ubuntu 24.04 LTS (GNOME Wayland) for the **Lenovo Tab M11 LTE (`TB330XU`, MediaTek Helio G88 / MT6768 / MT8786)** running on the stock Android 15 (ZUI 17) GKI kernel `6.6.30-android15-8-gda510ce0fdcf-4k`.

Based on [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu) (Wi-Fi `TB330FU`) and adapted for the **LTE `TB330XU`** (ROW LK + ROW DTBO) with working **4G LTE modem & SIM, quad speakers, built-in microphone, Lenovo Tab Pen stylus, Panfrost GPU, microSD, custom `Powered by Linux` boot logo**, and `Linux on Tab M11` boot console.

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## Hardware Status (Verified on Real `TB330XU`)

| Component | Status | Details |
|---|---|---|
| **Display (90 Hz + backlight)** | Working | `simpledrm` + `tb330fu_ovl`, `DISP_PWM0` brightness control |
| **GPU (Mali-G52 r1)** | Working | Hardware-accelerated **Panfrost** (OpenGL 3.1 / GLES 3.1, Mesa 25.2.8) |
| **CPU DVFS** | Working | A55 500–1800 MHz, A75 850–2000 MHz + screen-off power saving (`500/850 MHz`) |
| **Touchscreen** | Working | **Novatek NT36523N** (`nvt_36523n.ko`) + `tb330fu-touchd` + GNOME OSK |
| **Stylus (Lenovo Tab Pen)** | Working | `tb330xu-stylusd` (`uinput` proxy + `/proc/support_pen`), accurate 1:1 mapping in landscape & portrait |
| **4G LTE Modem / SIM** | Working | Full MT6768 CCCI stack + real `MTK_INTERNAL_SPM.ko` + `mtk-dvfsrc-start.ko` + `ccci_rpcd`/`ccci_mdinit` → `md1:4 READY`, `/dev/ttyC0`, `ccmni0..20`. Safe read-only `overlayfs` for `nvdata`/`protect1`/`protect2` |
| **Wi-Fi + Bluetooth** | Working | MediaTek CONNSYS MT6768 (17 kernel modules + 26 firmware files) |
| **Audio (Quad Speakers)** | Working | 4× Awinic `AW883xx` (I2C3 `0x34..0x37`, chip `0x2066`) + `mtk-btcvsd.ko` + PipeWire (`hw:0,0`) on top of real SPM + CCCI |
| **Microphone** | Working | MT6358 `AIN0` (`DCC`) → `UL1 Capture_1` (`hw:0,4`), PipeWire Source |
| **microSD Slot** | Working | `mmc@11240000` enabled in DTB (`dvfsrc-vcore-supply` removed), auto-mounts |
| **Boot Logo & Console** | Working | Custom `logo.bin` (**Lenovo · Powered by Linux**) + **`Linux on Tab M11`** boot console banner |
| **Screen Rotation Button** | Working | 1-tap GNOME Dock toggle (`tb330xu-rotate` via `org.gnome.Mutter.DisplayConfig`) |
| **x86-64 / Windows Apps** | Working | FEX-Emu (ARMv8.2) + dual-arch Wine 10.0 (`amd64` + `i386`) |
| **Camera / Deep Suspend** | Not implemented | Inherited from `tb330fu-ubuntu` (uses screen-off CPU throttling instead of S3) |

---

## Repository Contents

This repository contains **only open-source code, build scripts, patches, and systemd units** (no proprietary Lenovo/MediaTek binaries):

- `scripts/fetch-stock-xu.py` — HTTP Range extractor for stock TB330XU ZUI 17 firmware partitions
- `scripts/make-dtb-tb330xu.sh` — TB330XU DTB patcher (enables microSD + 4 modem IPC nodes, strips `dvfsrc-vcore-supply` from eMMC/SD/`/mddriver`)
- `scripts/build-vendor-boot-tb330xu.sh` — builds `vendor_boot_tb330xu_ubuntu.img` (ROW LK, `INTPOL_APPLY=0`, `LABEL=TB330XU_UBUNTU`, `Linux on Tab M11` console)
- `scripts/build-rootfs-tb330xu.sh` — builds Ubuntu 24.04 GNOME rootfs
- `scripts/make-logo-linux.py` — builds custom `Powered by Linux` `logo.bin` from stock `logo.bin`
- `kernel-modules/mdstub/` — `tb330xu_mdstub.ko` (6 no-op stubs for `ccci_md_all.ko`)
- `kernel-modules/spmdeps/` — `tb330xu_spmdeps.ko` (7 debug/idle stubs for `MTK_INTERNAL_SPM.ko`)
- `overlay/` — systemd services, `tb330xu-modem-setup.py`, `tb330xu-stylusd`, udev rules, audio config

---

## How LTE / SIM Bring-up Works on Ubuntu

1. Ensure the `misc` partition has no stale `boot-fastboot` BCB (otherwise LK boots into Recovery mode and skips loading `md1img_a`).
2. DTB keeps `/ccifdriver@10209000`, `/cldmadriver@10014000`, `/radio_md_cfg`, `/modem_temp_share@10018000` enabled and removes `dvfsrc-vcore-supply` from `/mddriver`.
3. `tb330xu-modem.service` loads the exact module chain:
   `tb330xu_mdstub` → `ccci_util_lib` → `mt6577_auxadc` → `ccci_auxadc` → `rps_perf` → `ccmni` → `ccci_md_all` → `ccci_ccif` → `ccci_cldma` → `clkbuf` → `tb330xu_spmdeps` → `mtk_dramc` → `MTK_INTERNAL_SPM` → `dvfsrc-opp-mt6768` → `mtk-dvfsrc` → `mtk-dvfsrc-start`.
4. `tb330xu-modem-setup.py` mounts untouched Android `system_a` and `vendor_a` from `super` **read-only**, and mounts `nvdata`/`protect1`/`protect2`/`nvcfg` with a **read-only `overlayfs` (`ro,noload` lower + `tmpfs` upper)** so zero bytes are ever written to eMMC NVRAM.
5. `ccci_rpcd 0` and a RAM-patched `/run/ccci_mdinit 0` (bypassing Android `check_nvram_ready` property wait) boot MD1 to **`md1:4` (`READY`)** in ~300 ms, exposing `/dev/ttyC0` (AT commands) and `ccmni0..20`.

---

## Custom Boot Logo (`Powered by Linux`)

Generate from your stock `logo.bin` (requires `pip install pillow`):

```bash
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png
```

Flash directly from Ubuntu on the tablet (automatically backs up stock logo first):

```bash
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

---

## Safety Warning

> **NEVER flash or erase:**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`.
> These partitions contain your IMEI, RF calibration data, and bootloader.

---

## Credits

- [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu) — original Wi-Fi TB330FU port.
- [mtkclient](https://github.com/bkerler/mtkclient) and Panfrost/Mesa communities.
