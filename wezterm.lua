local wezterm = require("wezterm")
local config = wezterm.config_builder()
local agents = require("agents")
agents.setup()
require("pane_move").setup() -- PaneSelect でサイドバーと入れ替わったら戻す(ADR 0003)
local window_name = require("window_name")
window_name.setup()

config.automatically_reload_config = true
local home = wezterm.home_dir

config.font_dirs = {
    home .. '/Library/Fonts',      -- macOS (ユーザー)
    home .. '/.local/share/fonts', -- Linux (ユーザー) ※dotfiles使い回す用
}
config.font = wezterm.font_with_fallback {
    'HackGen Console NF',
}
config.font_size = 10.5
config.use_ime = true
config.window_background_opacity = 0.75
-- 選択中でない pane を暗くして、どの pane を選んでいるか分かるようにする(pane 入れ替え時の目印)
config.inactive_pane_hsb = { saturation = 0.8, brightness = 0.6 }
config.macos_window_background_blur = 20

----------------------------------------------------
-- Tab
----------------------------------------------------
-- ネイティブのタイトルバーを表示し、ウィンドウ名を出す(window_name.lua / ADR-0004)。タブバーはその下
config.window_decorations = "TITLE | RESIZE"
-- -- タブバーの表示
-- config.show_tabs_in_tab_bar = true
-- タブが一つの時は非表示
config.hide_tab_bar_if_only_one_tab = false
-- falseにするとタブバーの透過が効かなくなる
config.use_fancy_tab_bar = false

-- タブバーの透過
config.window_frame = {
    inactive_titlebar_bg = "none",
    active_titlebar_bg = "none",
}

-- タブバーを背景色に合わせる
config.window_background_gradient = {
    colors = { "#000000" },
}

-- タブの追加ボタンを非表示
config.show_new_tab_button_in_tab_bar = false
-- nightlyのみ使用可能
-- タブの閉じるボタンを非表示
-- config.show_close_tab_button_in_tabs = false

-- タブ同士の境界線を非表示
config.colors = {
    tab_bar = {
        inactive_tab_edge = "none",
    },
}

-- タブの形をカスタマイズ
-- タブの左側の装飾
local SOLID_LEFT_ARROW = wezterm.nerdfonts.ple_lower_right_triangle
-- タブの右側の装飾
local SOLID_RIGHT_ARROW = wezterm.nerdfonts.ple_upper_left_triangle

wezterm.on("format-tab-title", function(tab, tabs, panes, config, hover, max_width)
    local background = "#5c6d74"
    local foreground = "#FFFFFF"
    local edge_background = "none"
    if tab.is_active then
        background = "#ae8b2d"
        foreground = "#FFFFFF"
    end
    local edge_foreground = background
    -- エージェントの状態バッジ
    local badge = agents.tab_badge(tab.active_pane)
    local badge_text = badge and (" " .. badge.icon) or ""
    local title = "   " .. wezterm.truncate_right(window_name.tab_label(tab.tab_title, tab.active_pane.title), max_width - 1 - #badge_text) .. "   "
    return {
        { Background = { Color = edge_background } },
        { Foreground = { Color = edge_foreground } },
        { Text = SOLID_LEFT_ARROW },
        { Background = { Color = background } },
        { Foreground = { Color = badge and badge.color or foreground } },
        { Text = badge_text },
        { Foreground = { Color = foreground } },
        { Text = title },
        { Background = { Color = edge_background } },
        { Foreground = { Color = edge_foreground } },
        { Text = SOLID_RIGHT_ARROW },
    }
end)

----------------------------------------------------
-- keybinds
----------------------------------------------------
config.disable_default_key_bindings = true
config.keys = require("keybinds").keys
config.key_tables = require("keybinds").key_tables
-- Leader は Command+q(デフォルトのキー割り当てを無効化しているので、Command+q でアプリは終了しない)
config.leader = { key = "q", mods = "SUPER", timeout_milliseconds = 2000 }

return config
