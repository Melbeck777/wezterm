-- ウィンドウ名(macOS ネイティブのタイトルバーに表示) ADR-0004
--   表示名の優先順:
--     1. ウィンドウに明示した名前(MuxWindow のタイトル。LEADER + , や `wezterm cli set-window-title` で設定)
--     2. 最初のタブのタブ名(orch.py が set-tab-title で付けるタスク ID)
--     3. ワークスペース名
--   空文字・空白だけの値は「ない」扱い。名前はメモリ上だけで保存しない
local wezterm = require("wezterm")
local act = wezterm.action

local M = {}

local DEFAULT_NAME = "wezterm"

-- 前後の空白を削った文字列。nil・空・空白だけなら nil
local function present(s)
    if type(s) ~= "string" then return nil end
    local t = s:match("^%s*(.-)%s*$")
    if t == "" then return nil end
    return t
end

-- タイトルバーに出す表示名(純粋関数)。どれもなければ nil
function M.resolve(window_title, first_tab_title, workspace)
    return present(window_title) or present(first_tab_title) or present(workspace)
end

-- タブバーに出す文字列(純粋関数)。タブ名があればタブ名、なければ pane のタイトル
function M.tab_label(tab_title, pane_title)
    return present(tab_title) or pane_title or ""
end

-- 入力プロンプトの値を整形(純粋関数)
--   nil(Esc) -> nil(変更なし) / 空・空白だけ -> ""(名前を消す) / それ以外 -> 前後の空白を削った文字列
function M.normalize_input(line)
    if line == nil then return nil end
    return present(line) or ""
end

-- MuxWindow を取る(取れなければ nil)
local function mux_window(window_id)
    local ok, w = pcall(function() return wezterm.mux.get_window(window_id) end)
    if ok then return w end
    return nil
end

local function window_title(tab, mw)
    if present(tab.window_title) then return tab.window_title end
    if not mw then return nil end
    local ok, t = pcall(function() return mw:get_title() end)
    return ok and t or nil
end

local function workspace(mw)
    if mw then
        local ok, ws = pcall(function() return mw:get_workspace() end)
        if ok and present(ws) then return ws end
    end
    local ok, ws = pcall(function() return wezterm.mux.get_active_workspace() end)
    return ok and ws or nil
end

function M.setup()
    wezterm.on("format-window-title", function(tab, pane, tabs, panes, config)
        local mw = mux_window(tab.window_id)
        local first_tab_title = tabs and tabs[1] and tabs[1].tab_title or nil
        return M.resolve(window_title(tab, mw), first_tab_title, workspace(mw)) or DEFAULT_NAME
    end)
end

-- ウィンドウ名を変更するアクション(LEADER + ,)
function M.rename_action()
    return act.PromptInputLine({
        description = "(wezterm) Set window name (empty = reset):",
        action = wezterm.action_callback(function(window, pane, line)
            local v = M.normalize_input(line)
            if v == nil then return end
            window:mux_window():set_title(v)
        end),
    })
end

return M
