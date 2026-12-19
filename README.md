[Русский](README.md) | [English](README.en.md) | [中文](README.zh.md) | [Español](README.es.md)

# Ubuntu 24.04 (GNOME Wayland) для Lenovo Tab M11 LTE (`TB330XU`)

Полный открытый порт Ubuntu 24.04 LTS (GNOME Wayland) на планшет **Lenovo Tab M11 LTE (`TB330XU`, MediaTek Helio G88 / MT6768 / MT8786)** на базе Android 15 (ZUI 17) GKI-ядра `6.6.30-android15-8-gda510ce0fdcf-4k`.

Основан на [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu) (Wi-Fi версия `TB330FU`) и полностью адаптирован под **LTE-версию `TB330XU`** (ROW LK + ROW DTBO) с работающим **LTE-модемом (SIM), 4 динамиками, микрофоном, стилусом Lenovo Tab Pen, Panfrost GPU, microSD, кастомным бутлого `Powered by Linux`** и консолью загрузки `Linux on Tab M11`.

![Lenovo Powered by Linux Boot Logo](assets/logo_powered_by_linux_preview.png)

---

## Статус оборудования (проверено на реальном `TB330XU`)

| Компонент | Статус | Детали реализации |
|---|---|---|
| **Дисплей (90 Гц + яркость)** | Работает | `simpledrm` + `tb330fu_ovl`, ШИМ-подсветка `DISP_PWM0` |
| **GPU (Mali-G52 r1)** | Работает | Аппаратное ускорение **Panfrost** (OpenGL 3.1 / GLES 3.1, Mesa 25.2.8), группа `render` |
| **CPU DVFS** | Работает | A55 500–1800 МГц, A75 850–2000 МГц + энергосбережение при выключенном экране (`500/850 МГц`) |
| **Тачскрин** | Работает | **Novatek NT36523N** (`nvt_36523n.ko`) + `tb330fu-touchd` + экранная клавиатура GNOME |
| **Стилус (Lenovo Tab Pen)** | Работает | `tb330xu-stylusd` (`uinput` прокси + `/proc/support_pen`), точное 1:1 попадание в горизонте и вертикали |
| **LTE / SIM (4G модем)** | Работает | Полный стек MT6768 CCCI + реальный `MTK_INTERNAL_SPM.ko` + `mtk-dvfsrc-start.ko` + `ccci_rpcd` / `ccci_mdinit` → `md1:4 READY`, `/dev/ttyC0`, `ccmni0..20`. Безопасный read-only `overlayfs` для `nvdata`/`protect1`/`protect2` |
| **Wi-Fi + Bluetooth** | Работает | MediaTek CONNSYS MT6768 (17 модулей + 26 firmware-файлов) |
| **Звук (4× динамика)** | Работает | 4× Awinic `AW883xx` (I2C3 `0x34..0x37`, chip `0x2066`) + `mtk-btcvsd.ko` + PipeWire (`hw:0,0`), работает поверх реального SPM + CCCI |
| **Микрофон** | Работает | MT6358 `AIN0` (`DCC`) → `UL1 Capture_1` (`hw:0,4`), PipeWire Source |
| **microSD слот** | Работает | `mmc@11240000` включён в DTB (удалён `dvfsrc-vcore-supply`), авто-монтирование |
| **Бутлого + консоль** | Работает | Кастомный `logo.bin` (**Lenovo · Powered by Linux**) + баннер консоли **`Linux on Tab M11`** |
| **Кнопка поворота экрана** | Работает | Иконка в доке GNOME (`tb330xu-rotate` через `org.gnome.Mutter.DisplayConfig`) |
| **x86-64 / Windows игры** | Работает | FEX-Emu (ARMv8.2) + классический dual-arch Wine 10.0 (`amd64` + `i386`) |
| **Камера / Глубокий сон** | Не реализовано | Унаследовано от `tb330fu-ubuntu` (вместо S3 используется экранный power-save) |

---

## Что содержится в репозитории

Репозиторий содержит **только открытые исходники, патчи, скрипты сборки и сервисы** (никаких проприетарных бинарников Lenovo/MediaTek):

