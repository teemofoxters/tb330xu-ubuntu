# Отчёт по портированию `tb330fu-ubuntu` на Lenovo Tab M11 LTE (TB330XU)

> [!CAUTION]
> **Ничего не прошивалось автоматически.** Все образы и скрипты только собраны и проверены локально. Перед любыми действиями с `fastboot` обязательно сделайте дамп текущих разделов вашего планшета.

---

## 1. Источники стоковых образов и верификация

Так как локальных дампов на диске не было, были извлечены официальные стоковые образы Lenovo Android 15 (ZUI 17) напрямую с зеркала `mirrors.lolinet.com` (HTTP Range — без скачивания полных 12 ГБ архивов):

- **TB330XU (LTE, цель):** `TB330XU_ROW_OPEN_USER_V5_V_ZUI_17.0.102_ST_250416.zip` → папка [`stock_xu/`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/stock_xu/)
- **TB330FU (Wi-Fi, донор ROW074):** `TB330FU_ROW_OPEN_USER_V5_V_ZUI_17.0.074_ST_250417.zip` → папка [`stock_fu/`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/stock_fu/)

---

## 2. Критические отличия TB330XU (LTE) от TB330FU (Wi-Fi)

### 2.1. Ядро и ABI (`boot.img` / `boot-debug.img`)
- Оба планшета используют **одно и то же GKI-ядро Android 15**:
  - Production (`boot.img`): `6.6.30-android15-8-g94c1a24cabd5-ab12293704-4k` — ядра **побайтово идентичны** (`sha256: 014d0f17...`).
  - Debug (`boot-debug.img`): `6.6.30-android15-8-gda510ce0fdcf-4k` — извлечённые таблицы экспорта `Module.symvers` (`15 505` символов) **идентичны на 100% (0 отличий CRC)**.
- **Вывод:** все out-of-tree модули из `tb330fu-ubuntu` (`simpledrm.ko`, `panfrost.ko`, `tb330fu_ovl.ko`, `tb330fu_con.ko`, `tb330fu_fb.ko`, `tb330fu_blklog.ko`, `tb330fu_intpol.ko`, `tb330fu_gkiunlock.ko`) полностью ABI-совместимы с `boot-debug.img` от TB330XU.

### 2.2. Базовый DTB (`vendor_boot-debug/dtb`)
- Базовая таблица DTB внутри `vendor_boot-debug.img` у TB330FU и TB330XU **побайтово идентична** (`sha256: e52da954bc80b35f71cfeb12df3213410a08df2963de45f8bfa3f5992b271636`, `diff = 0 строк`).
- В `vendor_ramdisk00` у обоих устройств ровно **171 `.ko` модуль** с одинаковыми именами. Все 42 модуля из `modules.vendor`, а также списки `modules.load.native`, `modules.load.extra` и `OTG_MODULES` присутствуют в `vendor_ramdisk00` от TB330XU.
- `fstab.mt6768` в `vendor_ramdisk00` у TB330FU и TB330XU **полностью идентичен** (`slotselect` для A/B разделов `boot`, `vendor_boot`, `vbmeta*`, `super`).

### 2.3. DTBO (`dtbo.img`) — ВСЕ аппаратные отличия TB330XU vs TB330FU
Семантический diff декомпилированных `fu/dtbo.dts` и `xu/dtbo.dts` ([diff_dtbo_semantic.patch](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/unpacked/diff_dtbo_semantic.patch)) выявил **всего 4 реальных отличия**:

