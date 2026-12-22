[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Ubuntu 24.04 LTS (GNOME Wayland) для Lenovo Tab M11 (`TB330XU` LTE & `TB330FU` Wi-Fi)

Полный открытый порт **Ubuntu 24.04 LTS (GNOME Wayland)** — **полностью совместим и проверен на реальных планшетах обеих моделей**:
- **Lenovo Tab M11 LTE (`TB330XU`)** — ZUI 17.0.102 ROW
- **Lenovo Tab M11 Wi-Fi (`TB330FU`)** — ZUI 17.0.074 ROW

Работает на базе официального ядра Android 15 (ZUI 17) GKI `6.6.30-android15-8-gda510ce0fdcf-4k`. Для **TB330FU** предусмотрен готовый пост-инсталл скрипт патчей [`scripts/tb330fu-postinstall.sh`](scripts/tb330fu-postinstall.sh) (двойной тач Himax+Novatek, стилус 1:1, звук 4× AW883xx + микрофон, экран блокировки `gdm3`, Flathub/AppImage).

> **Никакие проприетарные файлы Lenovo, образы прошивок и бинарные `.ko` модули в репозитории не хранятся.** Всё собирается воспроизводимо из официальной стоковой прошивки `TB330XU` / `TB330FU` (ZUI 17 / Android 15) и открытых исходников.

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## Статус оборудования (проверено на реальных `TB330XU` и `TB330FU`)

| Компонент | Статус | Детали реализации |
|---|---|---|
| **Загрузка с eMMC (ROW LK + ROW DTBO)** | Работает | Ядро `6.6.30-android15-8-gda510ce0fdcf-4k`, свой `vendor_boot` (DTB-патч, `INTPOL_APPLY=0`, `LABEL=TB330XU_UBUNTU`) |
| **Дисплей (90 Гц + яркость)** | Работает | Нативный **`mediatek-drm`** (atomic KMS, 90 Гц, `UNDERFLOWS=0` с [`90-tb330-mutter.conf`](overlay/etc/environment.d/90-tb330-mutter.conf)), ШИМ-подсветка `DISP_PWM0` |
| **GPU (Mali-G52 r1)** | Работает | Аппаратное ускорение **Panfrost** (OpenGL 3.1 / GLES 3.1, Mesa 25.2.8), группа `render` |
| **CPU DVFS + Глубокий S3-сон** | Работает | A55 500–1800 МГц, A75 850–2000 МГц; настоящий глубокий сон **`mem [deep]`** через MTK SPM (`systemctl suspend` + [`10-tb330-preflight.conf`](overlay/etc/systemd/system/systemd-suspend.service.d/10-tb330-preflight.conf) + [`90-tb330-resume`](overlay/usr/lib/systemd/system-sleep/90-tb330-resume)) |
| **Магнитный чехол (Hall `SW_LID`)** | Работает | [`tb330fu-folio-lid.service`](overlay/etc/systemd/system/tb330fu-folio-lid.service) — авто-блокировка/сон при закрытии крышки и пробуждение при открытии |
| **Датчики (автоповорот / автояркость)** | Работает | Акселерометр, гироскоп и датчик освещённости (MediaTek SCP + `tb330fu_iio` + `android.hardware.sensors-service.multihal` + `tb330fu-sensor-iio-producer` → `iio-sensor-proxy`) |
| **Камеры (8 МП задняя + 5 МП фронт)** | Работает | `/dev/video-rear` (`sc820cs`) и `/dev/video-front` (`s5k4h7lyfront`) 1080p 30 fps через нативный `camerahalserver` + `tb330fu-camera-daemon` + безопасный `/proc/ged` шим [`tb330xu_ged_ge.c`](kernel-modules/ged_ge/tb330xu_ged_ge.c) + `v4l2loopback` |
| **Тачскрин** | Работает | **Novatek NT36523N** (`nvt_36523n.ko`) и **Himax HX83102J** (`himax-touchscreen`) + `tb330fu-touchd` + экранная клавиатура GNOME |
| **Стилус (Lenovo Tab Pen)** | Работает | `tb330xu-stylusd` (`uinput` прокси + `/proc/support_pen`), точное 1:1 попадание в горизонте и вертикали |
| **4G LTE-модем / SIM (`TB330XU`)** | Работает | Полный стек MT6768 CCCI + реальный `MTK_INTERNAL_SPM.ko` + `mtk-dvfsrc-start.ko` + `ccci_rpcd`/`ccci_mdinit` → `md1:4 READY`, `/dev/ttyC0`, `ccmni0..20`. Безопасный read-only `overlayfs` для `nvdata`/`protect1`/`protect2` |
| **Wi-Fi + Bluetooth** | Работает | MediaTek CONNSYS MT6768 (17 модулей + 26 firmware-файлов) |
| **Звук (4× динамика) + Микрофон** | Работает | 4× Awinic `AW883xx` (I2C3 `0x34..0x37`, chip `0x2066`) + `mtk-btcvsd.ko` + микрофон MT6358 `AIN0` (`hw:0,4`, `PGA1/2 Volume = 4` + PipeWire DSP **`+18 дБ`** [`20-tb330xu-mic-dsp.conf`](overlay/etc/pipewire/pipewire.conf.d/20-tb330xu-mic-dsp.conf)) |
| **microSD слот** | Работает | `mmc@11240000` включён в DTB (удалён `dvfsrc-vcore-supply`), авто-монтирование `/dev/mmcblk1p1` |
| **Быстрая зарядка / USB-PD** | Работает | `sc8989x_charger` + `mtk_charger_framework` + `mtk_pd_adapter` + `mtk_pd_charging` (`2.0 A / 3.48 A`, USB-PD 15 Вт), отдельный патч [`scripts/tb330-fix-charging.sh`](scripts/tb330-fix-charging.sh) |
| **Бутлого + Консоль загрузки** | Работает | Кастомный `logo.bin` (**Lenovo · Powered by Linux**) + баннер **`Linux on Tab M11`** |
| **Экран блокировки GNOME 46** | Работает | `gdm3` (`WaylandEnable=true`, `AutomaticLoginEnable=true`, `gdm` в `render,video`) — родной локскрин с экранной клавиатурой без `CONFIG_VT` |
| **Flathub / Flatpak + AppImage** | Работает | Обёртка [`scripts/bwrap-gki-wrapper.py`](scripts/bwrap-gki-wrapper.py) для GKI + `gnome-software-plugin-flatpak` + `libfuse2t64` |
| **TeOS Store (магазин приложений)** | Работает | Нативный GTK4/Libadwaita магазин для ARM64 (Flathub `--user` + FlatPark `--user` + APT, без ошибок `revokefs-fuse`): [`scripts/install-teos-store.sh`](scripts/install-teos-store.sh) |
| **Waydroid (Android + Panfrost GPU)** | Работает | Полноценный Android на стоковом GKI 6.6 **без `CONFIG_PID_NS`** (патчи `libprocessgroup_setup.so` + `vold` в overlay + `lxc.namespace.keep`): [`scripts/tb330-fix-waydroid.sh`](scripts/tb330-fix-waydroid.sh) |
| **x86-64 / Windows игры и Steam** | Работает | FEX-Emu (ARMv8.2) + Wine 10.0 (`amd64`+`i386`) + SysV IPC шим [`scripts/sysvipc_shim.c`](scripts/sysvipc_shim.c) + **нативный 64-битный Steam (`steamrt64`)**: [`scripts/tb330-fix-steam.sh`](scripts/tb330-fix-steam.sh) |
| **Кнопка поворота экрана** | Работает | 1 тап в доке GNOME (`tb330xu-rotate` через `org.gnome.Mutter.DisplayConfig`) + автоматический поворот по акселерометру |

---

## Сборка из исходников (macOS / Linux с Docker)

```bash
# 1. Клонировать этот репозиторий и донор tb330fu-ubuntu рядом
git clone https://github.com/teemofoxters/tb330xu-ubuntu.git
cd tb330xu-ubuntu
git clone https://github.com/Barley-Project/tb330fu-ubuntu.git

# 2. Скачать нужные стоковые образы (~300 MiB по HTTP Range)
python3 scripts/fetch-stock-xu.py stock_xu   # для TB330XU (LTE)
python3 scripts/fetch-stock-fu.py stock_fu   # для TB330FU (Wi-Fi)

# 3. Собрать тулчейн, BusyBox, модули ядра и vendor_boot (64 MiB)
bash scripts/run-docker-build.sh             # TB330XU (LTE) -> dist_xu/vendor_boot_tb330xu_ubuntu.img
TARGET=fu bash scripts/run-docker-build.sh   # TB330FU (Wi-Fi) -> dist_fu/vendor_boot_tb330fu_ubuntu.img

# 4. Собрать полный rootfs_tb330xu.ext4 + rootfs_tb330xu.simg (Ubuntu 24.04 GNOME)
docker run --rm --privileged --platform linux/amd64 \
    -v "$PWD:/work" tb330xu-builder bash /work/scripts/build-rootfs-tb330xu.sh
```

---

## Пошаговая установка и безопасная прошивка

> **НИКОГДА не прошивайте и не стирайте разделы:**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`.
> В них хранятся IMEI, RF-калибровки модема и загрузчик.
>
> **Требования:** разблокированный загрузчик (Bootloader Unlocked) и установленная стоковая база **ZUI 17 (Android 15)** на планшете.

### 1. Бэкап активного слота (`a` или `b`) через [`mtkclient`](https://github.com/bkerler/mtkclient)
Выключите планшет, зажмите **Vol+ + Vol-**, подключите USB (BROM) и сделайте read-only бэкап:
```bash
sudo python3 mtk.py r boot_a,vendor_boot_a,dtbo_a,vbmeta_a \
    backup_boot_a.img,backup_vendor_boot_a.img,backup_dtbo_a.img,backup_vbmeta_a.img
```

### 2. Прошивка образов Ubuntu
Через `fastboot` (или `vendor_boot_a` через `mtkclient` в BROM):
```bash
fastboot --disable-verity --disable-verification flash vbmeta_a stock_xu/vbmeta.img
fastboot flash boot_a dist_xu/boot_tb330xu.img
fastboot flash vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img
fastboot flash userdata dist_xu/rootfs_tb330xu.simg
fastboot reboot
```
*(Если `fastboot` недоступен, можно прошить `vendor_boot_a` в BROM через `sudo python3 mtk.py w vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img && sudo python3 mtk.py reset`.)*

### 3. Первый вход и доступ по USB
- Логин / пароль: **`ubuntu` / `ubuntu`**
- USB-консоль (CDC-ACM): `screen /dev/cu.usbmodem* 115200` (macOS) или `screen /dev/ttyACM0 115200` (Linux)
- USB-сеть (NCM): хост `192.168.7.1`, планшет `192.168.7.2`

---

## Дополнительные модули и настройки

### 1. LTE-модем / SIM (`md1:4 READY`)
- Убедитесь, что в разделе `misc` не залип флаг `boot-fastboot` (иначе LK грузится в Recovery-режиме и не загружает `md1img_a`):
  ```bash
  sudo dd if=/dev/block/by-name/misc of=~/misc_backup.bin bs=4096 count=1
  sudo dd if=/dev/zero of=/dev/block/by-name/misc bs=32 count=1 conv=notrunc && sync && sudo reboot
  ```
- Соберите `kernel-modules/mdstub/tb330xu_mdstub.ko` (6 заглушек для `ccci_md_all.ko`) и `kernel-modules/spmdeps/tb330xu_spmdeps.ko` (7 заглушек для `MTK_INTERNAL_SPM.ko`), скопируйте модули CCCI/SPM/DVFSRC в `/usr/lib/tb330fu/modem/` и включите `overlay/etc/systemd/system/tb330xu-modem.service`.
- `tb330xu-modem-setup.py` монтирует `system_a`/`vendor_a` из `super` **только на чтение (`ro`)**, а `nvdata`/`protect1`/`protect2`/`nvcfg` — через **`overlayfs` (`ro,noload` + `tmpfs`)**, поэтому eMMC NVRAM никогда не модифицируется.

### 2. Кастомное бутлого (`Powered by Linux`)
```bash
# Генерация на ПК из стокового logo.bin (pip install pillow)
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png

# Прошивка прямо из Ubuntu на планшете (с бэкапом стокового лого)
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

### 3. Flathub / Flatpak + AppImage (обход ограничений GKI)
```bash
sudo apt install -y flatpak gnome-software-plugin-flatpak xdg-desktop-portal-gnome libfuse2t64
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
sudo mv /usr/bin/bwrap /usr/bin/bwrap.real && sudo chmod 4755 /usr/bin/bwrap.real
sudo cp scripts/bwrap-gki-wrapper.py /usr/bin/bwrap && sudo chmod 755 /usr/bin/bwrap
```

### 4. Экран блокировки GNOME 46 (`gdm3` без `CONFIG_VT`)
```bash
sudo DEBIAN_FRONTEND=noninteractive apt install -y gdm3
sudo usermod -aG render,video gdm
printf '[daemon]\nWaylandEnable=true\nAutomaticLoginEnable=true\nAutomaticLogin=ubuntu\n' | sudo tee /etc/gdm3/custom.conf
sudo systemctl disable tb330fu-gnome.service && sudo systemctl enable gdm3.service && sudo reboot
```

### 5. Troubleshooting (если после жёсткого ребута пропали звук / Wi-Fi / батарея)
Сработали 2-минутные защитные маркеры (`*-started`). Сброс одной командой:
```bash
sudo rm -f /var/lib/tb330fu/*-started && sudo reboot
```

---

## Лицензия и благодарности

- Основано на [`Barley-Project/tb330fu-ubuntu`](https://github.com/Barley-Project/tb330fu-ubuntu) и [`NevedomaZverushka`](https://github.com/feliksyasnopolski/nevedoma-zverushka).
- Особая благодарность **[`@nullxdead`](https://github.com/nullxdead)** за тестирование на реальном железе **`TB330FU` (Wi-Fi)**.
- Лицензия: **GPL-3.0-or-later** (см. [`LICENSE`](LICENSE)).
- Сделано с помощью Gemini 4 Neon.

---

### ✨ [TeOS Mod Pack](https://github.com/teemofoxters/TeOS-TB330XU-TB330FU) 🦊
