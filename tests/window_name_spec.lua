-- luajit tests/window_name_spec.lua で実行する(wezterm モジュールはスタブ)
package.path = "./?.lua;" .. package.path
local handlers = {}
local mux_windows = {}
local active_workspace = "default"
package.loaded.wezterm = {
    action = setmetatable({}, { __index = function(_, k) return function(arg) return { k, arg } end end }),
    action_callback = function(f) return f end,
    on = function(name, f) handlers[name] = f end,
    mux = {
        get_window = function(id)
            local w = mux_windows[id]
            if not w then error("no window " .. tostring(id)) end
            return w
        end,
        get_active_workspace = function() return active_workspace end,
    },
}
local wn = require("window_name")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end

-- resolve: 優先順 ウィンドウ名 -> 最初のタブ名 -> ワークスペース名
check("resolve window title first", wn.resolve("my window", "task-1", "default") == "my window")
check("resolve first tab title second", wn.resolve(nil, "task-1", "default") == "task-1")
check("resolve workspace third", wn.resolve(nil, nil, "default") == "default")
check("resolve empty window title skipped", wn.resolve("", "task-1", "default") == "task-1")
check("resolve blank window title skipped", wn.resolve("   ", "task-1", "default") == "task-1")
check("resolve empty tab title skipped", wn.resolve(nil, "", "default") == "default")
check("resolve blank tab title skipped", wn.resolve("", " \t ", "default") == "default")
check("resolve trims value", wn.resolve("  my window  ", nil, nil) == "my window")
check("resolve none -> nil", wn.resolve(nil, nil, nil) == nil)
check("resolve all blank -> nil", wn.resolve("", "  ", "") == nil)

-- tab_label: タブ名があればタブ名、なければ pane タイトル
check("tab_label uses tab title", wn.tab_label("task-1", "zsh") == "task-1")
check("tab_label empty tab title -> pane", wn.tab_label("", "zsh") == "zsh")
check("tab_label blank tab title -> pane", wn.tab_label("  ", "zsh") == "zsh")
check("tab_label nil tab title -> pane", wn.tab_label(nil, "zsh") == "zsh")
check("tab_label both nil -> empty string", wn.tab_label(nil, nil) == "")

-- normalize_input: nil=変更なし / ""=消去 / それ以外は trim
check("normalize nil -> nil", wn.normalize_input(nil) == nil)
check("normalize empty -> empty", wn.normalize_input("") == "")
check("normalize blank -> empty", wn.normalize_input("  ") == "")
check("normalize trims", wn.normalize_input("  foo  ") == "foo")
check("normalize keeps inner spaces", wn.normalize_input(" a b ") == "a b")

-- setup: format-window-title ハンドラ
wn.setup()
local h = handlers["format-window-title"]
check("setup registers format-window-title", type(h) == "function")
local function mw(title, ws)
    return {
        get_title = function() return title end,
        get_workspace = function() return ws end,
    }
end
mux_windows[1] = mw("", "ws1")
check("handler uses tab.window_title", h({ window_id = 1, window_title = "named" }, nil, { { tab_title = "t" } }) == "named")
mux_windows[1] = mw("from mux", "ws1")
check("handler falls back to mux get_title", h({ window_id = 1 }, nil, { { tab_title = "t" } }) == "from mux")
mux_windows[1] = mw("", "ws1")
check("handler uses first tab title", h({ window_id = 1 }, nil, { { tab_title = "task-1" }, { tab_title = "x" } }) == "task-1")
check("handler uses workspace", h({ window_id = 1 }, nil, { { tab_title = "" } }) == "ws1")
active_workspace = "active-ws"
check("handler get_window error -> active workspace", h({ window_id = 99 }, nil, { { tab_title = "" } }) == "active-ws")
active_workspace = ""
check("handler nothing -> wezterm", h({ window_id = 99 }, nil, {}) == "wezterm")

-- rename_action: PromptInputLine と callback
local a = wn.rename_action()
check("rename_action is PromptInputLine", a[1] == "PromptInputLine")
local set_to = "untouched"
local window = { mux_window = function() return { set_title = function(_, v) set_to = v end } end }
a[2].action(window, nil, nil)
check("rename Esc -> no change", set_to == "untouched")
a[2].action(window, nil, "  foo  ")
check("rename sets trimmed title", set_to == "foo")
a[2].action(window, nil, "   ")
check("rename blank -> reset to empty", set_to == "")

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
