[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Lenovo Tab M11 LTE (`TB330XU`) 的 Ubuntu 24.04 (GNOME Wayland) 移植项目

面向 **Lenovo Tab M11 LTE (`TB330XU`, MediaTek Helio G88 / MT6768 / MT8786)** 的开源 Ubuntu 24.04 LTS (GNOME Wayland) 移植版，基于官方 Android 15 (ZUI 17) GKI 内核 `6.6.30-android15-8-gda510ce0fdcf-4k`。

本项目基于 [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu)（Wi-Fi 版 `TB330FU`）深度适配 **LTE 版 `TB330XU`**（ROW LK + ROW DTBO），已实现 **4G LTE 基带与 SIM 卡、四扬声器、内置麦克风、Lenovo Tab Pen 手写笔、Panfrost GPU 硬件加速、microSD 卡槽、自定义 `Powered by Linux` 开机画面** 以及 `Linux on Tab M11` 启动控制台。

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## 硬件支持状态（已在真机 `TB330XU` 验证）

| 硬件模块 | 状态 | 实现细节 |
|---|---|---|
| **屏幕（90 Hz + 亮度调节）** | 正常 | `simpledrm` + `tb330fu_ovl`，`DISP_PWM0` 背光控制 |
| **GPU（Mali-G52 r1）** | 正常 | **Panfrost** 硬件加速（OpenGL 3.1 / GLES 3.1，Mesa 25.2.8） |
| **CPU 调频（DVFS）** | 正常 | A55 500–1800 MHz，A75 850–2000 MHz + 息屏降频省电（`500/850 MHz`） |
| **触控屏** | 正常 | **Novatek NT36523N**（`nvt_36523n.ko`）+ `tb330fu-touchd` + GNOME 屏幕键盘 |
| **手写笔（Lenovo Tab Pen）** | 正常 | `tb330xu-stylusd`（`uinput` 代理 + `/proc/support_pen`），横竖屏均精准 1:1 映射 |
| **4G LTE 基带 / SIM 卡** | 正常 | 完整 MT6768 CCCI 驱动栈 + 真实 `MTK_INTERNAL_SPM.ko` + `mtk-dvfsrc-start.ko` + `ccci_rpcd`/`ccci_mdinit` → `md1:4 READY`，`/dev/ttyC0`，`ccmni0..20`。`nvdata`/`protect1`/`protect2` 采用只读 `overlayfs` 保护 |
| **Wi-Fi + 蓝牙** | 正常 | MediaTek CONNSYS MT6768（17 个内核模块 + 26 个固件文件） |
| **音频（四扬声器）** | 正常 | 4× Awinic `AW883xx`（I2C3 `0x34..0x37`，芯片 `0x2066`）+ `mtk-btcvsd.ko` + PipeWire（`hw:0,0`），与真实 SPM/CCCI 共存 |
| **麦克风** | 正常 | MT6358 `AIN0`（`DCC`）→ `UL1 Capture_1`（`hw:0,4`），PipeWire 输入源 |
| **microSD 卡槽** | 正常 | 在 DTB 中启用 `mmc@11240000`（移除 `dvfsrc-vcore-supply`），支持自动挂载 |
| **开机画面与启动控制台** | 正常 | 自定义 `logo.bin`（**Lenovo · Powered by Linux**）+ **`Linux on Tab M11`** 控制台横幅 |
| **一键旋转屏幕** | 正常 | GNOME Dock 旋转按钮（`tb330xu-rotate`，调用 `org.gnome.Mutter.DisplayConfig`） |
| **x86-64 / Windows 应用** | 正常 | FEX-Emu (ARMv8.2) + 双架构 Wine 10.0（`amd64` + `i386`） |
| **摄像头 / 深度休眠** | 未实现 | 继承自 `tb330fu-ubuntu`（当前使用息屏 CPU 限频替代 S3） |

---

## 仓库内容

本仓库**仅包含开源代码、构建脚本、补丁和 systemd 服务**（不包含任何 Lenovo/MediaTek 专有二进制文件）：

- `scripts/fetch-stock-xu.py` — 通过 HTTP Range 从官方 TB330XU ZUI 17 固件中提取所需分区
- `scripts/make-dtb-tb330xu.sh` — TB330XU 设备树补丁（启用 microSD 与 4 个基带 IPC 节点，移除 eMMC/SD/`/mddriver` 的 `dvfsrc-vcore-supply`）
- `scripts/build-vendor-boot-tb330xu.sh` — 构建 `vendor_boot_tb330xu_ubuntu.img`（ROW LK，`INTPOL_APPLY=0`，`LABEL=TB330XU_UBUNTU`）
- `scripts/build-rootfs-tb330xu.sh` — 构建 Ubuntu 24.04 GNOME 根文件系统
- `scripts/make-logo-linux.py` — 基于官方 `logo.bin` 生成自定义 **`Powered by Linux`** 开机画面
- `kernel-modules/mdstub/` — `tb330xu_mdstub.ko`（为 `ccci_md_all.ko` 提供 6 个空桩符号）
- `kernel-modules/spmdeps/` — `tb330xu_spmdeps.ko`（为 `MTK_INTERNAL_SPM.ko` 提供 7 个调试/空闲空桩符号）
- `overlay/` — systemd 服务、`tb330xu-modem-setup.py`、`tb330xu-stylusd`、udev 规则与音频配置

---

## Ubuntu 下 LTE 基带启动原理

1. 确保 `misc` 分区没有残留 `boot-fastboot` 标志（否则 LK 会进入 Recovery 模式并跳过加载 `md1img_a`）。
2. DTB 保持 `/ccifdriver@10209000`、`/cldmadriver@10014000`、`/radio_md_cfg`、`/modem_temp_share@10018000` 启用，并移除 `/mddriver` 的 `dvfsrc-vcore-supply`。
3. `tb330xu-modem.service` 按顺序加载模块：
   `tb330xu_mdstub` → `ccci_util_lib` → `mt6577_auxadc` → `ccci_auxadc` → `rps_perf` → `ccmni` → `ccci_md_all` → `ccci_ccif` → `ccci_cldma` → `clkbuf` → `tb330xu_spmdeps` → `mtk_dramc` → `MTK_INTERNAL_SPM` → `dvfsrc-opp-mt6768` → `mtk-dvfsrc` → `mtk-dvfsrc-start`。
4. `tb330xu-modem-setup.py` 以**只读方式**挂载 `super` 中未改动的 Android `system_a` 与 `vendor_a`，并通过 **只读 `overlayfs`（底层 `ro,noload` + 内存 `tmpfs` 上层）** 挂载 `nvdata`/`protect1`/`protect2`/`nvcfg`，保证绝不向 eMMC NVRAM 写入任何字节。
5. 启动 `ccci_rpcd 0` 与内存补丁版 `/run/ccci_mdinit 0`（跳过 Android 属性等待 `check_nvram_ready`），基带约 300 毫秒进入 **`md1:4` (`READY`)**，开放 `/dev/ttyC0` 与 `ccmni0..20`。

---

## 自定义开机画面（`Powered by Linux`）

从官方 `logo.bin` 生成（需安装 `pip install pillow`）：

```bash
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png
```

在平板 Ubuntu 中直接刷入（会先自动备份官方 logo）：

```bash
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

---

## 安全警告

> **切勿刷写或擦除以下分区：**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`。
> 这些分区包含设备 IMEI、射频校准数据和引导程序。

---

## 致谢

- [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu) — Wi-Fi 版 TB330FU 原版移植项目。
- [mtkclient](https://github.com/bkerler/mtkclient) 与 Panfrost/Mesa 社区。
