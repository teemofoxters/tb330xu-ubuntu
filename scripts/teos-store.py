#!/usr/bin/env python3
"""
TeOS Store — Native GTK4 + Libadwaita App Store for Lenovo Tab M11 (ARM64).
Backends: Flathub (--user), FlatPark (--user, including AyuGram), and APT (arm64).
Always uses `flatpak --user` to avoid `revokefs-fuse` errors on Android GKI 6.6.
"""
import os
import re
import subprocess
import threading
import time
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Set, Tuple

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, GLib, Gtk, Pango


FLATHUB_REPO_URL = "https://dl.flathub.org/repo/flathub.flatpakrepo"
FLATPARK_REPO_URL = "https://dl.flatpark.org/flatpark.flatpakrepo"


@dataclass
class AppEntry:
    app_id: str
    name: str
    description: str
    source: str  # "flathub", "flatpark", "apt"
    category: str
    badge: str = "📦"
    color: str = "#3584e4"
    featured: bool = False
    version: str = ""
    extra_keywords: List[str] = field(default_factory=list)

    @property
    def key(self) -> str:
        return f"{self.source}:{self.app_id}"

    @property
    def source_label(self) -> str:
        if self.source == "flatpark":
            return "FlatPark"
        if self.source == "flathub":
            return "Flathub"
        return "APT"


CATEGORIES: List[Tuple[str, str, str]] = [
    ("featured", "⭐", "Популярные"),
    ("messengers", "💬", "Мессенджеры"),
    ("internet", "🌐", "Интернет"),
    ("games", "🎮", "Игры и эмуляторы"),
    ("media", "🎨", "Графика и видео"),
    ("office", "📝", "Офис и стилус"),
    ("system", "🛠", "Система и код"),
    ("installed", "📦", "Установленные"),
]


