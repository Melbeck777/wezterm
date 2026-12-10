-- luajit tests/agents_spec.lua で実行する(wezterm モジュールはスタブ)
package.path = "./?.lua;" .. package.path
local glyph = setmetatable({}, { __index = function(_, k) return "[" .. k .. "]" end })
package.loaded.wezterm = {
    home_dir = "/tmp/home",
    config_dir = "/tmp/cfg",
    executable_dir = "/tmp/bin",
    GLOBAL = {},
    nerdfonts = glyph,
    action = setmetatable({}, { __index = function() return function() end end }),
    truncate_right = function(s, n) return s:sub(1, n) end,
    on = function() end,
}
local agents = require("agents")
local tree = require("sidebar_tree")
tree.ORCH_PATH = "/nonexistent/.orchestra.json" -- 実ファイルを読まない

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end
local function strip(s) return (s:gsub("\27%[[%d;]*m", "")) end
local function has(s, needle) return s:find(needle, 1, true) ~= nil end

-- parse_state: hooks の値
check("parse running", agents.parse_state("running:100") == "running")
check("parse idle", agents.parse_state("idle:100") == "idle")
check("parse since", select(2, agents.parse_state("done:123")) == 123)
check("parse ended -> nil(一覧から外す)", agents.parse_state("ended:100") == nil)
check("parse broken -> unknown", agents.parse_state("xyz") == "unknown")
check("parse unknown state -> unknown", agents.parse_state("foo:1") == "unknown")

-- title_state: hooks 未登録時のフォールバック
check("title ✳ -> idle", agents.title_state("✳ Raycast アップグレード") == "idle")
check("title ◑ -> running", agents.title_state("◑ WezTerm AIセッション") == "running")
check("title braille -> running", agents.title_state("⠋ working") == "running")
check("title nvim -> nil", agents.title_state("questions.md - Nvim") == nil)
check("title empty -> nil", agents.title_state("") == nil)

-- elapsed: 分単位
check("elapsed <1m", agents.elapsed(100, 130) == "<1m")
check("elapsed 2m", agents.elapsed(100, 220) == "2m")
check("elapsed 1h05m", agents.elapsed(0, 3900) == "1h05m")
check("elapsed nil", agents.elapsed(nil) == "")

-- render_sidebar: タブ → owner → 子の木(ADR-0009)
local empty_idx = tree.index(nil)
local out = strip(agents.render_sidebar({}, 28, nil, empty_idx))
check("empty shows count 0", has(out, "AI SESSIONS 0"))
check("empty shows placeholder", has(out, "(セッションなし)"))
check("empty shows no attention", has(out, "対応待ちなし"))

local now = 10000
local function item(t)
    t.name = t.name or "claude"
    t.workspace = t.workspace or "default"
    t.window_index = t.window_index or 1
    return t
