[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Ubuntu 24.04 (GNOME Wayland) para Lenovo Tab M11 LTE (`TB330XU`)

Port de código abierto de Ubuntu 24.04 LTS (GNOME Wayland) para la tablet **Lenovo Tab M11 LTE (`TB330XU`, MediaTek Helio G88 / MT6768 / MT8786)** utilizando el kernel GKI oficial de Android 15 (ZUI 17) `6.6.30-android15-8-gda510ce0fdcf-4k`.

Basado en [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu) (versión Wi-Fi `TB330FU`) y adaptado completamente a la versión **LTE `TB330XU`** (ROW LK + ROW DTBO), con **módem 4G LTE y SIM, 4 altavoces, micrófono, lápiz Lenovo Tab Pen, GPU Panfrost, microSD, logotipo de arranque `Powered by Linux`** y consola `Linux on Tab M11`.

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## Estado del hardware (verificado en un `TB330XU` real)

| Componente | Estado | Detalles |
|---|---|---|
| **Pantalla (90 Hz + brillo)** | Funciona | `simpledrm` + `tb330fu_ovl`, control de brillo `DISP_PWM0` |
| **GPU (Mali-G52 r1)** | Funciona | Aceleración por hardware **Panfrost** (OpenGL 3.1 / GLES 3.1, Mesa 25.2.8) |
| **CPU DVFS** | Funciona | A55 500–1800 MHz, A75 850–2000 MHz + ahorro de energía con pantalla apagada (`500/850 MHz`) |
| **Pantalla táctil** | Funciona | **Novatek NT36523N** (`nvt_36523n.ko`) + `tb330fu-touchd` + teclado en pantalla GNOME |
| **Lápiz (Lenovo Tab Pen)** | Funciona | `tb330xu-stylusd` (proxy `uinput` + `/proc/support_pen`), mapeo exacto 1:1 en horizontal y vertical |
| **Módem 4G LTE / SIM** | Funciona | Pila completa MT6768 CCCI + `MTK_INTERNAL_SPM.ko` real + `mtk-dvfsrc-start.ko` + `ccci_rpcd`/`ccci_mdinit` → `md1:4 READY`, `/dev/ttyC0`, `ccmni0..20`. `overlayfs` seguro en solo lectura para `nvdata`/`protect1`/`protect2` |
| **Wi-Fi + Bluetooth** | Funciona | MediaTek CONNSYS MT6768 (17 módulos de kernel + 26 archivos de firmware) |
| **Audio (4 altavoces)** | Funciona | 4× Awinic `AW883xx` (I2C3 `0x34..0x37`, chip `0x2066`) + `mtk-btcvsd.ko` + PipeWire (`hw:0,0`) sobre SPM + CCCI reales |
| **Micrófono** | Funciona | MT6358 `AIN0` (`DCC`) → `UL1 Capture_1` (`hw:0,4`), fuente PipeWire |
| **Ranura microSD** | Funciona | `mmc@11240000` habilitado en el DTB (`dvfsrc-vcore-supply` eliminado), montaje automático |
| **Logo de arranque y consola** | Funciona | `logo.bin` personalizado (**Lenovo · Powered by Linux**) + consola **`Linux on Tab M11`** |
| **Botón de rotación** | Funciona | Acceso rápido en el dock de GNOME (`tb330xu-rotate` vía `org.gnome.Mutter.DisplayConfig`) |
| **Apps x86-64 / Windows** | Funciona | FEX-Emu (ARMv8.2) + Wine 10.0 dual-arch (`amd64` + `i386`) |
| **Cámara / Suspensión S3** | No implementado | Heredado de `tb330fu-ubuntu` (se usa reducción de frecuencia de CPU al apagar pantalla) |

---

## Contenido del repositorio

Este repositorio contiene **únicamente código fuente abierto, scripts de compilación, parches y servicios systemd** (sin binarios propietarios de Lenovo/MediaTek):

- `scripts/fetch-stock-xu.py` — descarga de particiones oficiales de TB330XU (ZUI 17) mediante HTTP Range
- `scripts/make-dtb-tb330xu.sh` — parcheo del DTB para TB330XU (habilita microSD y 4 nodos IPC del módem, elimina `dvfsrc-vcore-supply` de eMMC/SD/`/mddriver`)
- `scripts/build-vendor-boot-tb330xu.sh` — compila `vendor_boot_tb330xu_ubuntu.img` (ROW LK, `INTPOL_APPLY=0`, `LABEL=TB330XU_UBUNTU`)
- `scripts/build-rootfs-tb330xu.sh` — construye el rootfs de Ubuntu 24.04 GNOME
- `scripts/make-logo-linux.py` — genera un `logo.bin` personalizado (**`Powered by Linux`**) a partir del `logo.bin` original
- `kernel-modules/mdstub/` — `tb330xu_mdstub.ko` (6 stubs sin efecto para `ccci_md_all.ko`)
- `kernel-modules/spmdeps/` — `tb330xu_spmdeps.ko` (7 stubs de depuración/reposo para `MTK_INTERNAL_SPM.ko`)
- `overlay/` — servicios systemd, `tb330xu-modem-setup.py`, `tb330xu-stylusd`, reglas udev y configuración de audio

---

## Cómo funciona el módem LTE en Ubuntu

1. Asegúrate de que la partición `misc` no tenga un indicador `boot-fastboot` residual (de lo contrario LK arranca en modo Recovery y omite la carga de `md1img_a`).
2. El DTB mantiene habilitados `/ccifdriver@10209000`, `/cldmadriver@10014000`, `/radio_md_cfg`, `/modem_temp_share@10018000` y elimina `dvfsrc-vcore-supply` de `/mddriver`.
3. `tb330xu-modem.service` carga la cadena exacta de módulos:
   `tb330xu_mdstub` → `ccci_util_lib` → `mt6577_auxadc` → `ccci_auxadc` → `rps_perf` → `ccmni` → `ccci_md_all` → `ccci_ccif` → `ccci_cldma` → `clkbuf` → `tb330xu_spmdeps` → `mtk_dramc` → `MTK_INTERNAL_SPM` → `dvfsrc-opp-mt6768` → `mtk-dvfsrc` → `mtk-dvfsrc-start`.
4. `tb330xu-modem-setup.py` monta `system_a` y `vendor_a` de `super` en **solo lectura (`ro`)**, y monta `nvdata`/`protect1`/`protect2`/`nvcfg` mediante **`overlayfs` (`ro,noload` inferior + `tmpfs` en RAM)** para que nunca se escriba ningún byte en la NVRAM del eMMC.
5. `ccci_rpcd 0` y una copia parcheada en RAM `/run/ccci_mdinit 0` inician el módem hasta **`md1:4` (`READY`)** en ~300 ms, habilitando `/dev/ttyC0` (comandos AT) y `ccmni0..20`.

---

## Logo de arranque personalizado (`Powered by Linux`)

Generar a partir del `logo.bin` original (requiere `pip install pillow`):

```bash
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png
```

Flashear directamente desde Ubuntu en la tablet (crea primero una copia de seguridad automática):

```bash
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

---

## Advertencia de seguridad

> **NUNCA flashees ni borres:**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`.
> Estas particiones contienen tu IMEI, calibración RF y el gestor de arranque.

---

## Créditos

- [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu) — port original para la versión Wi-Fi TB330FU.
- Comunidades de [mtkclient](https://github.com/bkerler/mtkclient) y Panfrost/Mesa.
