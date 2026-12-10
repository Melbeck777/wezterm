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

-- sidebar_split_target: サイドバーを差し込む pane(ADR 0007: top_level 分割は使わない)
local function pi(index, left, top, width, height, sidebar)
    return { index = index, left = left, top = top, width = width, height = height, sidebar = sidebar }
end
local t = agents.sidebar_split_target({ pi(0, 0, 0, 546, 142) })
check("split: single pane -> that pane, full height", t and t.index == 0 and t.full == true)
check("split: fraction = 28 / width", t and math.abs(t.fraction - 28 / 546) < 1e-9)
-- neovim のタブ: oil(左端・全高) | owner / 子
t = agents.sidebar_split_target({ pi(0, 0, 0, 217, 142), pi(1, 218, 0, 328, 70), pi(2, 218, 71, 328, 71) })
check("split: full-height left pane is split", t and t.index == 0 and t.full == true)
-- 左端の列が上下に分かれている(resume で作り直したタブ): 左上の pane だけ
t = agents.sidebar_split_target({ pi(0, 0, 0, 307, 70), pi(1, 0, 71, 307, 71), pi(2, 308, 0, 238, 142) })
check("split: stacked left column -> top-left pane, not full", t and t.index == 0 and t.full == false)
-- 並び順に依らず左上を選ぶ
t = agents.sidebar_split_target({ pi(0, 308, 0, 238, 142), pi(1, 0, 71, 307, 71), pi(2, 0, 0, 307, 70) })
check("split: picks top-left regardless of order", t and t.index == 2)
-- 割合は 0.05〜0.5 に収める(狭い pane でも半分まで)
t = agents.sidebar_split_target({ pi(0, 0, 0, 40, 30) })
check("split: fraction capped at 0.5", t and t.fraction == 0.5)
t = agents.sidebar_split_target({ pi(0, 0, 0, 1000, 30) })
check("split: fraction at least 0.05", t and t.fraction == 0.05)
check("split: no panes -> nil", agents.sidebar_split_target({}) == nil)

-- sidebar_width_fix: 28 列へ戻す操作(リサイズでサイドバーが広がったとき)
local f = agents.sidebar_width_fix({ pi(0, 0, 0, 170, 142, true), pi(1, 171, 0, 375, 142) }, 28)
check("fix: wide sidebar -> Left by 142", f and f.sidebar_index == 0 and f.direction == "Left" and f.amount == 142)
f = agents.sidebar_width_fix({ pi(0, 0, 0, 10, 142, true), pi(1, 11, 0, 535, 142) }, 28)
check("fix: narrow sidebar -> Right by 18", f and f.direction == "Right" and f.amount == 18)
check("fix: 28 -> nil", agents.sidebar_width_fix({ pi(0, 0, 0, 28, 142, true), pi(1, 29, 0, 517, 142) }, 28) == nil)
check("fix: 29 (±1) -> nil", agents.sidebar_width_fix({ pi(0, 0, 0, 29, 142, true), pi(1, 30, 0, 516, 142) }, 28) == nil)
check("fix: 27 (±1) -> nil", agents.sidebar_width_fix({ pi(0, 0, 0, 27, 142, true), pi(1, 28, 0, 518, 142) }, 28) == nil)
-- サイドバーが 2 番目以降に並んでいても index を返す
f = agents.sidebar_width_fix({ pi(0, 40, 0, 506, 142), pi(1, 0, 0, 39, 142, true) }, 28)
check("fix: sidebar index from info", f and f.sidebar_index == 1 and f.amount == 11)
-- 狭いウィンドウ: 隣との合計の半分まで
f = agents.sidebar_width_fix({ pi(0, 0, 0, 30, 40, true), pi(1, 31, 0, 19, 40) }, 28)
check("fix: small window -> at most half", f and f.direction == "Left" and f.amount == 6)
-- 左上だけのサイドバー: 隣(同じ行の右の pane)との合計で考える
f = agents.sidebar_width_fix({ pi(0, 0, 0, 60, 70, true), pi(1, 61, 0, 246, 70), pi(2, 0, 71, 307, 71), pi(3, 308, 0, 238, 142) }, 28)
check("fix: partial sidebar -> Left by 32", f and f.direction == "Left" and f.amount == 32)
check("fix: no sidebar -> nil", agents.sidebar_width_fix({ pi(0, 0, 0, 546, 142) }, 28) == nil)

-- tab_overflow: pane の合計幅がタブの幅を超えている列数(WezTerm の top_level 分割で起きたずれ)
check("overflow: 574 on 546 -> 28", agents.tab_overflow({ pi(0, 0, 0, 39, 142, true), pi(1, 40, 0, 217, 142), pi(2, 258, 0, 316, 142) }, 546) == 28)
check("overflow: fits -> 0", agents.tab_overflow({ pi(0, 0, 0, 28, 142, true), pi(1, 29, 0, 517, 142) }, 546) == 0)
check("overflow: narrower -> 0", agents.tab_overflow({ pi(0, 0, 0, 28, 142, true), pi(1, 29, 0, 500, 142) }, 546) == 0)

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