end
local items = {
    item({ state = "running", since = now - 5,   dir = "wezterm", tab_index = 1, tab_title = "wezterm/owner", pane_id = 3,  title = "◐ owner", pos = 1 }),
    item({ state = "waiting", since = now - 120, dir = "wt",      tab_index = 1, tab_title = "wezterm/owner", pane_id = 15, title = "✳ sidebar-order", pos = 3 }),
    item({ state = "running", since = now - 5,   dir = "wt",      tab_index = 1, tab_title = "wezterm/owner", pane_id = 5,  title = "◐ x", pos = 2 }),
    item({ state = "done",    since = now - 30,  dir = "neovim",  tab_index = 2, tab_title = "",              pane_id = 40, title = "✳ coverage を直す", pos = 1 }),
    item({ state = "idle",    since = now - 600, dir = "zaim",    tab_index = 3, tab_title = "zaim-to-notion/fetch", pane_id = 55, title = "✳ fetch", pos = 1 }),
    item({ state = "idle",    since = now - 600, dir = "a-very-long-directory-name-here", tab_index = 4, tab_title = "", pane_id = 70, title = "", pos = 1 }),
}
local idx = tree.index({
    owners = { wezterm = { pane_id = 3 } },
    tasks = { ["wezterm/sidebar-overflow"] = { pane_id = 5 }, ["wezterm/sidebar-order"] = { pane_id = 15 },
        ["zaim-to-notion/fetch"] = { pane_id = 55 } },
})
out = strip(agents.render_sidebar(items, 28, now, idx))
check("count", has(out, "AI SESSIONS 6"))
check("attention count = waiting + done", has(out, "対応待ち 2 件"))
check("tab heading with number", has(out, " 1 wezterm/owner"))
check("owner row", has(out, "  [md_progress_clock] owner"))
check("child with tree line", has(out, "   ├ [md_progress_clock] sidebar-overflow"))
check("last child with └ and elapsed", has(out, "   └ [md_bell_ring] sidebar-order 2m"))
check("free pane uses session name", has(out, "[md_check_circle] coverage を直す"))
check("heading falls back to first row name", has(out, " 2 coverage を直す"))
check("task tab", has(out, " 3 zaim-to-notion/fetch"))
check("no state label in rows", not has(out, "入力待ち 2m"))
-- 並び: owner → overflow(pos 2)→ order(pos 3)。状態で入れ替わらない
local a, b, c = out:find("owner\n", 1, true), out:find("sidebar-overflow", 1, true), out:find("sidebar-order", 1, true)
check("tab order kept (owner, overflow, order)", a and b and c and a < b and b < c)
-- 表示幅(アイコンのスタブ "[名前]" は 1 桁、ASCII は 1 桁、それ以外は 2 桁として数える)
local function cols(line)
    line = line:gsub("%[[%w_]+%]", "X")
    local n = 0
    for ch in line:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + (#ch == 1 and 1 or 2) end
    return n
end
local saw_long = false
for line in out:gmatch("[^\n]+") do
    if has(line, "a-very-long") then saw_long = true; check("long name truncated within width", cols(line) <= 28) end
end
check("long name row exists", saw_long)
-- 状態が変わっても順番は同じ
items[3].state = "waiting"
local out2 = strip(agents.render_sidebar(items, 28, now, idx))
check("state change keeps order", out2:find("sidebar-overflow", 1, true) < out2:find("sidebar-order", 1, true))
items[3].state = "running"
-- 同じ入力なら同じ出力(=再描画しない)
check("deterministic", agents.render_sidebar(items, 28, now, idx) == agents.render_sidebar(items, 28, now, idx))

-- 優先順位があるタブが上(ADR-0010)
local pidx = tree.index({ owners = { wezterm = { pane_id = 3 } }, tasks = { ["zaim-to-notion/fetch"] = { pane_id = 55 } },
    priority = { ["zaim-to-notion"] = 1, wezterm = 2 } })
out = strip(agents.render_sidebar(items, 28, now, pidx))
check("priority order", out:find(" 3 zaim-to-notion/fetch", 1, true) < out:find(" 1 wezterm/owner", 1, true))
check("no priority after", out:find(" 1 wezterm/owner", 1, true) < out:find(" 2 coverage", 1, true))

items[4].workspace = "work"
out = strip(agents.render_sidebar(items, 28, now, idx))
check("multi workspace shown", has(out, "work:2 "))

-- by_attention: 入力待ち → 完了 → 実行中 → 待機、同じ状態は長く待たせている順
local att = agents.by_attention({
    { state = "idle", since = 1, pane_id = 1 }, { state = "running", since = 1, pane_id = 2 },
    { state = "done", since = 5, pane_id = 3 }, { state = "waiting", since = 9, pane_id = 4 },
    { state = "waiting", since = 2, pane_id = 5 },
})
check("by_attention order", att[1].pane_id == 5 and att[2].pane_id == 4 and att[3].pane_id == 3 and att[4].pane_id == 2 and att[5].pane_id == 1)

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
