-- luajit tests/window_name_spec.lua で実行する(wezterm モジュールは tests/stub.lua のスタブ)
package.path = "./?.lua;" .. package.path
local wezterm = dofile("tests/stub.lua")
local handlers = {}
local mux_windows = {}
local active_workspace = "default"
wezterm.on = function(name, f) handlers[name] = f end
wezterm.mux = {
    get_window = function(id)
        local w = mux_windows[id]
        if not w then error("no window " .. tostring(id)) end
        return w
    end,
    get_active_workspace = function() return active_workspace end,
}
-- wezterm.format: Text だけをつなぎ、色の指定は "<fg=色>" として残す(検証用)
wezterm.format = function(cells)
    local out = {}
    for _, c in ipairs(cells) do
        if type(c) == "table" and c.Text then table.insert(out, c.Text)
        elseif type(c) == "table" and c.Foreground then table.insert(out, "<fg=" .. c.Foreground.Color .. ">")
        elseif c == "ResetAttributes" then table.insert(out, "<reset>") end
    end
    return table.concat(out)
end
package.loaded.wezterm = wezterm
local wn = require("window_name")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end

-- resolve: 優先順 明示名 -> 最初のタブ名 -> ワークスペース名
check("resolve explicit name first", wn.resolve("my window", "task-1", "default") == "my window")
check("resolve first tab title second", wn.resolve(nil, "task-1", "default") == "task-1")
check("resolve workspace third", wn.resolve(nil, nil, "default") == "default")
check("resolve empty explicit skipped", wn.resolve("", "task-1", "default") == "task-1")
check("resolve blank explicit skipped", wn.resolve("   ", "task-1", "default") == "task-1")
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

-- set_name / get_name: キーは tostring(window_id)、"" で削除
local store = {}
wn.set_name(store, 3, "foo")
check("set_name stores by string key", store["3"] == "foo")
check("get_name reads by number id", wn.get_name(store, 3) == "foo")
check("get_name reads by string id", wn.get_name(store, "3") == "foo")
wn.set_name(store, 3, "bar")
check("set_name overwrites", wn.get_name(store, 3) == "bar")
wn.set_name(store, 4, "other")
wn.set_name(store, 3, "")
check("set_name empty deletes", store["3"] == nil and wn.get_name(store, 3) == nil)
check("set_name empty keeps other windows", wn.get_name(store, 4) == "other")
check("get_name missing -> nil", wn.get_name(store, 99) == nil)
check("get_name nil store -> nil", wn.get_name(nil, 1) == nil)

-- setup: format-window-title ハンドラ
wn.setup()
local h = handlers["format-window-title"]
check("setup registers format-window-title", type(h) == "function")
local function mw(id, title, ws)
    local w = { title = title }
    w.window_id = function() return id end
    w.get_title = function() return w.title end
    w.get_workspace = function() return ws end
    w.set_title = function(self, v) self.title = v end
    return w
end
mux_windows[1] = mw(1, "agents", "ws1")
wezterm.GLOBAL.window_names = nil
check("handler works without GLOBAL.window_names", h({ window_id = 1, window_title = "agents" }, nil, { { tab_title = "task-1" } }) == "task-1")
wezterm.GLOBAL.window_names = {}
check("handler ignores tab.window_title (tab title)", h({ window_id = 1, window_title = "agents" }, nil, { { tab_title = "task-1" } }) == "task-1")
check("handler ignores tab.window_title (workspace)", h({ window_id = 1, window_title = "agents" }, nil, { { tab_title = "" } }) == "ws1")
wezterm.GLOBAL.window_names["1"] = "named"
check("handler uses GLOBAL explicit name", h({ window_id = 1, window_title = "agents" }, nil, { { tab_title = "task-1" } }) == "named")
check("handler GLOBAL is per window", h({ window_id = 2, window_title = "agents" }, nil, { { tab_title = "task-2" } }) == "task-2")
wezterm.GLOBAL.window_names = {}
check("handler uses first tab title", h({ window_id = 1 }, nil, { { tab_title = "task-1" }, { tab_title = "x" } }) == "task-1")
active_workspace = "active-ws"
check("handler get_window error -> active workspace", h({ window_id = 99 }, nil, { { tab_title = "" } }) == "active-ws")
active_workspace = ""
check("handler nothing -> wezterm", h({ window_id = 99, window_title = "agents" }, nil, {}) == "wezterm")

