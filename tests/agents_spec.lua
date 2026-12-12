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
local function pi(index, left, top, width, height, sidebar, id)
    return { index = index, left = left, top = top, width = width, height = height, sidebar = sidebar, id = id or (100 + index) }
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

-- sidebar_width_plan: 28 列へ戻す手順(ADR 0007)
local function one(steps, index, dir, amount)
    return steps ~= nil and #steps == 1 and steps[1].index == index and steps[1].direction == dir and steps[1].amount == amount
end
local function two(steps, i1, d1, a1, i2, d2, a2)
    return steps ~= nil and #steps == 2
        and steps[1].index == i1 and steps[1].direction == d1 and steps[1].amount == a1
        and steps[2].index == i2 and steps[2].direction == d2 and steps[2].amount == a2
end
local plan = agents.sidebar_width_plan
-- タブ直下・右側が 1 枚
check("plan: wide sidebar -> Left 142", one(plan({ pi(0, 0, 0, 170, 142, true), pi(1, 171, 0, 375, 142) }, 28), 0, "Left", 142))
check("plan: narrow sidebar -> Right 18", one(plan({ pi(0, 0, 0, 10, 142, true), pi(1, 11, 0, 535, 142) }, 28), 0, "Right", 18))
check("plan: 28 -> nil", plan({ pi(0, 0, 0, 28, 142, true), pi(1, 29, 0, 517, 142) }, 28) == nil)
check("plan: 29 (±1) -> nil", plan({ pi(0, 0, 0, 29, 142, true), pi(1, 30, 0, 516, 142) }, 28) == nil)
check("plan: 27 (±1) -> nil", plan({ pi(0, 0, 0, 27, 142, true), pi(1, 28, 0, 518, 142) }, 28) == nil)
check("plan: sidebar index from info", one(plan({ pi(0, 40, 0, 506, 142), pi(1, 0, 0, 39, 142, true) }, 28), 1, "Left", 11))
check("plan: small window -> at most half", one(plan({ pi(0, 0, 0, 30, 40, true), pi(1, 31, 0, 19, 40) }, 28), 0, "Left", 6))
-- 右側が縦に積んだ 1 列(オーナーと子): サイドバーだけ動かす
check("plan: stacked single column -> sidebar only",
    one(plan({ pi(0, 0, 0, 170, 142, true), pi(1, 171, 0, 375, 70), pi(2, 171, 71, 375, 71) }, 28), 0, "Left", 142))
-- 不具合の配置: サイドバー | 左列(上下に分割)| 右列。最大化した直後(WezTerm がサイドバーと左列に半分ずつ配った)
--   サイドバーを 138 縮め(増えた分は右列へ行く)、左列の境目を 138 右へ動かして左列へ寄せる
local grown = { pi(0, 0, 0, 166, 142, true), pi(1, 167, 0, 184, 62), pi(2, 167, 63, 184, 79), pi(3, 352, 0, 46, 142) }
check("plan: 2 columns, grown -> sidebar Left 138 + left column Right 138", two(plan(grown, 28), 0, "Left", 138, 1, "Right", 138))
-- 元に戻した直後(サイドバーが 1 列まで縮み、左列が残りを受け持った): 先に左列の境目を 27 左へ(右列が一時的に広がる)、
--   次にサイドバーを 27 広げる(右列から戻る)。どの手でも右列は狭くならない
local shrunk = { pi(0, 0, 0, 1, 24, true), pi(1, 2, 0, 89, 12), pi(2, 2, 13, 89, 11), pi(3, 92, 0, 46, 24) }
check("plan: 2 columns, shrunk -> left column Left 27 + sidebar Right 27", two(plan(shrunk, 28), 1, "Left", 27, 0, "Right", 27))
-- 2026-12-11 22:20 の不具合: 右列が 25 列と狭いと、以前は「1 手目で右列が潰れる」として直さず、サイドバーが 1 列のまま残った
--   (sidebar-focus の子の測定: 1:28 0:25 3:25 2:25 → 最大化 1:28 0:583 2:25 → 元に戻す 1:1 0:52 2:25)
local restored = { pi(0, 0, 0, 1, 40, true), pi(1, 2, 0, 52, 20), pi(2, 2, 21, 52, 19), pi(3, 55, 0, 25, 40) }
check("plan: narrow right column after restore -> left column Left 27 + sidebar Right 27",
    two(plan(restored, 28), 1, "Left", 27, 0, "Right", 27))