CURATED_APPS: List[AppEntry] = [
    # Messengers
    AppEntry(
        app_id="com.ayugram.desktop",
        name="AyuGram Desktop",
        description="Форк Telegram с режимом призрака и историей правок",
        source="flatpark",
        category="messengers",
        badge="👻",
        color="#7c3aed",
        featured=True,
        extra_keywords=["telegram", "аюграм", "тг", "чат"],
    ),
    AppEntry(
        app_id="org.telegram.desktop",
        name="Telegram Desktop",
        description="Быстрый и безопасный мессенджер",
        source="flathub",
        category="messengers",
        badge="✈️",
        color="#26a5e4",
        featured=True,
        extra_keywords=["tg", "тг", "телеграм", "чат"],
    ),
    AppEntry(
        app_id="dev.vencord.Vesktop",
        name="Vesktop (Discord)",
        description="Лёгкий клиент Discord с Vencord и Wayland",
        source="flathub",
        category="messengers",
        badge="💬",
        color="#5865f2",
        featured=True,
        extra_keywords=["discord", "дискорд", "voice", "чат"],
    ),
    AppEntry(
        app_id="im.riot.Riot",
        name="Element",
        description="Децентрализованный чат на базе Matrix",
        source="flathub",
        category="messengers",
        badge="🔒",
        color="#0dbd8b",
        extra_keywords=["matrix", "матрикс", "чат"],
    ),
    # Internet
    AppEntry(
        app_id="org.mozilla.firefox",
        name="Firefox",
        description="Быстрый браузер от Mozilla (Flatpak)",
        source="flathub",
        category="internet",
        badge="🦊",
        color="#e66000",
        featured=True,
        extra_keywords=["browser", "браузер", "фаерфокс"],
    ),
    AppEntry(
        app_id="firefox",
        name="Firefox (APT)",
        description="Системный пакет браузера Firefox",
        source="apt",
        category="internet",
        badge="🌐",
        color="#ff7139",
        extra_keywords=["browser", "браузер", "фаерфокс"],
    ),
    AppEntry(
        app_id="org.chromium.Chromium",
        name="Chromium",
        description="Открытый браузер на движке Blink",
        source="flathub",
        category="internet",
        badge="🌍",
        color="#4285f4",
        extra_keywords=["chrome", "browser", "хром", "браузер"],
    ),
    AppEntry(
        app_id="org.qbittorrent.qBittorrent",
        name="qBittorrent",
        description="Удобный торрент-клиент без рекламы",
        source="flathub",
        category="internet",
        badge="⬇️",
        color="#2f67ba",
        extra_keywords=["torrent", "торрент"],
    ),
    AppEntry(
        app_id="org.mozilla.Thunderbird",
        name="Thunderbird",
        description="Почтовый клиент, календарь и контакты",
        source="flathub",
        category="internet",
        badge="📧",
        color="#0a84ff",
        extra_keywords=["mail", "почта"],
    ),
    # Games & Emulators
    AppEntry(
        app_id="org.prismlauncher.PrismLauncher",
        name="Prism Launcher",
        description="Лучший лаунчер Minecraft с модами",
        source="flathub",
        category="games",
        badge="🟩",
        color="#2e7d32",
        featured=True,
        extra_keywords=["minecraft", "майнкрафт", "mc", "prism"],
    ),
    AppEntry(
        app_id="org.polymc.PolyMC",
        name="PolyMC",
        description="Простой лаунчер Minecraft Java Edition",
        source="flathub",
        category="games",
        badge="⛏️",
        color="#43a047",
        extra_keywords=["minecraft", "майнкрафт", "mc"],
    ),
    AppEntry(
        app_id="org.libretro.RetroArch",
        name="RetroArch",
        description="Универсальный комбайн ретро-эмуляторов",
        source="flathub",
        category="games",
        badge="🕹️",
        color="#37474f",
        featured=True,
        extra_keywords=["retro", "emulator", "эмулятор", "nes", "ps1", "gba"],
    ),
    AppEntry(
        app_id="org.ppsspp.PPSSPP",
        name="PPSSPP",
        description="Быстрый эмулятор PlayStation Portable (PSP)",
        source="flathub",
        category="games",
        badge="🎮",
        color="#1565c0",
        extra_keywords=["psp", "emulator", "эмулятор"],
    ),
    AppEntry(
        app_id="org.DolphinEmu.dolphin-emu",
        name="Dolphin Emulator",
        description="Эмулятор GameCube и Wii",
        source="flathub",
        category="games",
        badge="🐬",
        color="#0288d1",
        extra_keywords=["wii", "gamecube", "emulator", "эмулятор"],
    ),
    AppEntry(
        app_id="org.luanti.luanti",
        name="Luanti (Minetest)",
        description="Открытый воксельный движок и песочница",
        source="flathub",
        category="games",
        badge="🧱",
        color="#558b2f",
        extra_keywords=["minetest", "майнкрафт", "луанти"],
    ),
    AppEntry(
        app_id="net.supertuxkart.SuperTuxKart",
        name="SuperTuxKart",
        description="Аркадные 3D-гонки с персонажами Linux",
        source="flathub",
        category="games",
        badge="🏎️",
        color="#d84315",
        extra_keywords=["racing", "гонки", "kart"],
    ),
    # Media & Graphics
    AppEntry(
        app_id="org.gimp.GIMP",
        name="GIMP",
        description="Мощный растровый редактор изображений",
        source="flathub",
        category="media",
        badge="🖼️",
        color="#5c5543",
        extra_keywords=["photoshop", "фотошоп", "графика"],
    ),
    AppEntry(
        app_id="org.kde.krita",
        name="Krita",
        description="Цифровое рисование — идеально для Lenovo Tab Pen",
        source="flathub",
        category="media",
        badge="🖌️",
        color="#3ba3e8",
        featured=True,
        extra_keywords=["draw", "stylus", "рисование", "стилус"],
    ),
    AppEntry(
        app_id="org.inkscape.Inkscape",
        name="Inkscape",
        description="Редактор векторной графики SVG",
        source="flathub",
        category="media",
        badge="✒️",
        color="#263238",
        extra_keywords=["vector", "svg", "вектор"],
    ),
    AppEntry(
        app_id="org.videolan.VLC",
        name="VLC Media Player",
        description="Универсальный видео- и аудиоплеер",
        source="flathub",
        category="media",
        badge="🎬",
        color="#ff8800",
        featured=True,
        extra_keywords=["video", "player", "видео", "плеер"],
    ),
    AppEntry(
        app_id="com.obsproject.Studio",
        name="OBS Studio",
        description="Запись экрана и стриминг",
        source="flathub",
        category="media",
        badge="🎥",
        color="#302e31",
        extra_keywords=["stream", "record", "запись", "стрим"],
    ),
    AppEntry(
        app_id="org.kde.kdenlive",
        name="Kdenlive",
        description="Нелинейный видеомонтаж",
        source="flathub",
        category="media",
        badge="🎞️",
        color="#527eb2",
        extra_keywords=["video", "edit", "монтаж"],
    ),
    AppEntry(
        app_id="org.audacityteam.Audacity",
        name="Audacity",
        description="Запись и редактирование звука",
        source="flathub",
        category="media",
        badge="🎧",
        color="#0000cc",
        extra_keywords=["audio", "звук", "микрофон"],
    ),
    AppEntry(
        app_id="org.blender.Blender",
        name="Blender",
        description="3D-моделирование, анимация и рендеринг",
        source="flathub",
        category="media",
        badge="🧊",
        color="#ea7600",
        extra_keywords=["3d", "блендер"],
    ),
    # Office & Stylus
    AppEntry(
        app_id="com.github.xournalpp.xournalpp",
        name="Xournal++",
        description="Конспекты и разметка PDF со стилусом Tab Pen",
        source="flathub",
        category="office",
        badge="✍️",
        color="#1e88e5",
        featured=True,
        extra_keywords=["notes", "pdf", "stylus", "стилус", "заметки"],
    ),
    AppEntry(
        app_id="com.github.flxzt.rnote",
        name="Rnote",
        description="Современные векторные заметки для стилуса",
        source="flathub",
        category="office",
        badge="🗒️",
        color="#6a1b9a",
        featured=True,
        extra_keywords=["notes", "stylus", "стилус", "рисование", "заметки"],
    ),
    AppEntry(
        app_id="org.libreoffice.LibreOffice",
        name="LibreOffice",
        description="Офисный пакет: документы, таблицы, презентации",
        source="flathub",
        category="office",
        badge="📄",
        color="#18a303",
        extra_keywords=["word", "excel", "office", "офис", "документы"],
    ),
    AppEntry(
        app_id="md.obsidian.Obsidian",
        name="Obsidian",
        description="База знаний и заметки в Markdown",
        source="flathub",
        category="office",
        badge="💎",
        color="#7c3aed",
        extra_keywords=["notes", "markdown", "заметки"],
    ),
    AppEntry(
        app_id="com.github.johnfactotum.Foliate",
        name="Foliate",
        description="Красивая читалка EPUB/PDF для планшета",
        source="flathub",
        category="office",
        badge="📚",
        color="#00897b",
        extra_keywords=["books", "epub", "reader", "книги", "читалка"],
    ),
    # System & Code
    AppEntry(
        app_id="com.vscodium.codium",
        name="VSCodium",
        description="Редактор кода на базе VS Code без телеметрии",
        source="flathub",
        category="system",
        badge="💻",
        color="#2196f3",
        featured=True,
        extra_keywords=["vscode", "code", "код", "ide"],
    ),
    AppEntry(
        app_id="io.missioncenter.MissionCenter",
        name="Mission Center",
        description="Монитор CPU, памяти, сети и батареи",
        source="flathub",
        category="system",
        badge="📊",
        color="#00838f",
        extra_keywords=["monitor", "task", "диспетчер", "система"],
    ),
    AppEntry(
        app_id="com.github.tchx84.Flatseal",
        name="Flatseal",
        description="Управление разрешениями Flatpak-приложений",
        source="flathub",
        category="system",
        badge="🛡️",
        color="#546e7a",
        extra_keywords=["permissions", "flatpak", "права"],
    ),
    AppEntry(
        app_id="io.github.flattool.Warehouse",
        name="Warehouse",
        description="Менеджер установленных Flatpak и рантаймов",
        source="flathub",
        category="system",
        badge="🏭",
        color="#455a64",
        extra_keywords=["flatpak", "manager", "удаление"],
    ),
    AppEntry(
        app_id="com.mattjakeman.ExtensionManager",
        name="Extension Manager",
        description="Поиск и установка расширений GNOME Shell",
        source="flathub",
        category="system",
        badge="🧩",
        color="#3949ab",
        extra_keywords=["gnome", "extensions", "расширения"],
    ),
    AppEntry(
        app_id="com.usebottles.bottles",
        name="Bottles",
        description="Удобные контейнеры Wine для Windows-программ",
        source="flathub",
        category="system",
        badge="🍾",
        color="#c62828",
        extra_keywords=["wine", "windows", "игры"],
    ),
]


