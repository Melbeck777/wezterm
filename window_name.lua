-- ウィンドウ名(macOS ネイティブのタイトルバーに表示) ADR-0004
--   表示名の優先順:
--     1. ウィンドウに明示した名前(LEADER + , で設定。wezterm.GLOBAL.window_names[tostring(window_id)] に持つ)
--     2. 最初のタブのタブ名(orch.py が set-tab-title で付けるタスク ID)
--     3. ワークスペース名
--     4. どれもなければ "wezterm"
--   空文字・空白だけの値は「ない」扱い。名前は GUI プロセスのメモリ上だけ(設定の再読み込みでは残り、再起動で消える)
--   MuxWindow のタイトル(tab.window_title / get_title / cli set-window-title)は pane の OSC 2 で上書きされるため使わない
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
--   explicit_name: GLOBAL に持っている明示名
function M.resolve(explicit_name, first_tab_title, workspace)
    return present(explicit_name) or present(first_tab_title) or present(workspace)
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

-- 明示名を store に設定する(純粋関数。store はテーブル)。value が "" か nil なら削除
function M.set_name(store, window_id, value)
    local key = tostring(window_id)
    if value == nil or value == "" then
        store[key] = nil
    else
        store[key] = value
    end
end

-- store から明示名を取る(純粋関数)。なければ nil
function M.get_name(store, window_id)
    if store == nil then return nil end
    return store[tostring(window_id)]
end

-- 明示名の置き場所(wezterm.GLOBAL.window_names)
local function names_store()
    if wezterm.GLOBAL.window_names == nil then
        wezterm.GLOBAL.window_names = {}
    end
    return wezterm.GLOBAL.window_names
end

local function workspace(window_id)
    local ok, ws = pcall(function() return wezterm.mux.get_window(window_id):get_workspace() end)
    if ok and present(ws) then return ws end
    ok, ws = pcall(function() return wezterm.mux.get_active_workspace() end)
    return ok and ws or nil
end

function M.setup()
    wezterm.on("format-window-title", function(tab, pane, tabs, panes, config)
        local first_tab_title = tabs and tabs[1] and tabs[1].tab_title or nil
        local explicit = M.get_name(wezterm.GLOBAL.window_names, tab.window_id)
        return M.resolve(explicit, first_tab_title, workspace(tab.window_id)) or DEFAULT_NAME
    end)
end

-- ウィンドウ名を変更するアクション(LEADER + ,)
function M.rename_action()
    return act.PromptInputLine({
        description = "(wezterm) Set window name (empty = reset):",
        action = wezterm.action_callback(function(window, pane, line)
            local v = M.normalize_input(line)
            if v == nil then return end
            local mw = window:mux_window()
            M.set_name(names_store(), mw:window_id(), v)
            -- 再描画のきっかけ(タイトル変更通知で format-window-title が呼び直される)。値は表示に使わない
            mw:set_title(v)
        end),
    })
end

return M
