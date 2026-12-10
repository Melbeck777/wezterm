-- luajit tests/sidebar_tree_spec.lua で実行する(wezterm モジュールは tests/stub.lua のスタブ)
package.path = "./?.lua;" .. package.path
local wezterm = dofile("tests/stub.lua")
package.loaded.wezterm = wezterm
local tree = require("sidebar_tree")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end

-- index: .orchestra.json の表 → pane_id の対応・優先順位
local idx = tree.index({
    max_parallel = 5,
    tasks = {
        ["wezterm/sidebar-order"] = { pane_id = 15 },
        ["wezterm/window-name"] = { pane_id = nil, done = true },
        ["neovim/coverage"] = { pane_id = 7.0 },
        broken = "x",
    },
    owners = { wezterm = { pane_id = 3 }, neovim = { pane_id = "6" }, bad = { pane_id = "abc" } },
    priority = { wezterm = 1, neovim = "high" },
    log = {},
})
check("index task", idx.panes["15"].id == "wezterm/sidebar-order")
check("index float pane id", idx.panes["7"].id == "neovim/coverage")
check("index owner", idx.panes["3"].owner == "wezterm" and idx.panes["3"].id == "wezterm/owner")
check("index owner string pane id", idx.panes["6"].owner == "neovim")
check("index skips nil pane id", next(idx.panes, nil) ~= nil and idx.panes["nil"] == nil)
check("index skips broken owner", idx.panes["abc"] == nil)
check("index priority number", idx.priority.wezterm == 1)
check("index priority ignores non-number", idx.priority.neovim == nil)
check("index nil -> empty", next(tree.index(nil).panes) == nil)
check("index string -> empty", next(tree.index("x").panes) == nil)
-- 同じ pane が owner とタスク両方にあれば owner
local both = tree.index({ tasks = { ["a/b"] = { pane_id = 1 } }, owners = { a = { pane_id = 1 } } })
check("owner wins over task", both.panes["1"].owner == "a")

-- load: 5 秒に 1 回、変わったときだけ解析。読めない・壊れているときは前回の値
tree.reset_cache()
local reads, parses = 0, 0
local content = '{"owners":{"p":{"pane_id":1}}}'
local function read() reads = reads + 1; return content end
local function parse(s)
    parses = parses + 1
    if s == "BROKEN" then error("bad json") end
    if s:find('"p"', 1, true) then return { owners = { p = { pane_id = 1 } } } end
    return { owners = { q = { pane_id = 2 } } }
end
local r = tree.load(100, read, parse)
check("load first read", reads == 1 and parses == 1 and r.panes["1"].owner == "p")
tree.load(103, read, parse)
check("load throttled within READ_SEC", reads == 1)
tree.load(105, read, parse)
check("load reads again after READ_SEC", reads == 2)
check("load skips parse when unchanged", parses == 1)
content = "BROKEN"
r = tree.load(110, read, parse)
check("load keeps previous on broken json", r.panes["1"].owner == "p")
content = '{"owners":{"q":{"pane_id":2}}}'
r = tree.load(115, read, parse)
check("load picks up change", r.panes["2"] and r.panes["2"].owner == "q" and r.panes["1"] == nil)
r = tree.load(120, function() return nil end, parse)
check("load keeps previous when file missing", r.panes["2"].owner == "q")
r = tree.load(125, function() error("io") end, parse)
check("load keeps previous on read error", r.panes["2"].owner == "q")
tree.reset_cache()

-- 名前
check("project_of", tree.project_of("wezterm/sidebar-order") == "wezterm")
check("project_of no slash", tree.project_of("zsh") == nil)
check("project_of nil", tree.project_of(nil) == nil)
check("project_of trailing slash", tree.project_of("a/") == nil)
check("short_name", tree.short_name("neovim/coverage") == "coverage")
check("short_name nested", tree.short_name("a/b/c") == "b/c")
check("short_name plain", tree.short_name("zsh") == "zsh")
check("session_name ✳", tree.session_name("✳ サイドバーの並べ替え") == "サイドバーの並べ替え")
check("session_name spinner", tree.session_name("◐ fix tests") == "fix tests")
check("session_name braille", tree.session_name("⠋ working") == "working")
check("session_name middle dot", tree.session_name("· thinking") == "thinking")
check("session_name plain", tree.session_name("questions.md - Nvim") == "questions.md - Nvim")
check("session_name japanese first", tree.session_name("日本語 タイトル") == "日本語 タイトル")
check("session_name only glyph", tree.session_name("✳ ") == nil)
check("session_name empty", tree.session_name("") == nil)
check("session_name nil", tree.session_name(nil) == nil)