CSS = b"""
.sidebar-list row {
    padding: 10px 12px;
    border-radius: 10px;
    margin: 2px 8px;
}
.app-card {
    background-color: @card_bg_color;
    border: 1px solid alpha(@borders, 0.7);
    border-radius: 14px;
    padding: 14px;
}
.app-badge {
    min-width: 52px;
    min-height: 52px;
    border-radius: 12px;
    font-size: 26px;
    color: #ffffff;
}
.app-title {
    font-size: 16px;
    font-weight: 700;
}
.app-desc {
    font-size: 12.5px;
    opacity: 0.78;
}
.source-pill {
    font-size: 11px;
    font-weight: 700;
    padding: 2px 8px;
    border-radius: 99px;
}
.pill-flathub {
    background-color: alpha(#3584e4, 0.18);
    color: #62a0ea;
}
.pill-flatpark {
    background-color: alpha(#9141ac, 0.22);
    color: #c061cb;
}
.pill-apt {
    background-color: alpha(#e95420, 0.20);
    color: #ff7800;
}
.status-bar {
    background-color: @headerbar_bg_color;
    border-top: 1px solid @borders;
    padding: 8px 14px;
}
.log-view {
    font-family: monospace;
    font-size: 11px;
    padding: 6px;
}
.card-btn {
    min-height: 36px;
    border-radius: 9px;
    padding: 4px 12px;
    font-weight: 600;
}
"""


