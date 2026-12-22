[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Ubuntu 24.04 LTS (GNOME Wayland) for Lenovo Tab M11 (`TB330XU` LTE & `TB330FU` Wi-Fi)

Open-source **Ubuntu 24.04 LTS (GNOME Wayland)** port — **fully compatible and verified live on real hardware for both models**:
- **Lenovo Tab M11 LTE (`TB330XU`)** — ZUI 17.0.102 ROW
- **Lenovo Tab M11 Wi-Fi (`TB330FU`)** — ZUI 17.0.074 ROW

Runs on the stock Android 15 (ZUI 17) GKI kernel `6.6.30-android15-8-gda510ce0fdcf-4k`. Includes a 1-command post-install patch script [`scripts/tb330fu-postinstall.sh`](scripts/tb330fu-postinstall.sh) for **TB330FU** (Himax+Novatek dual touch, 1:1 stylus, quad AW883xx speakers + mic, `gdm3` lock screen, Flathub/AppImage).

> **No proprietary Lenovo firmware images or vendor `.ko` binaries are stored in this repository.** Everything is built reproducibly from the official `TB330XU` / `TB330FU` ZUI 17 (Android 15) stock firmware and open-source code.

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## Hardware Status (Verified on Real `TB330XU` & `TB330FU`)

| Component | Status | Details |
|---|---|---|
| **eMMC Boot (ROW LK + ROW DTBO)** | Working | Kernel `6.6.30-android15-8-gda510ce0fdcf-4k`, custom `vendor_boot` (`INTPOL_APPLY=0`, `LABEL=TB330XU_UBUNTU`) |
| **Display (90 Hz + Backlight)** | Working | Native **`mediatek-drm`** (atomic KMS, 90 Hz, `UNDERFLOWS=0` via [`90-tb330-mutter.conf`](overlay/etc/environment.d/90-tb330-mutter.conf)), `DISP_PWM0` brightness control |
| **GPU (Mali-G52 r1)** | Working | Hardware-accelerated **Panfrost** (OpenGL 3.1 / GLES 3.1, Mesa 25.2.8), `render` group |
| **CPU DVFS + Deep S3 Suspend** | Working | A55 500–1800 MHz, A75 850–2000 MHz; real **`mem [deep]`** S3 suspend & resume via MTK SPM (`systemctl suspend` + [`10-tb330-preflight.conf`](overlay/etc/systemd/system/systemd-suspend.service.d/10-tb330-preflight.conf) + [`90-tb330-resume`](overlay/usr/lib/systemd/system-sleep/90-tb330-resume)) |
| **Magnetic Folio Cover (`SW_LID`)** | Working | [`tb330fu-folio-lid.service`](overlay/etc/systemd/system/tb330fu-folio-lid.service) — automatic sleep/lock on lid close and wake on open |
| **Hardware Sensors (Auto-Rotate / ALS)** | Working | Accelerometer, gyroscope, and ambient light sensor (MediaTek SCP + `tb330fu_iio` + `android.hardware.sensors-service.multihal` + `tb330fu-sensor-iio-producer` → `iio-sensor-proxy`) |
| **Cameras (8MP Rear + 5MP Front)** | Working | `/dev/video-rear` (`sc820cs`) & `/dev/video-front` (`s5k4h7lyfront`) 1080p 30 fps via native `camerahalserver` + `tb330fu-camera-daemon` + safe `/proc/ged` shim [`tb330xu_ged_ge.c`](kernel-modules/ged_ge/tb330xu_ged_ge.c) + `v4l2loopback` |
| **Touchscreen** | Working | **Novatek NT36523N** (`nvt_36523n.ko`) & **Himax HX83102J** (`himax-touchscreen`) + `tb330fu-touchd` + GNOME OSK |
| **Stylus (Lenovo Tab Pen)** | Working | `tb330xu-stylusd` (`uinput` proxy + `/proc/support_pen`), accurate 1:1 mapping in landscape & portrait |
| **4G LTE Modem / SIM (`TB330XU`)** | Working | Full MT6768 CCCI stack + real `MTK_INTERNAL_SPM.ko` + `mtk-dvfsrc-start.ko` + `ccci_rpcd`/`ccci_mdinit` → `md1:4 READY`, `/dev/ttyC0`, `ccmni0..20`. Safe read-only `overlayfs` for `nvdata`/`protect1`/`protect2` |
| **Wi-Fi + Bluetooth** | Working | MediaTek CONNSYS MT6768 (17 kernel modules + 26 firmware files) |
| **Audio (Quad Speakers) + Mic** | Working | 4× Awinic `AW883xx` (I2C3 `0x34..0x37`, chip `0x2066`) + `mtk-btcvsd.ko` + MT6358 `AIN0` mic (`hw:0,4`, `PGA1/2 Volume = 4` + PipeWire **`+18 dB`** DSP [`20-tb330xu-mic-dsp.conf`](overlay/etc/pipewire/pipewire.conf.d/20-tb330xu-mic-dsp.conf)) |
| **microSD Slot** | Working | `mmc@11240000` enabled in DTB (`dvfsrc-vcore-supply` removed), auto-mounts `/dev/mmcblk1p1` |
| **Fast Charging / USB-PD** | Working | `sc8989x_charger` + `mtk_charger_framework` + `mtk_pd_adapter` + `mtk_pd_charging` (`2.0 A / 3.48 A`, 15W USB-PD), standalone patch [`scripts/tb330-fix-charging.sh`](scripts/tb330-fix-charging.sh) |
| **Boot Logo & Boot Console** | Working | Custom `logo.bin` (**Lenovo · Powered by Linux**) + **`Linux on Tab M11`** boot console banner |
| **GNOME 46 Lock Screen** | Working | `gdm3` (`WaylandEnable=true`, `AutomaticLoginEnable=true`, `gdm` in `render,video`) — native lock screen + touch OSK without `CONFIG_VT` |
| **Flathub / Flatpak + AppImage** | Working | GKI [`scripts/bwrap-gki-wrapper.py`](scripts/bwrap-gki-wrapper.py) + `gnome-software-plugin-flatpak` + `libfuse2t64` |
| **TeOS Store (App Store)** | Working | Native GTK4/Libadwaita ARM64 app store (Flathub `--user` + FlatPark `--user` + APT, no `revokefs-fuse` errors): [`scripts/install-teos-store.sh`](scripts/install-teos-store.sh) |
| **Waydroid (Android + Panfrost GPU)** | Working | Full Android on stock GKI 6.6 **without `CONFIG_PID_NS`** (`libprocessgroup_setup.so` + `vold` overlay patches + `lxc.namespace.keep`): [`scripts/tb330-fix-waydroid.sh`](scripts/tb330-fix-waydroid.sh) |
| **x86-64 / Windows Apps & Steam** | Working | FEX-Emu (ARMv8.2) + Wine 10.0 (`amd64`+`i386`) + SysV IPC shim [`scripts/sysvipc_shim.c`](scripts/sysvipc_shim.c) + **native 64-bit Steam (`steamrt64`)**: [`scripts/tb330-fix-steam.sh`](scripts/tb330-fix-steam.sh) |
| **Screen Rotation Button** | Working | 1-tap GNOME Dock toggle (`tb330xu-rotate` via `org.gnome.Mutter.DisplayConfig`) + automatic rotation via accelerometer |

---

## Building from Source (macOS / Linux with Docker)

```bash
# 1. Clone this repo and the upstream tb330fu-ubuntu repo side by side
git clone https://github.com/teemofoxters/tb330xu-ubuntu.git
cd tb330xu-ubuntu
git clone https://github.com/Barley-Project/tb330fu-ubuntu.git

# 2. Fetch required stock images (~300 MiB via HTTP Range)
python3 scripts/fetch-stock-xu.py stock_xu   # for TB330XU (LTE)
python3 scripts/fetch-stock-fu.py stock_fu   # for TB330FU (Wi-Fi)

# 3. Build toolchain, BusyBox, kernel modules, and vendor_boot (64 MiB)
bash scripts/run-docker-build.sh             # TB330XU (LTE) -> dist_xu/vendor_boot_tb330xu_ubuntu.img
TARGET=fu bash scripts/run-docker-build.sh   # TB330FU (Wi-Fi) -> dist_fu/vendor_boot_tb330fu_ubuntu.img

# 4. Build full rootfs_tb330xu.ext4 + rootfs_tb330xu.simg (Ubuntu 24.04 GNOME)
docker run --rm --privileged --platform linux/amd64 \
    -v "$PWD:/work" tb330xu-builder bash /work/scripts/build-rootfs-tb330xu.sh
```

---

## Step-by-Step Installation & Safe Flashing

> **NEVER flash or erase:**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`.
> These partitions hold your IMEI, RF calibration data, and bootloader.
>
> **Requirements:** Unlocked bootloader and stock **ZUI 17 (Android 15)** base firmware on the tablet.

### 1. Back up active slot (`a` or `b`) with [`mtkclient`](https://github.com/bkerler/mtkclient)
Power off the tablet, hold **Vol+ + Vol-**, connect USB (BROM mode), and make a read-only backup:
```bash
sudo python3 mtk.py r boot_a,vendor_boot_a,dtbo_a,vbmeta_a \
    backup_boot_a.img,backup_vendor_boot_a.img,backup_dtbo_a.img,backup_vbmeta_a.img
```

### 2. Flash Ubuntu images
Via `fastboot` (or flash `vendor_boot_a` via `mtkclient` in BROM):
```bash
fastboot --disable-verity --disable-verification flash vbmeta_a stock_xu/vbmeta.img
fastboot flash boot_a dist_xu/boot_tb330xu.img
fastboot flash vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img
fastboot flash userdata dist_xu/rootfs_tb330xu.simg
fastboot reboot
```
*(If `fastboot` is unreachable, flash `vendor_boot_a` in BROM with `sudo python3 mtk.py w vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img && sudo python3 mtk.py reset`.)*

### 3. First login & USB access
- Default credentials: **`ubuntu` / `ubuntu`**
- USB serial console (CDC-ACM): `screen /dev/cu.usbmodem* 115200` (macOS) or `screen /dev/ttyACM0 115200` (Linux)
- USB network (NCM): host `192.168.7.1`, tablet `192.168.7.2`

---

## Post-Install Features

### 1. 4G LTE Modem / SIM (`md1:4 READY`)
- Ensure no stale `boot-fastboot` BCB is stuck in `misc` (otherwise LK boots in Recovery mode and skips loading `md1img_a`):
  ```bash
  sudo dd if=/dev/block/by-name/misc of=~/misc_backup.bin bs=4096 count=1
  sudo dd if=/dev/zero of=/dev/block/by-name/misc bs=32 count=1 conv=notrunc && sync && sudo reboot
  ```
- Build `kernel-modules/mdstub/tb330xu_mdstub.ko` and `kernel-modules/spmdeps/tb330xu_spmdeps.ko`, place the CCCI/SPM/DVFSRC modules in `/usr/lib/tb330fu/modem/`, and enable `overlay/etc/systemd/system/tb330xu-modem.service`.
- `tb330xu-modem-setup.py` mounts `system_a`/`vendor_a` from `super` **read-only**, and mounts `nvdata`/`protect1`/`protect2`/`nvcfg` via **`overlayfs` (`ro,noload` + `tmpfs`)** so zero bytes are ever written to eMMC NVRAM.

### 2. Custom Boot Logo (`Powered by Linux`)
```bash
# Generate on PC from stock logo.bin (pip install pillow)
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png

# Flash directly from Ubuntu on the tablet (auto-backs up stock logo)
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

### 3. Flathub / Flatpak + AppImage (GKI Compatibility)
```bash
sudo apt install -y flatpak gnome-software-plugin-flatpak xdg-desktop-portal-gnome libfuse2t64
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
sudo mv /usr/bin/bwrap /usr/bin/bwrap.real && sudo chmod 4755 /usr/bin/bwrap.real
sudo cp scripts/bwrap-gki-wrapper.py /usr/bin/bwrap && sudo chmod 755 /usr/bin/bwrap
```

### 4. Native GNOME 46 Lock Screen (`gdm3` without `CONFIG_VT`)
```bash
sudo DEBIAN_FRONTEND=noninteractive apt install -y gdm3
sudo usermod -aG render,video gdm
printf '[daemon]\nWaylandEnable=true\nAutomaticLoginEnable=true\nAutomaticLogin=ubuntu\n' | sudo tee /etc/gdm3/custom.conf
sudo systemctl disable tb330fu-gnome.service && sudo systemctl enable gdm3.service && sudo reboot
```

### 5. Troubleshooting (Missing audio / Wi-Fi / battery after an abrupt reboot)
The 2-minute crash-guard markers (`*-started`) tripped. Clear them with:
```bash
sudo rm -f /var/lib/tb330fu/*-started && sudo reboot
```

---

## License & Credits

- Based on [`Barley-Project/tb330fu-ubuntu`](https://github.com/Barley-Project/tb330fu-ubuntu) and [`NevedomaZverushka`](https://github.com/feliksyasnopolski/nevedoma-zverushka).
- Special thanks to **[`@nullxdead`](https://github.com/nullxdead)** for real-hardware testing on **`TB330FU` (Wi-Fi)**.
- License: **GPL-3.0-or-later** (see [`LICENSE`](LICENSE)).
- Built with Gemini 4 Neon.

---

### ✨ [TeOS Mod Pack](https://github.com/teemofoxters/TeOS-TB330XU-TB330FU) 🦊
