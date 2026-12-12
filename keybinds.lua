local wezterm = require("wezterm")
local act = wezterm.action

local agents = require("agents")
local pane_move = require("pane_move")
-- 右ステータス(キーテーブル表示含む)は agents.lua の update-status で描画

return {
    keys = {
        {
            -- workspaceの切り替え
            key = "w",
            mods = "LEADER",
            action = act.ShowLauncherArgs({ flags = "WORKSPACES", title = "Select workspace" }),
        },
        {
            --workspaceの名前変更
            key = "$",
            mods = "LEADER",
            action = act.PromptInputLine({
                description = "(wezterm) Set workspace title:",
                action = wezterm.action_callback(function(win, pane, line)
                    if line then
                        wezterm.mux.rename_workspace(wezterm.mux.get_active_workspace(), line)
                    end
                end),
            }),
        },
        -- ウィンドウ名の変更(タイトルバーに表示。空のまま Enter で既定の名前に戻す)
        { key = ",", mods = "LEADER", action = require("window_name").rename_action() },
        -- タブ名の変更(空のまま Enter で自動の名前に戻す。自動は Claude のセッション名かディレクトリ名)
        { key = ".", mods = "LEADER", action = require("tab_name").rename_action() },
        {
            key = "W",
            mods = "LEADER|SHIFT",
            action = act.PromptInputLine({
                description = "(wezterm) Create new workspace:",
                action = wezterm.action_callback(function(window, pane, line)
                    if line then
                        window:perform_action(
                            act.SwitchToWorkspace({
                                name = line,
                            }),
                            pane
                        )
                    end
                end),
            }),
        },
        -- エージェントセッション一覧
        { key = "c",     mods = "LEADER",     action = agents.picker() },
        -- 対応待ち(入力待ち/完了)のエージェントへジャンプ
        { key = "n",     mods = "LEADER",     action = agents.next_attention() },
        -- AIセッション一覧サイドバーの表示/非表示
        { key = "b",     mods = "LEADER",     action = agents.toggle_sidebar() },
        -- コマンドパレット表示
        { key = "p",     mods = "SUPER",      action = act.ActivateCommandPalette },
        -- Tab移動
        { key = "Tab",   mods = "CTRL",       action = act.ActivateTabRelative(1) },
        { key = "Tab",   mods = "SHIFT|CTRL", action = act.ActivateTabRelative(-1) },
        -- Tab入れ替え
        { key = "{",     mods = "LEADER",     action = act({ MoveTabRelative = -1 }) },
        -- Tab新規作成
        { key = "t",     mods = "SUPER",      action = act({ SpawnTab = "CurrentPaneDomain" }) },
        -- Tabを閉じる
        { key = "w",     mods = "SUPER",      action = act({ CloseCurrentTab = { confirm = true } }) },
        { key = "}",     mods = "LEADER",     action = act({ MoveTabRelative = 1 }) },

        -- 画面フルスクリーン切り替え
        { key = "Enter", mods = "ALT",        action = act.ToggleFullScreen },

        -- コピーモード
        -- { key = 'X', mods = 'LEADER', action = act.ActivateKeyTable{ name = 'copy_mode', one_shot =false }, },
        { key = "[",     mods = "LEADER",     action = act.ActivateCopyMode },
        -- コピー
        { key = "c",     mods = "SUPER",      action = act.CopyTo("Clipboard") },
        -- 貼り付け
        { key = "v",     mods = "SUPER",      action = act.PasteFrom("Clipboard") },

        -- Pane作成 leader + r or d
        { key = "d",     mods = "LEADER",     action = act.SplitVertical({ domain = "CurrentPaneDomain" }) },
        { key = "r",     mods = "LEADER",     action = act.SplitHorizontal({ domain = "CurrentPaneDomain" }) },
        -- Paneを閉じる leader + x
        { key = "x",     mods = "LEADER",     action = act({ CloseCurrentPane = { confirm = true } }) },
        -- Pane移動 leader + hlkj(隣がサイドバーなら移らない。ADR 0008)
        { key = "h",     mods = "LEADER",     action = pane_move.focus_direction("Left") },
        { key = "l",     mods = "LEADER",     action = pane_move.focus_direction("Right") },
        { key = "k",     mods = "LEADER",     action = pane_move.focus_direction("Up") },
        { key = "j",     mods = "LEADER",     action = pane_move.focus_direction("Down") },
        -- Pane選択
        { key = "[",     mods = "CTRL|SHIFT", action = act.PaneSelect },
        -- 選択中のPaneのみ表示
        { key = "z",     mods = "LEADER",     action = act.TogglePaneZoomState },
        -- Pane入れ替え Super + hjkl(隣と位置・大きさを交換) / Super + s(ラベルで選んで交換)
        { key = "h",     mods = "SUPER",      action = pane_move.swap_direction("Left") },
        { key = "j",     mods = "SUPER",      action = pane_move.swap_direction("Down") },
        { key = "k",     mods = "SUPER",      action = pane_move.swap_direction("Up") },
        { key = "l",     mods = "SUPER",      action = pane_move.swap_direction("Right") },
        { key = "s",     mods = "SUPER",      action = pane_move.swap_select },
        -- Paneを別タブ/別ウィンドウへ移す Super + m → t / w
        { key = "m",     mods = "SUPER",      action = act.ActivateKeyTable({ name = "move_pane", one_shot = true, timeout_milliseconds = 2000 }) },
        -- Pane差し込み LEADER + i → h/j/k/l、Esc で取り消し(1 回目で切り取り、相手へ移動して 2 回目で方向選択)
        { key = "i",     mods = "LEADER",     action = pane_move.insert_key() },

        -- フォントサイズ切替
        { key = "+",     mods = "CTRL",       action = act.IncreaseFontSize },
        { key = "-",     mods = "CTRL",       action = act.DecreaseFontSize },
        -- フォントサイズのリセット
        { key = "0",     mods = "CTRL",       action = act.ResetFontSize },

        -- タブ切替 Cmd + 数字
        { key = "1",     mods = "SUPER",      action = act.ActivateTab(0) },
        { key = "2",     mods = "SUPER",      action = act.ActivateTab(1) },
        { key = "3",     mods = "SUPER",      action = act.ActivateTab(2) },
        { key = "4",     mods = "SUPER",      action = act.ActivateTab(3) },
        { key = "5",     mods = "SUPER",      action = act.ActivateTab(4) },
        { key = "6",     mods = "SUPER",      action = act.ActivateTab(5) },
        { key = "7",     mods = "SUPER",      action = act.ActivateTab(6) },
        { key = "8",     mods = "SUPER",      action = act.ActivateTab(7) },
        { key = "9",     mods = "SUPER",      action = act.ActivateTab(-1) },

        -- コマンドパレット
        { key = "p",     mods = "SHIFT|CTRL", action = act.ActivateCommandPalette },
        -- 設定再読み込み
        { key = "r",     mods = "SHIFT|CTRL", action = act.ReloadConfiguration },
        -- キーテーブル用
        { key = "s",     mods = "LEADER",     action = act.ActivateKeyTable({ name = "resize_pane", one_shot = false }) },
        {
            key = "a",
            mods = "LEADER",
            action = act.ActivateKeyTable({ name = "activate_pane", timeout_milliseconds = 1000 }),
        },
    },
    -- キーテーブル
    -- https://wezfurlong.org/wezterm/config/key-tables.html
    key_tables = {
        -- Paneサイズ調整 leader + s
        resize_pane = {
            { key = "h",     action = act.AdjustPaneSize({ "Left", 1 }) },
            { key = "l",     action = act.AdjustPaneSize({ "Right", 1 }) },
            { key = "k",     action = act.AdjustPaneSize({ "Up", 1 }) },
            { key = "j",     action = act.AdjustPaneSize({ "Down", 1 }) },

            -- Cancel the mode by pressing escape
            { key = "Enter", action = "PopKeyTable" },
        },
        activate_pane = {
            { key = "h", action = pane_move.focus_direction("Left") },
            { key = "l", action = pane_move.focus_direction("Right") },
            { key = "k", action = pane_move.focus_direction("Up") },
            { key = "j", action = pane_move.focus_direction("Down") },
        },
        -- Paneの移動先 Super + m
        move_pane = {
            { key = "t",      action = pane_move.move_to_tab() },
            { key = "w",      action = pane_move.move_to_window() },
            { key = "Escape", action = "PopKeyTable" },
        },
        -- Paneの差し込み先 LEADER + i(切り取り中)
        insert_pane = {
            { key = "h",      action = pane_move.insert_direction("Left") },
            { key = "j",      action = pane_move.insert_direction("Down") },
            { key = "k",      action = pane_move.insert_direction("Up") },
            { key = "l",      action = pane_move.insert_direction("Right") },
            { key = "Escape", action = pane_move.cancel_insert() },
        },
        -- 切り取り中ずっと積んでおくテーブル(Esc で取り消すだけ。他のキーは普段どおり)
        insert_pending = {
            { key = "Escape", action = pane_move.cancel_insert() },
        },
        -- copyモード leader + [
        copy_mode = {
            -- 移動
            { key = "h", mods = "NONE", action = act.CopyMode("MoveLeft") },
            { key = "j", mods = "NONE", action = act.CopyMode("MoveDown") },
            { key = "k", mods = "NONE", action = act.CopyMode("MoveUp") },
            { key = "l", mods = "NONE", action = act.CopyMode("MoveRight") },
            -- 最初と最後に移動
            { key = "^", mods = "NONE", action = act.CopyMode("MoveToStartOfLineContent") },
            { key = "$", mods = "NONE", action = act.CopyMode("MoveToEndOfLineContent") },
            -- 左端に移動
            { key = "0", mods = "NONE", action = act.CopyMode("MoveToStartOfLine") },
            { key = "o", mods = "NONE", action = act.CopyMode("MoveToSelectionOtherEnd") },
            { key = "O", mods = "NONE", action = act.CopyMode("MoveToSelectionOtherEndHoriz") },
            --
            { key = ";", mods = "NONE", action = act.CopyMode("JumpAgain") },
            -- 単語ごと移動
            { key = "w", mods = "NONE", action = act.CopyMode("MoveForwardWord") },
            { key = "b", mods = "NONE", action = act.CopyMode("MoveBackwardWord") },
            { key = "e", mods = "NONE", action = act.CopyMode("MoveForwardWordEnd") },
            -- ジャンプ機能 t f
            { key = "t", mods = "NONE", action = act.CopyMode({ JumpForward = { prev_char = true } }) },
            { key = "f", mods = "NONE", action = act.CopyMode({ JumpForward = { prev_char = false } }) },
            { key = "T", mods = "NONE", action = act.CopyMode({ JumpBackward = { prev_char = true } }) },
            { key = "F", mods = "NONE", action = act.CopyMode({ JumpBackward = { prev_char = false } }) },
            -- 一番下へ
            { key = "G", mods = "NONE", action = act.CopyMode("MoveToScrollbackBottom") },
            -- 一番上へ
            { key = "g", mods = "NONE", action = act.CopyMode("MoveToScrollbackTop") },
            -- viweport
            { key = "H", mods = "NONE", action = act.CopyMode("MoveToViewportTop") },
            { key = "L", mods = "NONE", action = act.CopyMode("MoveToViewportBottom") },
            { key = "M", mods = "NONE", action = act.CopyMode("MoveToViewportMiddle") },
            -- スクロール
            { key = "b", mods = "CTRL", action = act.CopyMode("PageUp") },
            { key = "f", mods = "CTRL", action = act.CopyMode("PageDown") },
            { key = "d", mods = "CTRL", action = act.CopyMode({ MoveByPage = 0.5 }) },
            { key = "u", mods = "CTRL", action = act.CopyMode({ MoveByPage = -0.5 }) },
            -- 範囲選択モード
            { key = "v", mods = "NONE", action = act.CopyMode({ SetSelectionMode = "Cell" }) },
            { key = "v", mods = "CTRL", action = act.CopyMode({ SetSelectionMode = "Block" }) },
            { key = "V", mods = "NONE", action = act.CopyMode({ SetSelectionMode = "Line" }) },
            -- コピー
            { key = "y", mods = "NONE", action = act.CopyTo("Clipboard") },

            -- コピーモードを終了
            {
                key = "Enter",
                mods = "NONE",
                action = act.Multiple({ { CopyTo = "ClipboardAndPrimarySelection" }, { CopyMode = "Close" } }),
            },
            { key = "Escape", mods = "NONE", action = act.CopyMode("Close") },
            { key = "c",      mods = "CTRL", action = act.CopyMode("Close") },
            { key = "q",      mods = "NONE", action = act.CopyMode("Close") },
        },
    },
}