def _hash_color(text: str) -> str:
    palette = [
        "#3584e4", "#2ec27e", "#9141ac", "#e66100",
        "#c01c28", "#00897b", "#3949ab", "#5e5c64",
    ]
    return palette[sum(ord(c) for c in text) % len(palette)]


def _strip_ansi(s: str) -> str:
    return re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", s)


class TeOSStoreWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application):
        super().__init__(application=app, title="TeOS Store")
        self.set_default_size(1160, 740)

        self.current_category = "featured"
        self.search_query = ""
        self.installed_flatpaks: Dict[str, Tuple[str, str, str]] = {}  # id -> (name, version, origin)
        self.installed_apt: Set[str] = set()
        self.remote_search_results: List[AppEntry] = []
        self.busy_keys: Dict[str, str] = {}  # app.key -> label
        self.search_token = 0
        self.active_op_lock = threading.Lock()
        self.is_op_running = False
        self.log_lines: List[str] = []

        self._build_ui()
        self._init_remotes_and_refresh()

    def _build_ui(self):
        self.toast_overlay = Adw.ToastOverlay()
        self.set_content(self.toast_overlay)

        outer_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.toast_overlay.set_child(outer_box)

        # NavigationSplitView
        self.split = Adw.NavigationSplitView()
        self.split.set_min_sidebar_width(210)
        self.split.set_max_sidebar_width(250)
        self.split.set_vexpand(True)
        outer_box.append(self.split)

        # --- Sidebar ---
        sidebar_page = Adw.NavigationPage(title="TeOS Store")
        sidebar_toolbar = Adw.ToolbarView()
        sidebar_header = Adw.HeaderBar()
        sidebar_header.set_title_widget(Adw.WindowTitle(title="TeOS Store", subtitle="ARM64"))
        sidebar_toolbar.add_top_bar(sidebar_header)

        self.cat_list = Gtk.ListBox()
        self.cat_list.add_css_class("navigation-sidebar")
        self.cat_list.add_css_class("sidebar-list")
        self.cat_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.cat_rows: Dict[str, Gtk.ListBoxRow] = {}
        for cat_id, icon, label in CATEGORIES:
            row = Gtk.ListBoxRow()
            row.cat_id = cat_id  # type: ignore[attr-defined]
            hbox = Gtk.Box(spacing=10)
            ico_lbl = Gtk.Label(label=icon)
            txt_lbl = Gtk.Label(label=label, xalign=0)
            txt_lbl.set_hexpand(True)
            hbox.append(ico_lbl)
            hbox.append(txt_lbl)
            row.set_child(hbox)
            self.cat_list.append(row)
            self.cat_rows[cat_id] = row

        self.cat_list.connect("row-selected", self._on_category_selected)
        sidebar_scroll = Gtk.ScrolledWindow()
        sidebar_scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sidebar_scroll.set_child(self.cat_list)
        sidebar_toolbar.set_content(sidebar_scroll)
        sidebar_page.set_child(sidebar_toolbar)
        self.split.set_sidebar(sidebar_page)

        # --- Content ---
        content_page = Adw.NavigationPage(title="Приложения")
        self.content_toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        self.content_title = Adw.WindowTitle(title="Популярные", subtitle="Flathub • FlatPark • APT")
        header.set_title_widget(self.content_title)

        # Search entry in header bar
        self.search_entry = Gtk.SearchEntry()
        self.search_entry.set_placeholder_text("Поиск (Enter — поиск в Flathub/FlatPark/APT)")
        self.search_entry.set_size_request(280, -1)
        self.search_entry.connect("search-changed", self._on_search_changed)
        self.search_entry.connect("activate", self._on_search_activate)
        header.pack_start(self.search_entry)

        self.update_btn = Gtk.Button(label="Обновить всё")
        self.update_btn.add_css_class("suggested-action")
        self.update_btn.set_tooltip_text("Обновить все Flatpak (--user) приложения")
        self.update_btn.connect("clicked", self._on_update_all)
        header.pack_end(self.update_btn)

        self.log_toggle_btn = Gtk.ToggleButton()
        self.log_toggle_btn.set_icon_name("utilities-terminal-symbolic")
        self.log_toggle_btn.set_tooltip_text("Показать / скрыть журнал операций")
        self.log_toggle_btn.connect("toggled", self._on_toggle_log)
        header.pack_end(self.log_toggle_btn)

        self.content_toolbar.add_top_bar(header)

        # Main FlowBox container
        self.content_scroll = Gtk.ScrolledWindow()
        self.content_scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.content_scroll.set_vexpand(True)

        content_inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        content_inner.set_margin_top(14)
        content_inner.set_margin_bottom(18)
        content_inner.set_margin_start(16)
        content_inner.set_margin_end(16)

        self.hint_label = Gtk.Label(xalign=0)
        self.hint_label.add_css_class("dim-label")
        self.hint_label.set_wrap(True)
        self.hint_label.set_visible(False)
        content_inner.append(self.hint_label)

        self.flowbox = Gtk.FlowBox()
        self.flowbox.set_valign(Gtk.Align.START)
        self.flowbox.set_max_children_per_line(3)
        self.flowbox.set_min_children_per_line(1)
        self.flowbox.set_selection_mode(Gtk.SelectionMode.NONE)
        self.flowbox.set_homogeneous(True)
        self.flowbox.set_row_spacing(12)
        self.flowbox.set_column_spacing(12)
        content_inner.append(self.flowbox)

        self.empty_status = Adw.StatusPage()
        self.empty_status.set_icon_name("system-search-symbolic")
        self.empty_status.set_title("Ничего не найдено")
        self.empty_status.set_description("Попробуйте другой запрос и нажмите Enter для поиска в Flathub, FlatPark и APT")
        self.empty_status.set_visible(False)
        content_inner.append(self.empty_status)

        self.content_scroll.set_child(content_inner)
        self.content_toolbar.set_content(self.content_scroll)
        content_page.set_child(self.content_toolbar)
        self.split.set_content(content_page)

        # --- Bottom collapsible progress / log bar ---
        self.status_revealer = Gtk.Revealer()
        self.status_revealer.set_transition_type(Gtk.RevealerTransitionType.SLIDE_UP)
        self.status_revealer.set_reveal_child(False)

        status_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        status_box.add_css_class("status-bar")

        status_top = Gtk.Box(spacing=10)
        self.status_label = Gtk.Label(label="Готово", xalign=0)
        self.status_label.set_ellipsize(Pango.EllipsizeMode.END)
        self.status_label.set_hexpand(True)
        status_top.append(self.status_label)

        self.progress_bar = Gtk.ProgressBar()
        self.progress_bar.set_size_request(180, -1)
        self.progress_bar.set_valign(Gtk.Align.CENTER)
        status_top.append(self.progress_bar)

        close_log_btn = Gtk.Button(icon_name="window-close-symbolic")
        close_log_btn.add_css_class("flat")
        close_log_btn.connect("clicked", lambda *_: self.log_toggle_btn.set_active(False))
        status_top.append(close_log_btn)
        status_box.append(status_top)

        self.log_revealer = Gtk.Revealer()
        self.log_revealer.set_transition_type(Gtk.RevealerTransitionType.SLIDE_DOWN)
        self.log_revealer.set_reveal_child(False)
        log_scroll = Gtk.ScrolledWindow()
        log_scroll.set_min_content_height(130)
        log_scroll.set_max_content_height(180)
        self.log_buffer = Gtk.TextBuffer()
        log_view = Gtk.TextView(buffer=self.log_buffer)
        log_view.set_editable(False)
        log_view.set_cursor_visible(False)
        log_view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        log_view.add_css_class("log-view")
        log_scroll.set_child(log_view)
        self.log_view = log_view
        self.log_revealer.set_child(log_scroll)
        status_box.append(self.log_revealer)

        self.status_revealer.set_child(status_box)
        outer_box.append(self.status_revealer)

        self.cat_list.select_row(self.cat_rows["featured"])

    # --- Helpers ---
    def _toast(self, message: str):
        toast = Adw.Toast.new(message)
        toast.set_timeout(4)
        self.toast_overlay.add_toast(toast)

    def _append_log(self, line: str):
        clean = _strip_ansi(line).rstrip()
        if not clean:
            return
        self.log_lines.append(clean)
        if len(self.log_lines) > 250:
            self.log_lines = self.log_lines[-200:]
        self.status_label.set_text(clean)
        end_iter = self.log_buffer.get_end_iter()
        self.log_buffer.insert(end_iter, clean + "\n")
        mark = self.log_buffer.create_mark(None, self.log_buffer.get_end_iter(), False)
        self.log_view.scroll_mark_onscreen(mark)

    def _pulse_progress(self) -> bool:
        if not self.is_op_running:
            return False
        self.progress_bar.pulse()
        return True

    def _on_toggle_log(self, btn: Gtk.ToggleButton):
        show = btn.get_active()
        self.status_revealer.set_reveal_child(show or self.is_op_running)
        self.log_revealer.set_reveal_child(show)

    def _on_category_selected(self, _listbox: Gtk.ListBox, row: Optional[Gtk.ListBoxRow]):
        if row is None:
            return
        cat_id = row.cat_id  # type: ignore[attr-defined]
        self.current_category = cat_id
        for cid, _icon, label in CATEGORIES:
            if cid == cat_id:
                self.content_title.set_title(label)
                break
        if cat_id == "installed":
            self.content_title.set_subtitle("Установленные Flatpak (--user) и APT из каталога")
        else:
            self.content_title.set_subtitle("Flathub • FlatPark • APT (ARM64)")
        self._render_cards()

    def _on_search_changed(self, entry: Gtk.SearchEntry):
        q = entry.get_text().strip()
        self.search_query = q
        if not q:
            self.remote_search_results = []
            self.hint_label.set_visible(False)
            self.content_title.set_title(dict((c, l) for c, _, l in CATEGORIES).get(self.current_category, "Приложения"))
        else:
            self.content_title.set_title(f"Поиск: {q}")
            self.hint_label.set_text("Нажмите Enter, чтобы также искать по всему каталогу Flathub, FlatPark и APT")
            self.hint_label.set_visible(True)
        self._render_cards()

    def _on_search_activate(self, entry: Gtk.SearchEntry):
        q = entry.get_text().strip()
        if not q:
            return
        self.search_query = q
        self.search_token += 1
        token = self.search_token
        self.hint_label.set_text(f"Ищу «{q}» в Flathub, FlatPark и APT...")
        self.hint_label.set_visible(True)
        threading.Thread(target=self._run_remote_search, args=(q, token), daemon=True).start()

    # --- Background operations ---
    def _init_remotes_and_refresh(self):
        def worker():
            for name, url in (("flathub", FLATHUB_REPO_URL), ("flatpark", FLATPARK_REPO_URL)):
                try:
                    subprocess.run(
                        ["flatpak", "--user", "remote-add", "--if-not-exists", name, url],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        timeout=30,
                    )
                except Exception:
                    pass
            self._refresh_installed_sync()
            GLib.idle_add(self._render_cards)

        threading.Thread(target=worker, daemon=True).start()

    def _refresh_installed_sync(self):
        fp: Dict[str, Tuple[str, str, str]] = {}
        try:
            res = subprocess.run(
                ["flatpak", "--user", "list", "--app", "--columns=application,name,version,origin"],
                capture_output=True,
                text=True,
                timeout=15,
            )
            if res.returncode == 0:
                for line in res.stdout.splitlines():
                    parts = line.split("\t")
                    if parts and parts[0].strip():
                        aid = parts[0].strip()
                        name = parts[1].strip() if len(parts) > 1 and parts[1].strip() else aid
                        ver = parts[2].strip() if len(parts) > 2 else ""
                        origin = parts[3].strip() if len(parts) > 3 else "flathub"
                        fp[aid] = (name, ver, origin)
        except Exception:
            pass

        apt_set: Set[str] = set()
        apt_pkgs = [a.app_id for a in CURATED_APPS if a.source == "apt"]
        for pkg in apt_pkgs:
            try:
                res = subprocess.run(
                    ["dpkg-query", "-W", "-f=${Status}", pkg],
                    capture_output=True,
                    text=True,
                    timeout=5,
                )
                if res.returncode == 0 and "install ok installed" in res.stdout:
                    apt_set.add(pkg)
            except Exception:
                pass

        self.installed_flatpaks = fp
        self.installed_apt = apt_set

    def _is_installed(self, app: AppEntry) -> bool:
        if app.source == "apt":
            return app.app_id in self.installed_apt
        return app.app_id in self.installed_flatpaks

    def _run_remote_search(self, query: str, token: int):
        found: List[AppEntry] = []
        seen: Set[str] = {a.app_id for a in CURATED_APPS}

        # 1. Flatpak --user search (Flathub + FlatPark)
        try:
            res = subprocess.run(
                ["flatpak", "--user", "search", "--columns=name,description,application,remotes", query],
                capture_output=True,
                text=True,
                timeout=35,
            )
            if res.returncode == 0:
                for line in res.stdout.splitlines():
                    parts = line.split("\t")
                    if len(parts) < 3:
                        continue
                    name, desc, aid = parts[0].strip(), parts[1].strip(), parts[2].strip()
                    remotes = parts[3].strip().split(",")[0].strip() if len(parts) > 3 and parts[3].strip() else "flathub"
                    if not aid or aid in seen or "No matches found" in name:
                        continue
                    seen.add(aid)
                    src = "flatpark" if "flatpark" in remotes else "flathub"
                    found.append(
                        AppEntry(
                            app_id=aid,
                            name=name or aid,
                            description=desc or aid,
                            source=src,
                            category="search",
                            badge=(name[:1] or "?").upper(),
                            color=_hash_color(aid),
                        )
                    )
                    if len(found) >= 24:
                        break
        except Exception:
            pass

        # 2. APT search (arm64 packages)
        try:
            res = subprocess.run(
                ["apt-cache", "search", query],
                capture_output=True,
                text=True,
                timeout=15,
            )
            if res.returncode == 0:
                apt_added = 0
                for line in res.stdout.splitlines():
                    if " - " not in line:
                        continue
                    pkg, desc = line.split(" - ", 1)
                    pkg = pkg.strip()
                    if not pkg or pkg in seen:
                        continue
                    seen.add(pkg)
                    found.append(
                        AppEntry(
                            app_id=pkg,
                            name=pkg,
                            description=desc.strip(),
                            source="apt",
                            category="search",
                            badge="📦",
                            color="#e95420",
                        )
                    )
                    apt_added += 1
                    if apt_added >= 10:
                        break
        except Exception:
            pass

        def finish():
            if token != self.search_token:
                return
            self.remote_search_results = found
            self.hint_label.set_text(
                f"Найдено дополнительных пакетов в Flathub / FlatPark / APT: {len(found)}"
            )
            self.hint_label.set_visible(True)
            self._render_cards()

        GLib.idle_add(finish)

    def _run_command_task(self, busy_key: Optional[str], busy_label: str, cmd: List[str], success_msg: str):
        if self.is_op_running:
            self._toast("Подождите, выполняется другая операция")
            return

        self.is_op_running = True
        if busy_key:
            self.busy_keys[busy_key] = busy_label
        self.update_btn.set_sensitive(False)
        self.status_revealer.set_reveal_child(True)
        self.progress_bar.set_fraction(0.0)
        self._append_log(f"$ {' '.join(cmd)}")
        GLib.timeout_add(120, self._pulse_progress)
        self._render_cards()

        def worker():
            rc = -1
            try:
                proc = subprocess.Popen(
                    cmd,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                    text=True,
                    bufsize=1,
                )
                assert proc.stdout is not None
                for line in proc.stdout:
                    GLib.idle_add(self._append_log, line)
                    m = re.search(r"(\d{1,3})%", line)
                    if m:
                        frac = min(1.0, max(0.0, int(m.group(1)) / 100.0))
                        GLib.idle_add(self.progress_bar.set_fraction, frac)
                rc = proc.wait()
            except Exception as exc:
                GLib.idle_add(self._append_log, f"Ошибка: {exc}")

            self._refresh_installed_sync()

            def done():
                self.is_op_running = False
                if busy_key:
                    self.busy_keys.pop(busy_key, None)
                self.update_btn.set_sensitive(True)
                self.progress_bar.set_fraction(1.0 if rc == 0 else 0.0)
                if rc == 0:
                    self._toast(success_msg)
                    self._append_log(f"✓ {success_msg}")
                    if not self.log_toggle_btn.get_active():
                        GLib.timeout_add_seconds(
                            3,
                            lambda: (
                                self.status_revealer.set_reveal_child(
                                    self.log_toggle_btn.get_active() or self.is_op_running
                                )
                                and False
                            ),
                        )
                else:
                    self._toast(f"Ошибка (код {rc}) — откройте журнал")
                    self._append_log(f"✗ Завершено с ошибкой (код {rc})")
                    self.log_toggle_btn.set_active(True)
                self._render_cards()

            GLib.idle_add(done)

        threading.Thread(target=worker, daemon=True).start()

    # --- Actions ---
    def _on_install_clicked(self, app: AppEntry):
        if app.source == "apt":
            cmd = ["pkexec", "apt-get", "install", "-y", app.app_id]
        else:
            cmd = ["flatpak", "--user", "install", "-y", "--noninteractive", app.source, app.app_id]
        self._run_command_task(app.key, "Установка...", cmd, f"Установлено: {app.name}")

    def _on_uninstall_clicked(self, app: AppEntry):
        if app.source == "apt":
            cmd = ["pkexec", "apt-get", "remove", "-y", app.app_id]
        else:
            cmd = ["flatpak", "--user", "uninstall", "-y", "--noninteractive", app.app_id]
        self._run_command_task(app.key, "Удаление...", cmd, f"Удалено: {app.name}")

    def _on_open_clicked(self, app: AppEntry):
        try:
            if app.source == "apt":
                subprocess.Popen([app.app_id], start_new_session=True)
            else:
                subprocess.Popen(["flatpak", "--user", "run", app.app_id], start_new_session=True)
            self._toast(f"Запуск: {app.name}")
        except Exception as exc:
            self._toast(f"Не удалось запустить {app.name}: {exc}")

    def _on_update_all(self, _btn: Gtk.Button):
        self._run_command_task(
            None,
            "Обновление...",
            ["flatpak", "--user", "update", "-y", "--noninteractive"],
            "Все Flatpak-приложения обновлены",
        )

    # --- Rendering ---
    def _collect_visible_apps(self) -> List[AppEntry]:
        q = self.search_query.lower().strip()
        if q:
            items: List[AppEntry] = []
            seen: Set[str] = set()
            for a in CURATED_APPS:
                hay = " ".join([a.name, a.description, a.app_id, a.source] + a.extra_keywords).lower()
                if q in hay:
                    items.append(a)
                    seen.add(a.app_id)
            for a in self.remote_search_results:
                if a.app_id not in seen:
                    items.append(a)
                    seen.add(a.app_id)
            return items

        if self.current_category == "installed":
            items = []
            curated_map = {a.app_id: a for a in CURATED_APPS}
            for aid, (name, ver, origin) in sorted(self.installed_flatpaks.items(), key=lambda kv: kv[1][0].lower()):
                if aid in curated_map:
                    entry = curated_map[aid]
                    entry.version = ver
                    items.append(entry)
                else:
                    src = "flatpark" if "flatpark" in origin else "flathub"
                    items.append(
                        AppEntry(
                            app_id=aid,
                            name=name,
                            description=f"{aid}" + (f" • v{ver}" if ver else ""),
                            source=src,
                            category="installed",
                            badge=(name[:1] or "?").upper(),
                            color=_hash_color(aid),
                            version=ver,
                        )
                    )
            for a in CURATED_APPS:
                if a.source == "apt" and a.app_id in self.installed_apt:
                    items.append(a)
            return items

        if self.current_category == "featured":
            return [a for a in CURATED_APPS if a.featured]

        return [a for a in CURATED_APPS if a.category == self.current_category]

    def _build_card(self, app: AppEntry) -> Gtk.Widget:
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        card.add_css_class("app-card")

        top = Gtk.Box(spacing=12)
        badge = Gtk.Label(label=app.badge)
        badge.add_css_class("app-badge")
        badge.set_valign(Gtk.Align.START)
        badge_css = Gtk.CssProvider()
        badge_css.load_from_data(f"label {{ background-color: {app.color}; }}".encode())
        badge.get_style_context().add_provider(badge_css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        top.append(badge)

        meta = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        meta.set_hexpand(True)

        title_row = Gtk.Box(spacing=6)
        title = Gtk.Label(label=app.name, xalign=0)
        title.add_css_class("app-title")
        title.set_ellipsize(Pango.EllipsizeMode.END)
        title.set_hexpand(True)
        title_row.append(title)

        pill = Gtk.Label(label=app.source_label)
        pill.add_css_class("source-pill")
        pill.add_css_class(f"pill-{app.source}")
        pill.set_valign(Gtk.Align.CENTER)
        title_row.append(pill)
        meta.append(title_row)

        desc = Gtk.Label(label=app.description, xalign=0)
        desc.add_css_class("app-desc")
        desc.set_wrap(True)
        desc.set_lines(2)
        desc.set_ellipsize(Pango.EllipsizeMode.END)
        meta.append(desc)

        top.append(meta)
        card.append(top)

        # Spacer to push buttons to bottom evenly
        spacer = Gtk.Box()
        spacer.set_vexpand(True)
        card.append(spacer)

        # Action buttons
        actions = Gtk.Box(spacing=8)
        busy_label = self.busy_keys.get(app.key)
        installed = self._is_installed(app)

        if busy_label:
            btn = Gtk.Button(label=busy_label)
            btn.add_css_class("card-btn")
            btn.set_hexpand(True)
            btn.set_sensitive(False)
            actions.append(btn)
        elif installed:
            open_btn = Gtk.Button(label="Открыть")
            open_btn.add_css_class("suggested-action")
            open_btn.add_css_class("card-btn")
            open_btn.set_hexpand(True)
            open_btn.connect("clicked", lambda *_b, a=app: self._on_open_clicked(a))
            actions.append(open_btn)

            rm_btn = Gtk.Button(label="Удалить")
            rm_btn.add_css_class("destructive-action")
            rm_btn.add_css_class("card-btn")
            rm_btn.connect("clicked", lambda *_b, a=app: self._on_uninstall_clicked(a))
            actions.append(rm_btn)
        else:
            inst_btn = Gtk.Button(label="Установить")
            inst_btn.add_css_class("suggested-action")
            inst_btn.add_css_class("card-btn")
            inst_btn.set_hexpand(True)
            inst_btn.connect("clicked", lambda *_b, a=app: self._on_install_clicked(a))
            actions.append(inst_btn)

        card.append(actions)
        return card

    def _render_cards(self):
        child = self.flowbox.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.flowbox.remove(child)
            child = nxt

        apps = self._collect_visible_apps()
        self.empty_status.set_visible(len(apps) == 0)
        for app in apps:
            self.flowbox.insert(self._build_card(app), -1)


class TeOSStoreApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id="org.teos.Store")

    def do_activate(self):
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        display = Gdk.Display.get_default()
        if display is not None:
            Gtk.StyleContext.add_provider_for_display(
                display, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            )
        win = self.props.active_window
        if not win:
            win = TeOSStoreWindow(self)
        win.present()


def main():
    app = TeOSStoreApp()
    raise SystemExit(app.run(None))


if __name__ == "__main__":
    main()