check("plan: narrow right column (1 pane) -> fixed",
    two(plan({ pi(0, 0, 0, 1, 24, true), pi(1, 2, 0, 100, 24), pi(2, 103, 0, 20, 24) }, 28), 1, "Left", 27, 0, "Right", 27))
-- 最大化した直後で右列が 25 列: 先にサイドバーを縮め(右列が一時的に広がる)、次に左列の境目を右へ
check("plan: narrow right column after maximize -> sidebar Left + left column Right",
    two(plan({ pi(0, 0, 0, 300, 90, true), pi(1, 301, 0, 311, 45), pi(2, 301, 46, 311, 44), pi(3, 613, 0, 25, 90) }, 28),
        0, "Left", 272, 1, "Right", 272))
-- 左列が狭くて潰れる -> 直さない
check("plan: collapsed left column -> nil (直さない)",
    plan({ pi(0, 0, 0, 1, 24, true), pi(1, 2, 0, 1, 12), pi(2, 2, 13, 1, 11), pi(3, 4, 0, 134, 24) }, 28) == nil)
-- 左列の中が横に割れていても、全幅の pane があればそこから動かす
check("plan: left column with full-width pane below",
    two(plan({ pi(0, 0, 0, 100, 142, true), pi(1, 101, 0, 50, 70), pi(2, 152, 0, 50, 70), pi(3, 101, 71, 101, 71),
        pi(4, 203, 0, 200, 142) }, 28), 0, "Left", 72, 3, "Right", 72))
-- 左列に全幅の pane が無い(上下とも横に割れて境目がずれている) -> 直さない
check("plan: left column without full-width pane -> nil",
    plan({ pi(0, 0, 0, 100, 142, true), pi(1, 101, 0, 50, 70), pi(2, 152, 0, 50, 70), pi(3, 101, 71, 30, 71),
        pi(4, 132, 71, 70, 71), pi(5, 203, 0, 200, 142) }, 28) == nil)
-- 3 列以上は分割の入れ子が形から分からない(左寄りだと 2 列目が細る) -> 直さない
check("plan: 3 columns -> nil",
    plan({ pi(0, 0, 0, 100, 142, true), pi(1, 101, 0, 100, 142), pi(2, 202, 0, 100, 142), pi(3, 303, 0, 100, 142) }, 28) == nil)
check("plan: 3 columns shrunk -> nil",
    plan({ pi(0, 0, 0, 1, 40, true), pi(1, 2, 0, 100, 40), pi(2, 103, 0, 20, 40), pi(3, 124, 0, 40, 40) }, 28) == nil)
-- タブ直下でないのに記録が無い(左上だけのサイドバー) -> 直さない
check("plan: partial sidebar without meta -> nil",
    plan({ pi(0, 0, 0, 60, 70, true), pi(1, 61, 0, 246, 70), pi(2, 0, 71, 307, 71), pi(3, 308, 0, 238, 142) }, 28) == nil)
-- 左端の pane を割って作ったサイドバー(nested): 割った pane が 1 枚のまま隣にあれば、サイドバーだけ動かす
local nested = { nested = true, sibling = 11 }
check("plan: nested -> sidebar only",
    one(plan({ pi(0, 0, 0, 60, 70, true, 20), pi(1, 61, 0, 246, 70, nil, 11), pi(2, 0, 71, 307, 71, nil, 12),
        pi(3, 308, 0, 238, 142, nil, 13) }, 28, nested), 0, "Left", 32))
check("plan: nested, sibling split right afterwards -> nil",
    plan({ pi(0, 0, 0, 60, 70, true, 20), pi(1, 61, 0, 120, 70, nil, 11), pi(2, 182, 0, 125, 70, nil, 25),
        pi(3, 0, 71, 307, 71, nil, 12), pi(4, 308, 0, 238, 142, nil, 13) }, 28, nested) == nil)
check("plan: nested, sibling height changed -> nil",
    plan({ pi(0, 0, 0, 60, 70, true, 20), pi(1, 61, 0, 246, 35, nil, 11), pi(2, 61, 36, 246, 34, nil, 26),
        pi(3, 0, 71, 307, 71, nil, 12), pi(4, 308, 0, 238, 142, nil, 13) }, 28, nested) == nil)
check("plan: nested, sibling gone -> nil",
    plan({ pi(0, 0, 0, 60, 142, true, 20), pi(1, 61, 0, 246, 142, nil, 30) }, 28, nested) == nil)
