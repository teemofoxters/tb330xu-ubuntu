# tb330xu-ubuntu

Native **Ubuntu 24.04 LTS (GNOME Wayland)** port for the **Lenovo Tab M11 LTE (`TB330XU`, MediaTek MT6768 / Helio G85)**, ported from [`Barley-Project/tb330fu-ubuntu`](https://github.com/Barley-Project/tb330fu-ubuntu) (Wi-Fi `TB330FU`) and **verified live on real `TB330XU` hardware**.

> **Никакие проприетарные файлы Lenovo, образы прошивок и бинарные `.ko` модули в репозитории не хранятся.** Всё собирается воспроизводимо из официальной стоковой прошивки TB330XU (ZUI 17 / Android 15) и открытых исходников.

---

## Что работает на TB330XU (проверено на реальном планшете)

| Подсистема | Статус | Детали |
|---|---|---|
| **Загрузка с eMMC (ROW LK + ROW DTBO)** | Работает | Ядро `6.6.30-android15-8-gda510ce0fdcf-4k`, свой `vendor_boot` (DTB-патч, `INTPOL_APPLY=0`, `stage1.sh`, `TB330XU_UBUNTU`) |
| **Дисплей + Яркость** | Работает | `simpledrm` + `tb330fu_ovl` (альбомная ориентация `RIGHT_UP`, 90 Hz, регулировка яркости `DISP_PWM0`) |
| **GPU (Mali-G52 r1)** | Работает | Аппаратный **Panfrost** (`OpenGL 3.1 / OpenGL ES 3.1`, Mesa 25.2.8) — после фикса группы `render` для пользователя `ubuntu` |
| **Тачскрин (Novatek NT36523N)** | Работает | Драйвер `nvt_36523n.ko` (`NVTCapacitiveTouchScreen`) + `tb330fu-touchd` + экранная клавиатура GNOME |
| **Стилус (Lenovo Tab Pen)** | Работает | `lenovo-stylus` + `tb330xu-stylus-fix` (`EVIOCSABS` resolution `81` ед./мм → `148x237mm`, `/proc/support_pen`) |
| **Wi-Fi / Bluetooth** | Работает | MT6768 CONNSYS (MT6631 A-die), прошивки из `vendor.img`, модули из `vendor_dlkm.img` + `system_dlkm.img`, чтение NVRAM из `nvdata` (RO) |
| **CPU DVFS** | Работает | A55 / A75 до **2.0 GHz** (`tb330fu-cpufreq`) |
| **Батарея, microSD, кнопки, USB-NCM / Serial** | Работает | Заряд батареи, microSD (`mmc@11240000` `/dev/mmcblk1p1`), кнопки питания/громкости (`mtk-pmic-keys`, `mtk-kpd`), USB-сеть `192.168.7.2` + консоль `/dev/cu.usbmodem*` (`ttyGS0`) |
| **LTE-модем** | Отключён намеренно | Узлы CCCI/IPC (`ccifdriver`, `cldmadriver`, `ccci-scp`, `radio_md_cfg`, `modem_temp_share`) отключены в DTB, чтобы не мешать загрузке. Разделы `md1img_a/b`, `nvram`, `nvdata`, `protect1`, `protect2` **не затрагиваются**. |
| **Звук (4× AW883xx) + Микрофон (MT6358)** | **Работает!** | `mt6768-mt6358` + 4× `aw883xx` (I2C3 `0x34..0x37`, chip `0x2066`), расширенный `tb330fu_spmstub.ko` (+2 модемные заглушки), `mtk-btcvsd.ko` до `mt6768-mt6358.ko`, ALSA `DL1 → I2S1` (`hw:0,0`) + микрофон `AIN0 → UL1` (`hw:0,4`), PipeWire Sink + Source |
| **Режим ожидания (псевдо-сон)** | **Работает** | Кнопка питания гасит экран/подсветку (`bl_power=4`) и блокирует тач; демон `tb330xu-powersave` автоматически сбрасывает CPU до **500 / 850 MHz** и возвращает **1.8 / 2.0 GHz** при пробуждении (полноценный S3 deep sleep без `MTK_INTERNAL_SPM` не поддерживается) |
| **Камера** | Не реализовано | На MT6768 требуется закрытый Android Camera HAL3 + ISP/CCU стек (можно использовать внешнюю USB-вебкамеру по OTG). |

---

## Откуда что бралось (Источники)

1. **Репозиторий-донор (ядро, модули, stage1, rootfs overlay):**
   - [`Barley-Project/tb330fu-ubuntu`](https://github.com/Barley-Project/tb330fu-ubuntu) (GPL-3.0-or-later / GPL-2.0) — база для Wi-Fi версии TB330FU.
   - [`feliksyasnopolski/nevedoma-zverushka`](https://github.com/feliksyasnopolski/nevedoma-zverushka) — `init.c`, `tb330fu-devd`, концепция `stage1`.
2. **Официальная стоковая прошивка TB330XU (Android 15 / ZUI 17):**
   - `TB330XU_ROW_OPEN_USER_V5_V_ZUI_17.0.102_ST_250416.zip` на зеркале `mirrors.lolinet.com/firmware/lenowow/2023/Tab_M11_2024/TB330XU/`.
   - Скрипт [`scripts/fetch-stock-xu.py`](scripts/fetch-stock-xu.py) вытягивает по HTTP Range только нужные образы (`boot.img`, `boot-debug.img`, `vendor_boot-debug.img`, `dtbo.img`, `vendor.img`, `vendor_dlkm.img`, `system_dlkm.img`, `vbmeta.img`) — ~300 MiB вместо 6 GiB.
3. **Стоковая прошивка TB330FU (для прямого diff DTB/DTBO):**
   - `TB330FU_ROW_OPEN_USER_V5_V_ZUI_17.0.074_ST_250417.zip` (ROW074).
   - Полные diff лежат в [`diffs/diff_dtbo_fu_vs_xu.patch`](diffs/diff_dtbo_fu_vs_xu.patch) и [`diffs/dtb_tb330xu_changes.diff`](diffs/dtb_tb330xu_changes.diff).

---

## Ключевые отличия TB330XU от TB330FU и что пришлось починить для запуска

Подробный технический разбор находится в [`docs/PORTING_REPORT.md`](docs/PORTING_REPORT.md). Кратко — главные находки при портировании и реальном запуске:

1. **Ядро и базовый DTB идентичны:**
   - GKI debug-ядро `6.6.30-android15-8-gda510ce0fdcf-4k` на TB330XU имеет **15 505 / 15 505 идентичных символов и CRC** с TB330FU ROW074.
   - Базовый DTB в `vendor_boot-debug.img` **побайтово совпадает** (`sha256: e52da954...`).
2. **Все аппаратные отличия TB330XU vs TB330FU — всего 4 места в DTBO:**
   - `pmic_clock_buffer_ctrl` / `mt6358_clkbuf` (на XU стандартный MT6768 clkbuf с RF XO вместо `mt8786-clkbuf` на FU);
   - `tboard_thermistor2` (включён на XU);
   - `&swtp` на **GPIO 23** (RF/SAR детектор антенны на XU);
   - `gpio_init_default` — из 174 пинов отличается **только GPIO 23**.
3. **ROW LK вместо CN LK:**
   - В отличие от TB330FU у автора донора (CN LK + CN DTBO), наш TB330XU работает на родном **ROW LK + ROW DTBO**.
   - Убраны CN-заглушки `/mt6370_pmu_dts` и `/panel@0` в [`scripts/make-dtb-tb330xu.sh`](scripts/make-dtb-tb330xu.sh) (чистое наложение со стоковым `dtbo.img` проверено через `fdtoverlay`).
   - В `stage1.sh` выставлено `INTPOL_APPLY=0` (ROW LK сам настраивает полярность прерываний; 0 штормов IRQ).
   - В DTB отключены модемные узлы CCCI/IPC (`ccifdriver`, `cldmadriver`, `ccci-scp`, `radio_md_cfg`, `modem_temp_share`).
4. **Жёстко зашитая метка в `stage1.sh:394`:**
   - В апстриме `stage1.sh` проверял `[ "$ROOT_SELECTOR" = LABEL=TB330FU_KDE ]`, что сразу сбрасывало поиск `LABEL=TB330XU_UBUNTU` на 2-й секунде. Исправлено патчем в [`scripts/build-vendor-boot-tb330xu.sh`](scripts/build-vendor-boot-tb330xu.sh).
5. **Тачскрин Novatek NT36523N (`nvt_36523n.ko`):**
   - В `tb330fu-ubuntu` грузился только Himax (`himax_mmi.ko`). На нашем TB330XU стоит BOE-панель **Novatek NT36523N**.
   - Добавлена загрузка `nvt_36523n.ko` в `modules.load.extra` (`loadsim.py`: 54/54 OK), а `tb330fu-touchd` и `90-tb330fu-touch.rules` переключены на `NVTCapacitiveTouchScreen`.
6. **Стилус Lenovo Tab Pen (`lenovo-stylus`):**
   - Драйвер `nvt_36523n.ko` регистрирует отдельное устройство `lenovo-stylus` (`ABS_X=0..12000`, `ABS_Y=0..19200`), но оставляет `resolution=0`, из-за чего `libinput` отбрасывает его (`missing tablet capabilities: resolution`).
   - Добавлен сервис [`overlay/usr/local/sbin/tb330xu-stylus-fix`](overlay/usr/local/sbin/tb330xu-stylus-fix) + [`tb330xu-stylus-fix.service`](overlay/etc/systemd/system/tb330xu-stylus-fix.service) (выставляет `resolution=81` через `EVIOCSABS` → `148x237mm` и пишет `1` в `/proc/support_pen`) и udev-правило [`91-lenovo-stylus.rules`](overlay/etc/udev/rules.d/91-lenovo-stylus.rules).
7. **Критический фикс аппаратного GPU (Panfrost):**
   - В апстримном `build-rootfs.sh` пользователь `ubuntu` не добавлялся в группу `render`, тогда как `/dev/dri/renderD128` имеет права `0660 root:render`. Из-за этого GNOME Shell и Wayland-приложения откатывались на CPU `llvmpipe`!
   - Добавление `ubuntu` в группу `render` (`usermod -aG render,video ubuntu`) в [`scripts/build-rootfs-tb330xu.sh`](scripts/build-rootfs-tb330xu.sh) мгновенно включило аппаратный **Mali-G52 r1 (Panfrost)**.
8. **Недостающие 11 модулей для Wi-Fi / BT / кнопок / CPU DVFS:**
   - Часть модулей (`rfkill`, `bluetooth`, `btbcm`, `btqca`, `hci_uart`) лежит в `system_dlkm.img`, а `mtk-pmic-keys`, `mtk-kpd`, `pmic_lbat_service`, `pmic_lvsys_notify`, `emimpu`, `mtk_cpuhp` — в `vendor_ramdisk00`. В `build-rootfs-tb330xu.sh` объединены все 3 источника (`vendor_dlkm` + `system_dlkm` + `vr00`) → **0 отсутствующих модулей**.
9. **Полноценный звук на 4 динамика (`AW883xx` + PipeWire):**
   - На родном ROW LK все 4 усилителя `aw883xx` (`0x34..0x37`, chip id `0x2066`) на I2C3 определились без таймаута (`dev_cnt 4 probe completed successfully`).
   - В LTE-версии `snd-soc-mtk-common.ko` импортирует 2 модемные функции (`get_md_resv_mem_info`, `get_smem_phy_start_addr`) — добавлены безопасные заглушки в [`patches/tb330fu_spmstub.c`](patches/tb330fu_spmstub.c) с патчингом CRC через `patch-crc.py`.
   - `mt6768-mt6358.ko` требует `mtk-btcvsd.ko` (`18050000.mtk-btcvsd-snd`) **до** своей загрузки (иначе при повторном `deferred_probe` после `-517` срабатывает use-after-free в `snd_card_register`). После добавления `mtk-btcvsd` в `order.txt` перед `mt6768-mt6358` звуковая карта `0 [mt6768mt6358]` регистрируется с первого раза.
   - Включён маршрут ALSA (`I2S1_CH1/CH2 DL1_CH1/CH2`, `Ext_Speaker_Amp`, `aw_dev_0..3_switch = Enable`) и добавлен статический PipeWire sink [`99-tb330xu-speakers.conf`](overlay/etc/pipewire/pipewire.conf.d/99-tb330xu-speakers.conf) на `hw:0,0` (48 kHz, S16LE).

---

## Сборка из исходников (macOS / Linux с Docker)

```bash
# 1. Клонировать этот репозиторий и донор tb330fu-ubuntu рядом
git clone https://github.com/teemofoxters/tb330xu-ubuntu.git
cd tb330xu-ubuntu
git clone https://github.com/Barley-Project/tb330fu-ubuntu.git

# 2. Скачать нужные стоковые образы TB330XU ZUI 17.0.102 (~300 MiB по HTTP Range)
python3 scripts/fetch-stock-xu.py stock_xu

# 3. Собрать тулчейн, BusyBox, модули ядра и vendor_boot_tb330xu_ubuntu.img (64 MiB)
bash scripts/run-docker-build.sh

# 4. Собрать полный rootfs_tb330xu.ext4 + rootfs_tb330xu.simg (Ubuntu 24.04 GNOME)
docker run --rm --privileged --platform linux/amd64 \
    -v "$PWD:/work" tb330xu-builder bash /work/scripts/build-rootfs-tb330xu.sh
```

---

## Безопасная прошивка (кратко)

> **НИКОГДА не трогайте разделы:** `md1img_a/b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a/b`, `dtbo_a/b`.
> **Требование:** разблокированный загрузчик и база **ZUI 17 (Android 15)** на планшете.

1. Сделайте бэкап активного слота (`a` или `b`) через `mtkclient` (read-only):
   ```bash
   sudo python3 mtk.py r boot_a,vendor_boot_a,dtbo_a,vbmeta_a backup_boot_a.img,backup_vendor_boot_a.img,backup_dtbo_a.img,backup_vbmeta_a.img
   ```
2. Прошейте через `fastboot` (или `vendor_boot_a` через `mtkclient` в BROM):
   ```bash
   fastboot flash boot_a dist_xu/boot_tb330xu.img
   fastboot flash vendor_boot_a dist_xu/vendor_boot_tb330xu_ubuntu.img
   fastboot flash userdata dist_xu/rootfs_tb330xu.simg
   fastboot reboot
   ```
3. Логин/пароль по умолчанию: **`ubuntu` / `ubuntu`**. USB-консоль: `/dev/cu.usbmodem*` (`115200`), USB-NCM: `192.168.7.2`.

---

## Дополнительные фишки и советы (Troubleshooting)

- **Кнопка «Повернуть экран» в доке GNOME:** [`overlay/usr/local/bin/tb330xu-rotate`](overlay/usr/local/bin/tb330xu-rotate) + [`tb330xu-rotate.desktop`](overlay/usr/share/applications/tb330xu-rotate.desktop) — поворачивает экран на 90° одним тапом через `org.gnome.Mutter.DisplayConfig` (т.к. аппаратный акселерометр завязан на закрытый SCP).
- **Магазин приложений:** ставится нативный `sudo apt install -y gnome-software --no-install-recommends` (работает с `.deb`-репозиториями Ubuntu ARM64 без `snap`/`flatpak`).
- **x86/x86-64 программы и игры (FEX-Emu + Wine):**
  - Установка FEX-Emu (ARMv8.2-A, распакованный RootFS без `squashfs`):
    `sudo add-apt-repository -y ppa:fex-emu/fex && sudo apt install -y fex-emu-armv8.2 fex-emu-binfmt32 fex-emu-binfmt64 && FEXRootFSFetcher -y -x --distro-name=ubuntu --distro-version=24.04`
  - Нативный Linux-клиент Steam не работает на стоковом GKI-ядре (`CONFIG_SYSVIPC=n`), но **Windows Steam работает через классический 32+64-битный Wine 10.0** (`wine-10.0-amd64.tar.xz` от Kron4ek, **не** экспериментальный `wow64`) под `FEXBash` с флагами `-no-cef-sandbox -cef-disable-gpu`.
- **Если после внезапного ребута пропали батарея / звук / Wi-Fi:** сработали 2-минутные защитные маркеры (`*-started`). Сброс одной командой:
  ```bash
  sudo rm -f /var/lib/tb330fu/*-started && sudo reboot
  ```

---

## Лицензия и благодарности

- Основано на [`Barley-Project/tb330fu-ubuntu`](https://github.com/Barley-Project/tb330fu-ubuntu) и [`NevedomaZverushka`](https://github.com/feliksyasnopolski/nevedoma-zverushka).
- Лицензия: **GPL-3.0-or-later** (см. [`LICENSE`](LICENSE)).
- Было сделано с помощью Gemini 4 Neon