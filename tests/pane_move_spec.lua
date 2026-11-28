-- luajit tests/pane_move_spec.lua で実行する(wezterm モジュールはスタブ)
package.path = "./?.lua;./tests/?.lua;" .. package.path
package.loaded.wezterm = require("stub")
local pm = require("pane_move")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end

-- レイアウト: サイドバー(28列) | A(35列) | B(上) / C(下)、境界線は 1 セル
--   S: left 0  width 28 height 24
--   A: left 29 width 35 height 24
--   B: left 65 width 15 top 0  height 11
--   C: left 65 width 15 top 12 height 12
local S = { id = 1, left = 0, top = 0, width = 28, height = 24, sidebar = true }
local A = { id = 2, left = 29, top = 0, width = 35, height = 24 }
local B = { id = 3, left = 65, top = 0, width = 15, height = 11 }
local C = { id = 4, left = 65, top = 12, width = 15, height = 12 }
local layout = { S, A, B, C }

-- neighbor: 方向ごとの相手
check("A の右は重なりの大きい C(B は 11 行、C は 12 行)", pm.neighbor(layout, 2, "Right") == 4)
check("B の左は A", pm.neighbor(layout, 3, "Left") == 2)
check("C の左は A", pm.neighbor(layout, 4, "Left") == 2)
check("B の下は C", pm.neighbor(layout, 3, "Down") == 4)
check("C の上は B", pm.neighbor(layout, 4, "Up") == 3)
check("A の左はサイドバーなので nil", pm.neighbor(layout, 2, "Left") == nil)
check("B の右は端なので nil", pm.neighbor(layout, 3, "Right") == nil)
check("A の上は端なので nil", pm.neighbor(layout, 2, "Up") == nil)
check("存在しない pane は nil", pm.neighbor(layout, 99, "Left") == nil)
check("pane 1 つだけなら nil", pm.neighbor({ A }, 2, "Right") == nil)

-- neighbor: 重なりの大きい方を選ぶ
--   D(上 18 行) / E(下 5 行) の左に F(全高)。F の右は D
local F = { id = 5, left = 0, top = 0, width = 40, height = 24 }
local D = { id = 6, left = 41, top = 0, width = 39, height = 18 }
local E = { id = 7, left = 41, top = 19, width = 39, height = 5 }
check("F の右は重なりの大きい D", pm.neighbor({ F, D, E }, 5, "Right") == 6)

-- neighbor: 近い方を選ぶ(3 列並び)
local L = { id = 8, left = 0, top = 0, width = 20, height = 24 }
local Mid = { id = 9, left = 21, top = 0, width = 20, height = 24 }
local R = { id = 10, left = 42, top = 0, width = 20, height = 24 }
check("R の左は隣の Mid(遠い L ではない)", pm.neighbor({ L, Mid, R }, 10, "Left") == 9)
check("L の右は隣の Mid", pm.neighbor({ L, Mid, R }, 8, "Right") == 9)

-- neighbor: 辺が接していても重なりが 0 なら対象外(斜め)
local TL = { id = 11, left = 0, top = 0, width = 20, height = 10 }
local BR = { id = 12, left = 21, top = 11, width = 20, height = 10 }
check("斜めの pane は隣ではない", pm.neighbor({ TL, BR }, 11, "Right") == nil)

-- misplaced_sidebar
check("サイドバーが左端なら nil", pm.misplaced_sidebar(layout) == nil)
check("サイドバーが無ければ nil", pm.misplaced_sidebar({ A, B, C }) == nil)
local swapped = {
    { id = 2, left = 0, top = 0, width = 28, height = 24 },                 -- A が左端に来た
    { id = 1, left = 29, top = 0, width = 35, height = 24, sidebar = true }, -- サイドバーが A の場所へ
    B, C,
}
local m = pm.misplaced_sidebar(swapped)
check("入れ替わっていたらサイドバーと左端の pane を返す", m and m.sidebar == 1 and m.occupant == 2)

-- choices
local cs = pm.choices({ { id = "tab:3", label = "tab2: foo" } }, "+ 新しいタブ")
check("choices は候補 + 新規の順", #cs == 2 and cs[1].id == "tab:3" and cs[2].id == "new")
check("choices の新規ラベル", cs[2].label == "+ 新しいタブ")
check("候補が無くても新規だけは出る", #pm.choices({}, "+ 新しいウィンドウ") == 1)

-- アクション: キーに割り当てる値が作れる
check("swap_direction は callback を返す", pm.swap_direction("Left").name == "callback")
check("swap_select は PaneSelect(SwapWithActive)", pm.swap_select.name == "PaneSelect" and pm.swap_select.args.mode == "SwapWithActive")

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("all passed")