-- build: タブ → owner → 子
local function it(t) t.state = t.state or "idle"; t.window_index = t.window_index or 1; return t end
local items = {
    it({ pane_id = 20, tab_index = 2, tab_title = "", title = "✳ 手で開いた", dir = "dotfiles", pos = 1 }),
    it({ pane_id = 15, tab_index = 1, tab_title = "wezterm/owner", title = "✳ x", pos = 3 }),
    it({ pane_id = 3,  tab_index = 1, tab_title = "wezterm/owner", title = "✳ owner", pos = 1 }),
    it({ pane_id = 5,  tab_index = 1, tab_title = "wezterm/owner", title = "◐ y", pos = 2 }),
    it({ pane_id = 9,  tab_index = 1, tab_title = "wezterm/owner", title = "", dir = "tmp", pos = 4 }),
    it({ pane_id = 55, tab_index = 3, tab_title = "", title = "✳ fetch", pos = 1 }),
}
local ix = tree.index({
    owners = { wezterm = { pane_id = 3 } },
    tasks = { ["wezterm/a"] = { pane_id = 5 }, ["wezterm/b"] = { pane_id = 15 }, ["zaim/fetch"] = { pane_id = 55 } },
})
local g = tree.build(items, ix)
check("groups by tab", #g == 3)
check("group order by tab index", g[1].tab_index == 1 and g[2].tab_index == 2 and g[3].tab_index == 3)
local rows = g[1].rows
check("owner first", rows[1].kind == "owner" and rows[1].name == "owner" and rows[1].depth == 0)
check("children by pane position", rows[2].name == "a" and rows[3].name == "b")
check("children depth 1", rows[2].depth == 1 and rows[3].depth == 1)
check("last child marked", rows[3].last == true and not rows[2].last)
check("free pane in owner tab after children", rows[4].kind == "free" and rows[4].depth == 0 and rows[4].name == "tmp")
check("owner tab project", g[1].project == "wezterm" and g[1].title == "wezterm/owner")
check("free tab title falls back to session name", g[2].title == "手で開いた" and g[2].rows[1].kind == "free")
check("task tab without tab title uses task id", g[3].title == "zaim/fetch" and g[3].rows[1].kind == "task")
check("task tab project", g[3].project == "zaim")
check("no index -> all free", tree.build(items, nil)[1].rows[1].kind == "free")

-- 優先順位(ADR-0010): あり(小さい順)→ なし(タブ番号順)
ix.priority = { zaim = 1, wezterm = 2 }
g = tree.build(items, ix)
check("priority first", g[1].project == "zaim" and g[2].project == "wezterm" and g[3].tab_index == 2)
-- タブ名からプロジェクトを取る
local g2 = tree.build({ it({ pane_id = 1, tab_index = 1, tab_title = "neovim/coverage", title = "✳ z", pos = 1 }),
    it({ pane_id = 2, tab_index = 2, tab_title = "", title = "✳ w", pos = 1 }) }, tree.index({ priority = { neovim = 1 } }))
check("project from tab title", g2[1].project == "neovim" and g2[1].prio == 1)
-- 状態が変わっても並びは同じ
items[4].state = "waiting"
g = tree.build(items, ix)
check("state does not reorder", g[2].rows[2].name == "a")
-- ウィンドウが複数: ウィンドウ順 → タブ番号順
local g3 = tree.build({ it({ pane_id = 1, tab_index = 1, window_index = 2, title = "✳ w2", pos = 1 }),
    it({ pane_id = 2, tab_index = 2, window_index = 1, title = "✳ w1", pos = 1 }) }, nil)
check("window order first", g3[1].window_index == 1 and g3[2].window_index == 2)

-- flatten: 表示順の 1 列
local flat = tree.flatten(tree.build(items, ix))
check("flatten order", flat[1].name == "fetch" and flat[2].name == "owner" and flat[3].name == "a")
check("flatten keeps group", flat[2].group.title == "wezterm/owner")

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