| Подсистема | TB330FU (Wi-Fi) | TB330XU (LTE) | Влияние на запуск Ubuntu |
|---|---|---|---|
| **Clock Buffer (`pmic_clock_buffer_ctrl`, `mt6358_clkbuf`)** | Переопределены на `mediatek,mt8786-clkbuf` и `mediatek,mt6358-tb-clkbuf` (без RF/модема) | Стандартный MT6768 + MT6358 clock buffer с поддержкой RF XO | Оставлять стоковый `dtbo` от TB330XU; Wi-Fi/BT CONNSYS использует XO через `clkbuf` |
| **Термистор (`tboard_thermistor2`)** | `status = "disabled"` | Включён (термистор RF/PA части платы) | Не мешает загрузке |
| **SWTP (`&swtp`, датчик антенны/SAR)** | Отсутствует | Включён на **GPIO 23 (`0x17`)**, `debounce = 0x3e800` | Используется только модемом; драйвер SWTP не загружается в stage1 |
| **GPIO init (`gpio_init_default`, 174 пина)** | **GPIO 23**: `[0, 1, 0, 0, 0, 0]` (output low) | **GPIO 23**: `[0, 0, 0, 0, 0, 1]` (input, IES=1 для `&swtp`) | Единственное отличие из 174 GPIO; не затрагивает дисплей/тач/Wi-Fi |
| **Дисплей (DSI0 + панели)** | `hx83102j_dsi_vdo_boe`, `nt36523n_dsi_vdo_boe`, `nt36523n_dsi_vdo_tcl` | **Идентично** | `simpledrm` + `tb330fu_ovl` работают без изменений |
| **Тачскрин** | `himax,hxcommon`, `novatek,NVT-ts-spi` (`spi5`) | **Идентично** | `himax_mmi.ko` + `spi-mt65xx.ko` идентичны |
| **Питание / Type-C / Батарея** | `mt6358`, `mt6370`, `sc89890h`, `mm8013`, `aw35615`, `cps8851` | **Идентично** | Полная совместимость |
| **Звук** | `mt6768-mt6358-sound` + 4× `aw883xx@34..37` (I2C3) | **Идентично** | В самом `tb330fu-ubuntu` звук пока не работает (таймаут I2C3 на `aw883xx`, см. раздел 6) |
| **Wi-Fi / Bluetooth / GPS** | MT6768 CONNSYS (MT6631 A-die), `nvdata` | **Идентично** (GPS на том же CONNSYS) | Wi-Fi/BT поднимаются через `tb330fu-conn` (нужно чтение `nvdata` в режиме RO) |
| **Модем / SIM (CCCI/MD1)** | Узлы CCCI есть в базовом DTB, но без `md1img` | Активный модем (`md1img_a/b`, `ccifdriver`, `cldmadriver`, `ccci-scp`, `radio_md_cfg`) | **Отключены в адаптированном DTB** (`status = "disabled"`), чтобы не мешать первому запуску |

---

## 3. Что изменено в DTB и `cmdline`

### 3.1. Изменения в DTB ([make-dtb-tb330xu.sh](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/tb330xu-port/make-dtb-tb330xu.sh), diff в [dtb_tb330xu_changes.diff](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/dtb_tb330xu_changes.diff))

1. **`/mmc@11230000` (eMMC) и `/mmc@11240000` (SD):** удалены свойства `dvfsrc-vcore-supply` и `req-vcore`. Без этого `fw_devlink` блокирует инициализацию eMMC, пока не загружен стек `mtk_dramc`/`dvfsrc` (который stage1 не грузит).
2. **`/pwrap@1000d000/mt6358-pmic/mt6358regulator/ldo_vdram2`:** добавлено `regulator-always-on`. Иначе через ~30 секунд после старта ядра `regulator_late_cleanup` отключает питание VDDQ оперативной памяти, и планшет мгновенно зависает/перезагружается.
3. **`/mmc@11240000` (SD-карта):** `status = "disabled"` — снижает риск шторма прерываний card-detect на первом старте (корень Ubuntu на eMMC `mmc@11230000`).
4. **Изоляция модема LTE:** выставлено `status = "disabled"` для узлов:
   - `/ccifdriver@10209000` (`mediatek,ccci_ccif`)
   - `/cldmadriver@10014000` (`mediatek,ccci_cldma`)
   - `/ccci-scp` (`mediatek,ccci_md_scp`)
   - `/radio_md_cfg` (`mediatek,radio_md_cfg`)
   - `/modem_temp_share@10018000` (`mediatek,modem_temp_share`)
5. **Убраны CN-костыли:** узлы-заглушки `/mt6370_pmu_dts` и `/panel@0` из `tb330fu-ubuntu` **не добавляются**, так как TB330XU работает на родном **ROW LK + ROW DTBO**. Совместимость со стоковым `dtbo.img` от TB330XU проверена через `fdtoverlay` (код выхода `0`, результат — [`merged_xu_dtb_dtbo.dtb`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/merged_xu_dtb_dtbo.dtb)).

### 3.2. Изменения в `vendor_cmdline`
- **Сток TB330XU:**
  `bootopt=64S3,32N2,64N2`
- **Для тестового `vendor_boot_tb330xu_dtb_test.img` (проверка DTB + debug-ядра без Ubuntu stage1):**
  `bootopt=64S3,32N2,64N2 printk.devkmsg=on log_buf_len=2m cpuidle.off=1 irqaffinity=7 ignore_loglevel`
