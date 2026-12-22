[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Lenovo Tab M11（`TB330XU` LTE 与 `TB330FU` Wi-Fi）的 Ubuntu 24.04 LTS (GNOME Wayland) 移植项目

面向 **Lenovo Tab M11** 的开源 **Ubuntu 24.04 LTS (GNOME Wayland)** 移植版 — **已完全兼容并在两款真机上完整验证**：
- **Lenovo Tab M11 LTE (`TB330XU`)** — ZUI 17.0.102 ROW
- **Lenovo Tab M11 Wi-Fi (`TB330FU`)** — ZUI 17.0.074 ROW

基于官方 Android 15 (ZUI 17) GKI 内核 `6.6.30-android15-8-gda510ce0fdcf-4k`，并为 **TB330FU** 提供一键补丁脚本 [`scripts/tb330fu-postinstall.sh`](scripts/tb330fu-postinstall.sh)（Himax+Novatek 双触控支持、1:1 手写笔、四扬声器 + 麦克风、`gdm3` 原生锁屏、Flathub/AppImage）。

> **本仓库不包含任何 Lenovo 专有固件镜像或厂商二进制 `.ko` 模块。** 所有文件均可从官方 `TB330XU` / `TB330FU` ZUI 17（Android 15）固件与开源代码可复现构建。

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## 硬件支持状态（真机 `TB330XU` 与 `TB330FU` 实测）

| 硬件模块 | 状态 | 实现细节 |
|---|---|---|
| **eMMC 启动（ROW LK + ROW DTBO）** | 正常 | 内核 `6.6.30-android15-8-gda510ce0fdcf-4k`，自定义 `vendor_boot`（`INTPOL_APPLY=0`，`LABEL=TB330XU_UBUNTU`） |
| **屏幕（90 Hz + 亮度调节）** | 正常 | 原生 **`mediatek-drm`**（atomic KMS，90 Hz，`UNDERFLOWS=0`，配合 [`90-tb330-mutter.conf`](overlay/etc/environment.d/90-tb330-mutter.conf)），`DISP_PWM0` 背光控制 |
| **GPU（Mali-G52 r1）** | 正常 | **Panfrost** 硬件加速（OpenGL 3.1 / GLES 3.1，Mesa 25.2.8），`render` 用户组 |
| **CPU 调频 + S3 深度休眠** | 正常 | A55 500–1800 MHz，A75 850–2000 MHz；通过 MTK SPM 实现真正的 **`mem [deep]`** S3 深度休眠与唤醒（`systemctl suspend` + [`10-tb330-preflight.conf`](overlay/etc/systemd/system/systemd-suspend.service.d/10-tb330-preflight.conf) + [`90-tb330-resume`](overlay/usr/lib/systemd/system-sleep/90-tb330-resume)） |
| **磁吸保护壳霍尔传感器 (`SW_LID`)** | 正常 | [`tb330fu-folio-lid.service`](overlay/etc/systemd/system/tb330fu-folio-lid.service) — 合盖自动休眠锁屏，开盖唤醒 |
| **硬件传感器（自动旋转 / 自动亮度）** | 正常 | 加速度计、陀螺仪与环境光传感器（MediaTek SCP + `tb330fu_iio` + `android.hardware.sensors-service.multihal` + `tb330fu-sensor-iio-producer` → `iio-sensor-proxy`） |
| **前后摄像头（后置 8MP + 前置 5MP）** | 正常 | `/dev/video-rear` (`sc820cs`) 与 `/dev/video-front` (`s5k4h7lyfront`) 1080p 30 fps，基于原生 `camerahalserver` + `tb330fu-camera-daemon` + 安全 `/proc/ged` 兼容模块 [`tb330xu_ged_ge.c`](kernel-modules/ged_ge/tb330xu_ged_ge.c) + `v4l2loopback` |
| **触控屏** | 正常 | **Novatek NT36523N**（`nvt_36523n.ko`）与 **Himax HX83102J**（`himax-touchscreen`）+ `tb330fu-touchd` + GNOME 屏幕键盘 |
| **手写笔（Lenovo Tab Pen）** | 正常 | `tb330xu-stylusd`（`uinput` 代理 + `/proc/support_pen`），横竖屏均精准 1:1 映射 |
| **4G LTE 基带 / SIM 卡 (`TB330XU`)** | 正常 | 完整 MT6768 CCCI 栈 + 真实 `MTK_INTERNAL_SPM.ko` + `mtk-dvfsrc-start.ko` + `ccci_rpcd`/`ccci_mdinit` → `md1:4 READY`，`/dev/ttyC0`，`ccmni0..20`。`nvdata`/`protect1`/`protect2` 采用只读 `overlayfs` 保护 |
| **Wi-Fi + 蓝牙** | 正常 | MediaTek CONNSYS MT6768（17 个内核模块 + 26 个固件文件） |
| **四扬声器 + 麦克风** | 正常 | 4× Awinic `AW883xx`（I2C3 `0x34..0x37`，芯片 `0x2066`）+ `mtk-btcvsd.ko` + MT6358 `AIN0` 麦克风（`hw:0,4`，`PGA1/2 Volume = 4` + PipeWire **`+18 dB`** DSP [`20-tb330xu-mic-dsp.conf`](overlay/etc/pipewire/pipewire.conf.d/20-tb330xu-mic-dsp.conf)） |
| **microSD 卡槽** | 正常 | 在 DTB 中启用 `mmc@11240000`（移除 `dvfsrc-vcore-supply`），自动挂载 `/dev/mmcblk1p1` |
| **快充 / USB-PD** | 正常 | `sc8989x_charger` + `mtk_charger_framework` + `mtk_pd_adapter` + `mtk_pd_charging`（`2.0 A / 3.48 A`，15W USB-PD），独立补丁 [`scripts/tb330-fix-charging.sh`](scripts/tb330-fix-charging.sh) |
| **开机画面与启动控制台** | 正常 | 自定义 `logo.bin`（**Lenovo · Powered by Linux**）+ **`Linux on Tab M11`** 控制台横幅 |
| **GNOME 46 锁屏界面** | 正常 | `gdm3`（`WaylandEnable=true`，`AutomaticLoginEnable=true`，`gdm` 加入 `render,video`）—— 无需 `CONFIG_VT` 的原生锁屏与触控键盘 |
| **Flathub / Flatpak + AppImage** | 正常 | GKI 兼容包装器 [`scripts/bwrap-gki-wrapper.py`](scripts/bwrap-gki-wrapper.py) + `gnome-software-plugin-flatpak` + `libfuse2t64` |
| **TeOS Store（应用商店）** | 正常 | 原生 GTK4/Libadwaita ARM64 应用商店（Flathub `--user` + FlatPark `--user` + APT，避开 `revokefs-fuse` 错误）：[`scripts/install-teos-store.sh`](scripts/install-teos-store.sh) |
| **Waydroid（Android + Panfrost GPU）** | 正常 | 在原生 GKI 6.6 上**无需 `CONFIG_PID_NS`** 运行完整 Android（`libprocessgroup_setup.so` + `vold` overlay 补丁 + `lxc.namespace.keep`）：[`scripts/tb330-fix-waydroid.sh`](scripts/tb330-fix-waydroid.sh) |
| **x86-64 / Windows 应用与 Steam** | 正常 | FEX-Emu (ARMv8.2) + Wine 10.0（`amd64`+`i386`）+ SysV IPC 兼容层 [`scripts/sysvipc_shim.c`](scripts/sysvipc_shim.c) + **原生 64 位 Steam (`steamrt64`)**：[`scripts/tb330-fix-steam.sh`](scripts/tb330-fix-steam.sh) |
| **一键旋转屏幕** | 正常 | GNOME Dock 旋转按钮（`tb330xu-rotate`）+ 加速度计自动旋转 |

---

## 从源码构建（macOS / Linux + Docker）

```bash
# 1. 克隆本仓库及上游 tb330fu-ubuntu 仓库
git clone https://github.com/teemofoxters/tb330xu-ubuntu.git
cd tb330xu-ubuntu
git clone https://github.com/Barley-Project/tb330fu-ubuntu.git

# 2. 通过 HTTP Range 提取所需官方分区（约 300 MiB）
python3 scripts/fetch-stock-xu.py stock_xu   # TB330XU (LTE)
python3 scripts/fetch-stock-fu.py stock_fu   # TB330FU (Wi-Fi)

# 3. 构建工具链、BusyBox、内核模块及 vendor_boot (64 MiB)
bash scripts/run-docker-build.sh             # TB330XU (LTE) -> dist_xu/vendor_boot_tb330xu_ubuntu.img
TARGET=fu bash scripts/run-docker-build.sh   # TB330FU (Wi-Fi) -> dist_fu/vendor_boot_tb330fu_ubuntu.img

# 4. 构建完整 rootfs_tb330xu.ext4 + rootfs_tb330xu.simg (Ubuntu 24.04 GNOME)
docker run --rm --privileged --platform linux/amd64 \
    -v "$PWD:/work" tb330xu-builder bash /work/scripts/build-rootfs-tb330xu.sh
```

---

## 分步安装与安全刷机指南

> **切勿刷写或擦除以下分区：**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`。
> 这些分区包含 IMEI、射频校准数据和引导程序。
>
> **前置要求：** 已解锁 Bootloader，且平板底包为官方 **ZUI 17 (Android 15)**。

### 1. 使用 [`mtkclient`](https://github.com/bkerler/mtkclient) 备份当前槽位（`a` 或 `b`）
关机后按住 **音量+ 与 音量-** 连接 USB 进入 BROM 模式并只读备份：
```bash
sudo python3 mtk.py r boot_a,vendor_boot_a,dtbo_a,vbmeta_a \
    backup_boot_a.img,backup_vendor_boot_a.img,backup_dtbo_a.img,backup_vbmeta_a.img
```

### 2. 刷入 Ubuntu 镜像
通过 `fastboot` 刷入（或在 BROM 下使用 `mtkclient` 刷入 `vendor_boot_a`）：
```bash
fastboot --disable-verity --disable-verification flash vbmeta_a stock_xu/vbmeta.img
fastboot flash boot_a dist_xu/boot_tb330xu.img
fastboot flash vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img
fastboot flash userdata dist_xu/rootfs_tb330xu.simg
fastboot reboot
```
*（若无法进入 `fastboot`，可在 BROM 模式下执行 `sudo python3 mtk.py w vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img && sudo python3 mtk.py reset`。）*

### 3. 首次登录与 USB 连接
- 默认账号 / 密码：**`ubuntu` / `ubuntu`**
- USB 串口终端（CDC-ACM）：`screen /dev/cu.usbmodem* 115200`（macOS）或 `screen /dev/ttyACM0 115200`（Linux）
- USB 网络（NCM）：主机 `192.168.7.1`，平板 `192.168.7.2`

---

## 进阶功能配置

### 1. 4G LTE 基带 / SIM（`md1:4 READY`）
- 确保 `misc` 分区没有残留 `boot-fastboot` 标志（否则 LK 进入 Recovery 模式并跳过加载 `md1img_a`）：
  ```bash
  sudo dd if=/dev/block/by-name/misc of=~/misc_backup.bin bs=4096 count=1
  sudo dd if=/dev/zero of=/dev/block/by-name/misc bs=32 count=1 conv=notrunc && sync && sudo reboot
  ```
- 编译 `kernel-modules/mdstub/tb330xu_mdstub.ko` 与 `kernel-modules/spmdeps/tb330xu_spmdeps.ko`，将 CCCI/SPM/DVFSRC 模块放入 `/usr/lib/tb330fu/modem/` 并启用 `tb330xu-modem.service`。
- `tb330xu-modem-setup.py` 以**只读**挂载 `super` 中的 `system_a`/`vendor_a`，并以 **`overlayfs`（`ro,noload` + 内存 `tmpfs`）** 挂载 `nvdata`/`protect1`/`protect2`/`nvcfg`，绝不改写 eMMC NVRAM。

### 2. 自定义开机画面（`Powered by Linux`）
```bash
# 在电脑端从官方 logo.bin 生成（需 pip install pillow）
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png

# 在平板 Ubuntu 中直接刷入（自动备份官方 logo）
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

### 3. Flathub / Flatpak + AppImage（GKI 适配）
```bash
sudo apt install -y flatpak gnome-software-plugin-flatpak xdg-desktop-portal-gnome libfuse2t64
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
sudo mv /usr/bin/bwrap /usr/bin/bwrap.real && sudo chmod 4755 /usr/bin/bwrap.real
sudo cp scripts/bwrap-gki-wrapper.py /usr/bin/bwrap && sudo chmod 755 /usr/bin/bwrap
```

### 4. 原生 GNOME 46 锁屏（无 `CONFIG_VT` 的 `gdm3`）
```bash
sudo DEBIAN_FRONTEND=noninteractive apt install -y gdm3
sudo usermod -aG render,video gdm
printf '[daemon]\nWaylandEnable=true\nAutomaticLoginEnable=true\nAutomaticLogin=ubuntu\n' | sudo tee /etc/gdm3/custom.conf
sudo systemctl disable tb330fu-gnome.service && sudo systemctl enable gdm3.service && sudo reboot
```

### 5. 故障排查（异常重启后声音 / Wi-Fi / 电量图标消失）
触发了 2 分钟崩溃保护标记（`*-started`），清除后重启即可：
```bash
sudo rm -f /var/lib/tb330fu/*-started && sudo reboot
```

---

## 许可证与致谢

- 基于 [`Barley-Project/tb330fu-ubuntu`](https://github.com/Barley-Project/tb330fu-ubuntu) 与 [`NevedomaZverushka`](https://github.com/feliksyasnopolski/nevedoma-zverushka)。
- 特别感谢 **[`@nullxdead`](https://github.com/nullxdead)** 在 **`TB330FU`（Wi-Fi）** 真机上完成测试验证。
- 许可证：**GPL-3.0-or-later**（详见 [`LICENSE`](LICENSE)）。
- 借助 Gemini 4 Neon 完成。

---

### ✨ [TeOS Mod Pack](https://github.com/teemofoxters/TeOS-TB330XU-TB330FU) 🦊
