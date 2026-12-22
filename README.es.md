[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Ubuntu 24.04 LTS (GNOME Wayland) para Lenovo Tab M11 (`TB330XU` LTE y `TB330FU` Wi-Fi)

Port de código abierto de **Ubuntu 24.04 LTS (GNOME Wayland)** — **totalmente compatible y verificado en hardware real para ambos modelos**:
- **Lenovo Tab M11 LTE (`TB330XU`)** — ZUI 17.0.102 ROW
- **Lenovo Tab M11 Wi-Fi (`TB330FU`)** — ZUI 17.0.074 ROW

Basado en el kernel GKI oficial de Android 15 (ZUI 17) `6.6.30-android15-8-gda510ce0fdcf-4k`. Incluye el script de parches post-instalación [`scripts/tb330fu-postinstall.sh`](scripts/tb330fu-postinstall.sh) para **TB330FU** (pantalla táctil dual Himax+Novatek, lápiz 1:1, 4 altavoces AW883xx + micrófono, pantalla de bloqueo `gdm3`, Flathub/AppImage).

> **Este repositorio no almacena archivos propietarios de Lenovo, imágenes de firmware ni módulos `.ko` binarios.** Todo se compila de forma reproducible a partir del firmware oficial `TB330XU` / `TB330FU` (ZUI 17 / Android 15) y código abierto.

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## Estado del hardware (verificado en `TB330XU` y `TB330FU` reales)

| Componente | Estado | Detalles |
|---|---|---|
| **Arranque desde eMMC (ROW LK + DTBO)** | Funciona | Kernel `6.6.30-android15-8-gda510ce0fdcf-4k`, `vendor_boot` personalizado (`INTPOL_APPLY=0`, `LABEL=TB330XU_UBUNTU`) |
| **Pantalla (90 Hz + brillo)** | Funciona | **`mediatek-drm`** nativo (KMS atómico, 90 Hz, `UNDERFLOWS=0` con [`90-tb330-mutter.conf`](overlay/etc/environment.d/90-tb330-mutter.conf)), control de brillo `DISP_PWM0` |
| **GPU (Mali-G52 r1)** | Funciona | Aceleración por hardware **Panfrost** (OpenGL 3.1 / GLES 3.1, Mesa 25.2.8), grupo `render` |
| **CPU DVFS + Suspensión S3 profunda** | Funciona | A55 500–1800 MHz, A75 850–2000 MHz; suspensión real **`mem [deep]`** vía MTK SPM (`systemctl suspend` + [`10-tb330-preflight.conf`](overlay/etc/systemd/system/systemd-suspend.service.d/10-tb330-preflight.conf) + [`90-tb330-resume`](overlay/usr/lib/systemd/system-sleep/90-tb330-resume)) |
| **Funda magnética (Hall `SW_LID`)** | Funciona | [`tb330fu-folio-lid.service`](overlay/etc/systemd/system/tb330fu-folio-lid.service) — suspensión/bloqueo automático al cerrar y despertar al abrir |
| **Sensores (autorrotación / brillo auto)** | Funciona | Acelerómetro, giroscopio y sensor de luz ambiental (MediaTek SCP + `tb330fu_iio` + `android.hardware.sensors-service.multihal` + `tb330fu-sensor-iio-producer` → `iio-sensor-proxy`) |
| **Cámaras (8MP trasera + 5MP frontal)** | Funciona | `/dev/video-rear` (`sc820cs`) y `/dev/video-front` (`s5k4h7lyfront`) 1080p 30 fps vía `camerahalserver` nativo + `tb330fu-camera-daemon` + shim seguro `/proc/ged` [`tb330xu_ged_ge.c`](kernel-modules/ged_ge/tb330xu_ged_ge.c) + `v4l2loopback` |
| **Pantalla táctil** | Funciona | **Novatek NT36523N** (`nvt_36523n.ko`) y **Himax HX83102J** (`himax-touchscreen`) + `tb330fu-touchd` + teclado en pantalla GNOME |
| **Lápiz (Lenovo Tab Pen)** | Funciona | `tb330xu-stylusd` (proxy `uinput` + `/proc/support_pen`), mapeo exacto 1:1 en horizontal y vertical |
| **Módem 4G LTE / SIM (`TB330XU`)** | Funciona | Pila completa MT6768 CCCI + `MTK_INTERNAL_SPM.ko` real + `mtk-dvfsrc-start.ko` + `ccci_rpcd`/`ccci_mdinit` → `md1:4 READY`, `/dev/ttyC0`, `ccmni0..20`. `overlayfs` en solo lectura para `nvdata`/`protect1`/`protect2` |
| **Wi-Fi + Bluetooth** | Funciona | MediaTek CONNSYS MT6768 (17 módulos de kernel + 26 archivos de firmware) |
| **Audio (4 altavoces) + Micrófono** | Funciona | 4× Awinic `AW883xx` (I2C3 `0x34..0x37`, chip `0x2066`) + `mtk-btcvsd.ko` + micrófono MT6358 `AIN0` (`hw:0,4`, `PGA1/2 Volume = 4` + DSP PipeWire **`+18 dB`** [`20-tb330xu-mic-dsp.conf`](overlay/etc/pipewire/pipewire.conf.d/20-tb330xu-mic-dsp.conf)) |
| **Ranura microSD** | Funciona | `mmc@11240000` habilitado en DTB (`dvfsrc-vcore-supply` eliminado), montaje automático `/dev/mmcblk1p1` |
| **Carga rápida / USB-PD** | Funciona | `sc8989x_charger` + `mtk_charger_framework` + `mtk_pd_adapter` + `mtk_pd_charging` (`2.0 A / 3.48 A`, USB-PD 15W), parche independiente [`scripts/tb330-fix-charging.sh`](scripts/tb330-fix-charging.sh) |
| **Logo de arranque y consola** | Funciona | `logo.bin` personalizado (**Lenovo · Powered by Linux**) + consola **`Linux on Tab M11`** |
| **Pantalla de bloqueo GNOME 46** | Funciona | `gdm3` (`WaylandEnable=true`, `AutomaticLoginEnable=true`, `gdm` en `render,video`) — bloqueo nativo con teclado táctil sin `CONFIG_VT` |
| **Flathub / Flatpak + AppImage** | Funciona | Adaptador GKI [`scripts/bwrap-gki-wrapper.py`](scripts/bwrap-gki-wrapper.py) + `gnome-software-plugin-flatpak` + `libfuse2t64` |
| **TeOS Store (tienda de apps)** | Funciona | Tienda nativa GTK4/Libadwaita para ARM64 (Flathub `--user` + FlatPark `--user` + APT, sin errores `revokefs-fuse`): [`scripts/install-teos-store.sh`](scripts/install-teos-store.sh) |
| **Waydroid (Android + Panfrost GPU)** | Funciona | Android completo sobre GKI 6.6 **sin `CONFIG_PID_NS`** (parches overlay `libprocessgroup_setup.so` + `vold` + `lxc.namespace.keep`): [`scripts/tb330-fix-waydroid.sh`](scripts/tb330-fix-waydroid.sh) |
| **Apps x86-64 / Windows y Steam** | Funciona | FEX-Emu (ARMv8.2) + Wine 10.0 (`amd64`+`i386`) + shim SysV IPC [`scripts/sysvipc_shim.c`](scripts/sysvipc_shim.c) + **Steam nativo de 64 bits (`steamrt64`)**: [`scripts/tb330-fix-steam.sh`](scripts/tb330-fix-steam.sh) |
| **Botón de rotación** | Funciona | Acceso rápido en el dock de GNOME (`tb330xu-rotate`) + rotación automática por acelerómetro |

---

## Compilación desde el código fuente (macOS / Linux con Docker)

```bash
# 1. Clonar este repositorio y el repositorio base tb330fu-ubuntu
git clone https://github.com/teemofoxters/tb330xu-ubuntu.git
cd tb330xu-ubuntu
git clone https://github.com/Barley-Project/tb330fu-ubuntu.git

# 2. Descargar las particiones oficiales necesarias (~300 MiB por HTTP Range)
python3 scripts/fetch-stock-xu.py stock_xu   # para TB330XU (LTE)
python3 scripts/fetch-stock-fu.py stock_fu   # para TB330FU (Wi-Fi)

# 3. Compilar toolchain, BusyBox, módulos de kernel y vendor_boot (64 MiB)
bash scripts/run-docker-build.sh             # TB330XU (LTE) -> dist_xu/vendor_boot_tb330xu_ubuntu.img
TARGET=fu bash scripts/run-docker-build.sh   # TB330FU (Wi-Fi) -> dist_fu/vendor_boot_tb330fu_ubuntu.img

# 4. Construir rootfs_tb330xu.ext4 + rootfs_tb330xu.simg (Ubuntu 24.04 GNOME)
docker run --rm --privileged --platform linux/amd64 \
    -v "$PWD:/work" tb330xu-builder bash /work/scripts/build-rootfs-tb330xu.sh
```

---

## Instalación paso a paso y flasheo seguro

> **NUNCA flashees ni borres:**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`.
> Contienen tu IMEI, calibración RF y gestor de arranque.
>
> **Requisitos:** Bootloader desbloqueado y firmware base **ZUI 17 (Android 15)** en la tablet.

### 1. Copia de seguridad del slot activo (`a` o `b`) con [`mtkclient`](https://github.com/bkerler/mtkclient)
Apaga la tablet, mantén pulsados **Vol+ y Vol-**, conecta el USB (modo BROM) y haz una copia de solo lectura:
```bash
sudo python3 mtk.py r boot_a,vendor_boot_a,dtbo_a,vbmeta_a \
    backup_boot_a.img,backup_vendor_boot_a.img,backup_dtbo_a.img,backup_vbmeta_a.img
```

### 2. Flashear las imágenes de Ubuntu
Mediante `fastboot` (o `vendor_boot_a` mediante `mtkclient` en BROM):
```bash
fastboot --disable-verity --disable-verification flash vbmeta_a stock_xu/vbmeta.img
fastboot flash boot_a dist_xu/boot_tb330xu.img
fastboot flash vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img
fastboot flash userdata dist_xu/rootfs_tb330xu.simg
fastboot reboot
```
*(Si `fastboot` no está disponible, flashea `vendor_boot_a` en BROM con `sudo python3 mtk.py w vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img && sudo python3 mtk.py reset`.)*

### 3. Primer acceso y consola USB
- Usuario / contraseña por defecto: **`ubuntu` / `ubuntu`**
- Consola serie USB (CDC-ACM): `screen /dev/cu.usbmodem* 115200` (macOS) o `screen /dev/ttyACM0 115200` (Linux)
- Red USB (NCM): host `192.168.7.1`, tablet `192.168.7.2`

---

## Configuración posterior

### 1. Módem 4G LTE / SIM (`md1:4 READY`)
- Asegúrate de que la partición `misc` no tenga un indicador `boot-fastboot` residual (de lo contrario LK arranca en Recovery y omite `md1img_a`):
  ```bash
  sudo dd if=/dev/block/by-name/misc of=~/misc_backup.bin bs=4096 count=1
  sudo dd if=/dev/zero of=/dev/block/by-name/misc bs=32 count=1 conv=notrunc && sync && sudo reboot
  ```
- Compila `kernel-modules/mdstub/tb330xu_mdstub.ko` y `kernel-modules/spmdeps/tb330xu_spmdeps.ko`, copia los módulos CCCI/SPM/DVFSRC a `/usr/lib/tb330fu/modem/` y habilita `tb330xu-modem.service`.
- `tb330xu-modem-setup.py` monta `system_a`/`vendor_a` de `super` en **solo lectura**, y `nvdata`/`protect1`/`protect2`/`nvcfg` mediante **`overlayfs` (`ro,noload` + `tmpfs`)**, protegiendo la NVRAM del eMMC.

### 2. Logo de arranque personalizado (`Powered by Linux`)
```bash
# Generar en PC desde el logo.bin original (pip install pillow)
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png

# Flashear directamente desde Ubuntu en la tablet (hace copia de seguridad automática)
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

### 3. Flathub / Flatpak + AppImage (compatibilidad GKI)
```bash
sudo apt install -y flatpak gnome-software-plugin-flatpak xdg-desktop-portal-gnome libfuse2t64
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
sudo mv /usr/bin/bwrap /usr/bin/bwrap.real && sudo chmod 4755 /usr/bin/bwrap.real
sudo cp scripts/bwrap-gki-wrapper.py /usr/bin/bwrap && sudo chmod 755 /usr/bin/bwrap
```

### 4. Pantalla de bloqueo nativa GNOME 46 (`gdm3` sin `CONFIG_VT`)
```bash
sudo DEBIAN_FRONTEND=noninteractive apt install -y gdm3
sudo usermod -aG render,video gdm
printf '[daemon]\nWaylandEnable=true\nAutomaticLoginEnable=true\nAutomaticLogin=ubuntu\n' | sudo tee /etc/gdm3/custom.conf
sudo systemctl disable tb330fu-gnome.service && sudo systemctl enable gdm3.service && sudo reboot
```

### 5. Solución de problemas (sin sonido / Wi-Fi / batería tras reinicio brusco)
Se activaron los marcadores de protección de 2 minutos (`*-started`). Límpialos con:
```bash
sudo rm -f /var/lib/tb330fu/*-started && sudo reboot
```

---

## Licencia y créditos

- Basado en [`Barley-Project/tb330fu-ubuntu`](https://github.com/Barley-Project/tb330fu-ubuntu) y [`NevedomaZverushka`](https://github.com/feliksyasnopolski/nevedoma-zverushka).
- Agradecimiento especial a **[`@nullxdead`](https://github.com/nullxdead)** por las pruebas en hardware real **`TB330FU` (Wi-Fi)**.
- Licencia: **GPL-3.0-or-later** (ver [`LICENSE`](LICENSE)).
- Realizado con Gemini 4 Neon.

---

### ✨ [TeOS Mod Pack](https://github.com/teemofoxters/TeOS-TB330XU-TB330FU) 🦊