- `scripts/fetch-stock-xu.py` — скачивание нужных разделов из официальной прошивки TB330XU (ZUI 17) через HTTP Range
- `scripts/make-dtb-tb330xu.sh` — патчинг DTB под TB330XU (включены microSD и 4 узла модема, убран `dvfsrc-vcore-supply` у eMMC/SD/`/mddriver`)
- `scripts/build-vendor-boot-tb330xu.sh` — сборка `vendor_boot_tb330xu_ubuntu.img` (ROW LK, `INTPOL_APPLY=0`, `LABEL=TB330XU_UBUNTU`, консоль `Linux on Tab M11`)
- `scripts/build-rootfs-tb330xu.sh` — сборка Ubuntu 24.04 GNOME rootfs
- `scripts/make-logo-linux.py` — генератор кастомного `logo.bin` (`Powered by Android` → **`Powered by Linux`**) из стокового `logo.bin`
- `kernel-modules/mdstub/` — `tb330xu_mdstub.ko` (6 заглушек для `ccci_md_all.ko`)
- `kernel-modules/spmdeps/` — `tb330xu_spmdeps.ko` (7 debug/idle-заглушек для `MTK_INTERNAL_SPM.ko`)
- `overlay/` — systemd-сервисы и скрипты для планшета (`tb330xu-modem.service`, `tb330xu-modem-setup.py`, `tb330xu-stylusd`, правила udev, аудио)

---

## Как работает LTE-модем на Ubuntu (MT6768)

1. В разделе `misc` не должно быть зависшего флага `boot-fastboot` (иначе загрузчик LK стартует в Recovery-режиме и пропускает загрузку `md1img_a`).
2. В DTB узлы `/ccifdriver@10209000`, `/cldmadriver@10014000`, `/radio_md_cfg`, `/modem_temp_share@10018000` включены, а у `/mddriver` удалён `dvfsrc-vcore-supply`.
3. `tb330xu-modem.service` загружает цепочку:
   `tb330xu_mdstub` → `ccci_util_lib` → `mt6577_auxadc` → `ccci_auxadc` → `rps_perf` → `ccmni` → `ccci_md_all` → `ccci_ccif` → `ccci_cldma` → `clkbuf` → `tb330xu_spmdeps` → `mtk_dramc` → `MTK_INTERNAL_SPM` → `dvfsrc-opp-mt6768` → `mtk-dvfsrc` → `mtk-dvfsrc-start`.
4. `tb330xu-modem-setup.py` монтирует оригинальные Android `system_a` и `vendor_a` из `super` **только на чтение (`ro`)**, а разделы `nvdata`, `protect1`, `protect2`, `nvcfg` — через безопасный **`overlayfs` (`ro,noload` + `tmpfs` в RAM)**, чтобы на eMMC не записывалось ни байта.
5. Запускаются `ccci_rpcd 0` и пропатченный в RAM `/run/ccci_mdinit 0` (обход ожидания Android-проперти `check_nvram_ready`). Модем выходит в **`md1:4` (`READY`)** за ~300 мс и открывает AT-порт `/dev/ttyC0` + сетевые интерфейсы `ccmni0..20`.

---

## Кастомное бутлого (`Powered by Linux`)

Генерация из стокового `logo.bin` (требуется `pip install pillow`):

```bash
python3 scripts/make-logo-linux.py stock_xu/logo.bin dist_xu/logo_tb330xu_linux.bin --preview preview.png
```

Прошивка прямо из Ubuntu на планшете (с автоматическим бэкапом стокового лого):

```bash
P=$(ls /dev/block/by-name/logo /dev/block/by-name/logo_a 2>/dev/null | head -n 1)
sudo dd if="$P" of=/home/ubuntu/logo_stock_backup.bin bs=1M count=8
sudo dd if=logo_tb330xu_linux.bin of="$P" bs=1M conv=fsync && sync && sudo reboot
```

---

## Важное предупреждение по безопасности

> **НИКОГДА не прошивайте и не стирайте разделы:**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`.
> В них хранятся IMEI, RF-калибровки модема и ключи устройства.

---

## Благодарности

- [Barley-Project/tb330fu-ubuntu](https://github.com/Barley-Project/tb330fu-ubuntu) — оригинальный порт для Wi-Fi версии TB330FU.
- Сообществу [mtkclient](https://github.com/bkerler/mtkclient) и Panfrost/Mesa.