-- rename_action: PromptInputLine と callback(GLOBAL を更新し、再描画用に set_title も呼ぶ)
local a = wn.rename_action()
check("rename_action is PromptInputLine", a.name == "PromptInputLine")
check("rename_action description", a.args.description == "(wezterm) Set window name (empty = reset):")
local cb = a.args.action.fn
local m5 = mw(5, "agents", "ws5")
local set_calls = 0
local orig_set = m5.set_title
m5.set_title = function(self, v) set_calls = set_calls + 1; orig_set(self, v) end
local window = { mux_window = function() return m5 end }
wezterm.GLOBAL.window_names = nil
cb(window, nil, nil)
check("rename Esc -> no GLOBAL change", wezterm.GLOBAL.window_names == nil or wezterm.GLOBAL.window_names["5"] == nil)
check("rename Esc -> no set_title", set_calls == 0)
cb(window, nil, "  foo  ")
check("rename stores trimmed name in GLOBAL", wezterm.GLOBAL.window_names["5"] == "foo")
check("rename calls set_title", set_calls == 1 and m5.title == "foo")
mux_windows[5] = m5
m5.title = "zsh" -- pane の OSC 2 で MuxWindow のタイトルが上書きされても
check("name survives OSC 2 overwrite", h({ window_id = 5, window_title = "zsh" }, nil, { { tab_title = "task-5" } }) == "foo")
cb(window, nil, "   ")
check("rename blank -> deletes GLOBAL name", wezterm.GLOBAL.window_names["5"] == nil)
check("rename blank -> set_title called", set_calls == 2 and m5.title == "")
check("after reset handler falls back to tab title", h({ window_id = 5, window_title = "zsh" }, nil, { { tab_title = "task-5" } }) == "task-5")

-- status_label: フルスクリーン時だけ " 名前 │ "
check("status_label normal -> empty", wn.status_label("foo", false) == "")
check("status_label nil full -> empty", wn.status_label("foo", nil) == "")
check("status_label full screen -> name", wn.status_label("foo", true) == " foo │ ")

-- display_name: タイトルバーと left status の共通の決め方
wezterm.GLOBAL.window_names = { ["7"] = "seven" }
check("display_name explicit", wn.display_name(7, "task-7", "ws") == "seven")
check("display_name tab title", wn.display_name(8, "task-8", "ws") == "task-8")
check("display_name workspace", wn.display_name(8, " ", "ws") == "ws")
check("display_name default", wn.display_name(8, nil, nil) == "wezterm")
wezterm.GLOBAL.window_names = nil
check("display_name without GLOBAL", wn.display_name(7, nil, "ws") == "ws")

-- left_status: GUI window(スタブ)のフルスクリーン判定で切り替わる
local function gui(id, full, tab_title, ws, opts)
    opts = opts or {}
    local m = mw(id, "agents", "mux-ws")
    m.tabs = function()
        if opts.tabs_error then error("tabs failed") end
        return { { get_title = function() return tab_title end } }
    end
    return {
        get_dimensions = function() return { is_full_screen = full } end,
        mux_window = function() return m end,
        active_workspace = function() return ws end,
    }
end
wezterm.GLOBAL.window_names = {}
check("left_status normal -> empty", wn.left_status(gui(10, false, "task-10", "ws10")) == "")
local ls = wn.left_status(gui(10, true, "task-10", "ws10"))
check("left_status full screen shows tab title", ls:find(" task-10 │ ", 1, true) ~= nil)
check("left_status uses grey color", ls:find("<fg=#7a8288>", 1, true) == 1)
check("left_status resets attributes", ls:sub(-7) == "<reset>")
wezterm.GLOBAL.window_names["10"] = "named10"
check("left_status uses GLOBAL explicit name", wn.left_status(gui(10, true, "task-10", "ws10")):find(" named10 │ ", 1, true) ~= nil)
check("left_status ignores mux title", wn.left_status(gui(11, true, "", "ws11")):find(" ws11 │ ", 1, true) ~= nil)
check("left_status tabs error -> workspace", wn.left_status(gui(11, true, "task-11", "ws11", { tabs_error = true })):find(" ws11 │ ", 1, true) ~= nil)
check("left_status nothing -> wezterm", wn.left_status(gui(11, true, nil, nil)):find(" wezterm │ ", 1, true) ~= nil)
check("left_status get_dimensions error -> empty", wn.left_status({ get_dimensions = function() error("x") end }) == "")
check("left_status is_full_screen nil -> empty", wn.left_status({ get_dimensions = function() return {} end }) == "")

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