- **Для полного Ubuntu `vendor_boot_tb330xu_ubuntu.img` (в [build-vendor-boot-tb330xu.sh](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/tb330xu-port/build-vendor-boot-tb330xu.sh)):**
  `bootopt=64S3,32N2,64N2 rdinit=/tb330fu-init printk.devkmsg=on log_buf_len=2m cpuidle.off=1 initcall_debug=0 systemd.log_target=kmsg systemd.log_level=info irqaffinity=7 systemd.journald.forward_to_kmsg=1 systemd.journald.max_level_kmsg=info ignore_loglevel systemd.mask=systemd-pstore.service lsm=bpf`
- **Важно для `INT_POL` на ROW LK:** в `build-vendor-boot-tb330xu.sh` по умолчанию выставлено `INTPOL_APPLY=0` (с сохранением `dump=1`), потому что родной ROW LK на TB330XU сам настраивает полярность прерываний `INT_POL`, в отличие от CN LK у автора `tb330fu-ubuntu`.

---

## 4. Собранные артефакты и финальная сборка Ubuntu `vendor_boot`

Все готовые файлы находятся в [`/Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/) (контрольные суммы в [SHA256SUMS](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/SHA256SUMS)):

| Файл | Размер | Назначение |
|---|---|---|
| [`boot_tb330xu.img`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/boot_tb330xu.img) | 32 MiB | Чистый header v4 образ GKI debug-ядра TB330XU (`6.6.30-android15-8-gda510ce0fdcf-4k`), без AVB-футера |
| [`vendor_boot_tb330xu_dtb_test.img`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/vendor_boot_tb330xu_dtb_test.img) | 64 MiB | Тестовый `vendor_boot` с адаптированным DTB TB330XU, расширенным `cmdline` и стоковыми ramdisk (для проверки запуска DTB+ядра) |
| [`dtb_table_tb330xu.bin`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/dtb_table_tb330xu.bin) | 153 KiB | Готовая Android DT-таблица для TB330XU |
| [`dtb_tb330xu_adapted.dts`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/dtb_tb330xu_adapted.dts) | 187 KiB | Декомпилированный адаптированный DTS |
| [`merged_xu_dtb_dtbo.dtb`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/merged_xu_dtb_dtbo.dtb) | 385 KiB | Результат проверочного наложения стокового `dtbo.img` TB330XU поверх адаптированного DTB |

### Как дособрать полный Ubuntu `vendor_boot_tb330xu_ubuntu.img` (с `.ko` модулями и BusyBox)
На данном Mac (macOS arm64) демон Docker сейчас остановлен, а сборка Linux `aarch64` `.ko` модулей (`simpledrm`, `panfrost`, `tb330fu_*`) и статического Linux `busybox` требует Linux-окружения (Android clang r510928 + `pahole` + `aarch64-linux-gnu-gcc`).

Подготовлен полностью автоматический Docker-пайплайн в [`tb330xu-port/`](file:///Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/tb330xu-port/):
1. Запустите **Docker Desktop** на Mac.
2. Выполните одну команду:
   ```bash
   bash /Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/tb330xu-port/run-docker-build.sh
   ```
Скрипт скачает тулчейн, соберёт `busybox` и все 7 out-of-tree модулей под ядро TB330XU и выпустит готовый `dist_xu/vendor_boot_tb330xu_ubuntu.img` (64 MiB).

---

## 5. Безопасные команды резервного копирования и прошивки

> [!IMPORTANT]
> **ЗАПРЕЩЁННЫЕ к прошивке/стиранию разделы (НЕ ТРОГАТЬ НИКОГДА):**
> `md1img_a`, `md1img_b`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, `persist`, `seccfg`, `preloader`, `lk_a`, `lk_b`, `dtbo_a`, `dtbo_b`.
> Повреждение `nvram`/`nvdata`/`protect1`/`protect2` приведёт к потере IMEI, калибровок LTE-модема и MAC-адресов Wi-Fi/BT!

### Шаг 1. Обязательный бэкап текущих разделов с планшета (до любой прошивки)
Убедитесь, что у вас есть бэкап текущих `boot_a`, `vendor_boot_a`, `dtbo_a` (а также `vbmeta_a`) — через `mtkclient` в режиме BROM (read-only):
```bash
# В папке ~/mtkclient (ТОЛЬКО ЧТЕНИЕ - r):
python3 mtk.py r boot_a,vendor_boot_a,dtbo_a,vbmeta_a backup_boot_a.img,backup_vendor_boot_a.img,backup_dtbo_a.img,backup_vbmeta_a.img
```

### Шаг 2. Проверка активного слота и состояния загрузчика в `fastboot`
```bash
fastboot getvar current-slot
fastboot getvar unlocked
fastboot getvar partition-size:boot_a
fastboot getvar partition-size:vendor_boot_a
```
*(Если активный слот `b`, везде ниже замените `_a` на `_b`!)*

### Шаг 3. Безопасная прошивка только ядра и `vendor_boot` (этап 1 — проверка старта)
```bash
# Отключение проверки dm-verity/AVB на vbmeta (если ещё не сделано для GSI):
# fastboot --disable-verity --disable-verification flash vbmeta_a stock_xu/vbmeta.img

# Прошивка ТОЛЬКО активного слота boot и vendor_boot:
fastboot flash boot_a /Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/boot_tb330xu.img
fastboot flash vendor_boot_a /Users/teemofoxters/.gemini/antigravity/scratch/tb330xu-ubuntu/dist_xu/vendor_boot_tb330xu_ubuntu.img
```
*(Для прошивки rootfs Ubuntu потребуется `fastboot flash userdata rootfs.ext4` — **это полностью сотрёт данные Android/LineageOS**! Не делайте этого, пока не соберёте `vendor_boot_tb330xu_ubuntu.img` и `rootfs.ext4`.)*

### Шаг 4. Откат в случае неудачной загрузки
```bash
fastboot flash boot_a backup_boot_a.img
fastboot flash vendor_boot_a backup_vendor_boot_a.img
fastboot reboot
```

---

## 6. Потенциальные проблемы на первом буте

1. **Несовпадение версии загрузчика (Android 14 vs Android 15 / ZUI 17):**
   На планшете сейчас стоит LineageOS 23.2 GSI. Проверьте, поверх какой базовой стоковой прошивки (Android 13/14 или Android 15 / ZUI 17) был поставлен GSI!
   - Если базовый `lk`/`tee`/`gz`/`dtbo` на планшете от **Android 14 (ядро 5.15/6.1)**, то ядро `6.6.30-android15-8` может не стартовать или не совпасть по `dtbo` / `vendor_dlkm`. В этом случае нужно сначала либо обновить базу до ZUI 17 (Android 15), либо снять дамп текущих `boot_a`/`vendor_boot_a`/`dtbo_a` с планшета и перепроверить версию ядра.
2. **Полярность прерываний (`INT_POL`):**
   В `build-vendor-boot-tb330xu.sh` выставлено `INTPOL_APPLY=0`, `dump=1`. Если на первом буте начнутся штормы прерываний I2C (`i2c-mt65xx` зависает / ребут), снимите лог `expdb` (`kernel-modules/blklog/parse_blklog.py`) — по дампу `INT_POL` сразу будет видно, какие биты выставил ROW LK, и при необходимости включите `INTPOL_APPLY=1`.
3. **Адрес фреймбуфера LK для `simpledrm` / `tb330fu_ovl`:**
   В `tb330fu-ubuntu` использовался CN LK, оставляющий фреймбуфер по адресу `0x7c8e0000..0x7f5fffff`. У ROW LK на TB330XU (ZUI 17) базовый адрес фреймбуфера или `L_CON` OVL может отличаться (проявляется как чёрный/белый экран при живом USB-NCM `192.168.7.2`). Проверяется через `dmesg | grep -iE 'fb|ovl|reserved'` по SSH/USB-NCM.
4. **Звук (`aw883xx` на I2C3):**
   В самом репозитории-доноре `tb330fu-ubuntu` звук **ещё не работает** (таймаут `-110` на I2C3 `1100f000` при инициализации усилителей `aw883xx`, предположительно из-за отсутствия pinctrl для I2C3). Это унаследовано и на TB330XU — сервис `tb330fu-audio` по умолчанию отключён.
5. **Wi-Fi / Bluetooth (`nvdata` и `vendor_dlkm`):**
   Для работы Wi-Fi/BT в rootfs нужно скопировать `/vendor/firmware` и модули `vendor_dlkm` (именно от TB330XU ZUI 17), а при первом запуске `tb330fu-conn` прочитает `WIFI` NVRAM и `BT_Addr` из раздела `nvdata` в режиме **read-only**.
6. **Нет автоматического переключения слотов при панике ядра:**
   На MT6768 при неудачном старте `current-slot` остаётся `a` — возврат к рабочему состоянию выполняется вручную через `fastboot` (или BROM + `mtkclient`).