check("plan: no sidebar -> nil", plan({ pi(0, 0, 0, 546, 142) }, 28) == nil)

-- tab_overflow: pane の合計幅がタブの幅を超えている列数(WezTerm の top_level 分割で起きたずれ)
check("overflow: 574 on 546 -> 28", agents.tab_overflow({ pi(0, 0, 0, 39, 142, true), pi(1, 40, 0, 217, 142), pi(2, 258, 0, 316, 142) }, 546) == 28)
check("overflow: fits -> 0", agents.tab_overflow({ pi(0, 0, 0, 28, 142, true), pi(1, 29, 0, 517, 142) }, 546) == 0)
check("overflow: narrower -> 0", agents.tab_overflow({ pi(0, 0, 0, 28, 142, true), pi(1, 29, 0, 500, 142) }, 546) == 0)

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end

-- サイドバーの作り直しの間引き(すぐ終了するサイドバーを作り続けて画面がちらつくのを防ぐ)
local allowed = agents.sidebar_create_allowed
check("create: no history -> allowed", (allowed(nil, 100)))
check("create: 2 recent -> allowed", (allowed({ 95, 99 }, 100)))
check("create: 3 recent -> not allowed", not (allowed({ 92, 95, 99 }, 100)))
check("create: old ones drop out of the window", (allowed({ 80, 85, 95, 99 }, 100)))
do
    local ok, recent = allowed({ 80, 90, 91, 99 }, 100)
    check("create: 3 within 10s (90 is out) -> allowed, recent = 91,99", ok and #recent == 2 and recent[1] == 91 and recent[2] == 99)
end
check("create: exactly 10s ago is out", (allowed({ 90, 90, 90 }, 100)))

-- full_height_plan: 全高でないサイドバーを全高にする移し直しの手順(ADR 0011)
--   expected: { { pane, anchor, dir, percent }, ... }。percent は ±1 を許す
local fhp = agents.full_height_plan
local function moves_are(moves, expected)
    if moves == nil or #moves ~= #expected then return false end
    for n, e in ipairs(expected) do
        local m = moves[n]
        if m.pane ~= e[1] or m.anchor ~= e[2] or m.dir ~= e[3] or math.abs(m.percent - e[4]) > 1 then return false end
    end
    return true
end
-- neovim のタブ: 左上の pane の下に全幅の pane が 1 枚 → その pane を相方の下へ
check("full: neovim tab -> B under A",
    moves_are(fhp({ pi(0, 0, 0, 84, 34, true, 1), pi(1, 85, 0, 291, 34, nil, 2), pi(2, 0, 35, 376, 34, nil, 3) }),
        { { 2, 1, "right", 92 }, { 3, 2, "bottom", 49 } }))
-- 左列が上下・右に全高の列: 横の切れ目は R が跨ぐので無く、縦の切れ目が先
check("full: left column split + right column -> R right of A, then B under A",
    moves_are(fhp({ pi(0, 0, 0, 28, 20, true, 1), pi(1, 29, 0, 40, 20, nil, 2), pi(2, 0, 21, 69, 19, nil, 3),
        pi(3, 70, 0, 50, 40, nil, 4) }),
        { { 2, 1, "right", 76 }, { 4, 2, "right", 42 }, { 3, 2, "bottom", 48 } }))
-- 下の段が横に 2 つ
check("full: bottom row of 2 -> c1 under A, c2 right of c1",
    moves_are(fhp({ pi(0, 0, 0, 28, 20, true, 1), pi(1, 29, 0, 91, 20, nil, 2), pi(2, 0, 21, 60, 19, nil, 3),
        pi(3, 61, 21, 59, 19, nil, 4) }),
        { { 2, 1, "right", 76 }, { 3, 2, "bottom", 48 }, { 4, 3, "right", 49 } }))
-- 縦の切れ目がそろった 2x2(V[H[A,B],H[C,D]] 相当): 横の切れ目が先
check("full: aligned 2x2 -> C under A, B right of A, D right of C",
    moves_are(fhp({ pi(0, 0, 0, 28, 20, true, 1), pi(1, 29, 0, 31, 20, nil, 2), pi(2, 61, 0, 59, 20, nil, 3),
        pi(3, 0, 21, 60, 19, nil, 4), pi(4, 61, 21, 59, 19, nil, 5) }),
        { { 2, 1, "right", 76 }, { 4, 2, "bottom", 48 }, { 3, 2, "right", 49 }, { 5, 4, "right", 49 } }))
-- 全幅で縦に 3 枚: 一番上の切れ目から
check("full: 3 stacked -> B under A, C under B",
    moves_are(fhp({ pi(0, 0, 0, 28, 13, true, 1), pi(1, 29, 0, 91, 13, nil, 2), pi(2, 0, 14, 120, 13, nil, 3),
        pi(3, 0, 28, 120, 12, nil, 4) }),
        { { 2, 1, "right", 76 }, { 3, 2, "bottom", 65 }, { 4, 3, "bottom", 46 } }))
do
    local m = fhp({ pi(0, 0, 0, 84, 34, true, 1), pi(1, 85, 0, 291, 34, nil, 2), pi(2, 0, 35, 376, 34, nil, 3) })
    check("full: percent is an integer in 1..99", m and m[1].percent == math.floor(m[1].percent) and m[1].percent >= 1 and m[1].percent <= 99)
end
-- 1 手目はサイドバーが 28 列になる割合。狭いタブではサイドバーは合計の半分まで
check("full: narrow tab -> sidebar gets half",
    moves_are(fhp({ pi(0, 0, 0, 10, 10, true, 1), pi(1, 11, 0, 29, 10, nil, 2), pi(2, 0, 11, 40, 9, nil, 3) }),
        { { 2, 1, "right", 50 }, { 3, 2, "bottom", 45 } }))
check("full: already full height -> nil",
    fhp({ pi(0, 0, 0, 28, 40, true, 1), pi(1, 29, 0, 91, 40, nil, 2) }) == nil)
check("full: already full height, right side split -> nil",
    fhp({ pi(0, 0, 0, 28, 40, true, 1), pi(1, 29, 0, 91, 20, nil, 2), pi(2, 29, 21, 91, 19, nil, 3) }) == nil)
check("full: partner already split (height differs) -> nil",
    fhp({ pi(0, 0, 0, 28, 20, true, 1), pi(1, 29, 0, 91, 10, nil, 2), pi(2, 29, 11, 91, 9, nil, 3),
        pi(3, 0, 21, 120, 19, nil, 4) }) == nil)
check("full: no sidebar -> nil", fhp({ pi(0, 0, 0, 120, 20, nil, 2), pi(1, 0, 21, 120, 19, nil, 3) }) == nil)
check("full: sidebar only -> nil", fhp({ pi(0, 0, 0, 28, 20, true, 1) }) == nil)
check("full: sidebar not at the top-left -> nil",
    fhp({ pi(0, 0, 0, 120, 20, nil, 2), pi(1, 0, 21, 28, 19, true, 1), pi(2, 29, 21, 91, 19, nil, 3) }) == nil)
-- 風車形(どの切れ目も跨がれる)は分けられないので直さない
check("full: pinwheel (no cut) -> nil",
    fhp({ pi(0, 0, 0, 8, 10, true, 1), pi(1, 9, 0, 16, 10, nil, 2), pi(2, 26, 0, 14, 25, nil, 3),
        pi(3, 15, 26, 25, 14, nil, 4), pi(4, 0, 11, 14, 29, nil, 5), pi(5, 15, 11, 10, 14, nil, 6) }) == nil)

-- 移し直しの回数制限(30 秒に 2 回まで。直らない形で繰り返さない)
local rel = agents.relayout_allowed
check("relayout: no history -> allowed", (rel(nil, 100)))
check("relayout: 1 recent -> allowed", (rel({ 90 }, 100)))
check("relayout: 2 within 30s -> not allowed", not (rel({ 80, 90 }, 100)))
check("relayout: 31s ago is not counted", (rel({ 69, 90 }, 100)))

-- check_key: LEADER b で消して戻したタブ(サイズ・pane の数が同じ)でも確かめ直す(ADR 0011)
local ck = agents.check_key
local before = { { id = 18, sidebar = true }, { id = 17 }, { id = 20 }, { id = 19 } }
local after = { { id = 21, sidebar = true }, { id = 17 }, { id = 20 }, { id = 19 } }
check("check_key: same size and count, new sidebar -> differs", ck(80, 24, before) ~= ck(80, 24, after))
check("check_key: unchanged -> same", ck(80, 24, before) == ck(80, 24, before))
check("check_key: size change -> differs", ck(80, 24, before) ~= ck(120, 24, before))
check("check_key: no sidebar", ck(80, 24, { { id = 1 } }) == "80x24/1/-")

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
