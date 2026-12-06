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
check("insert_key は callback を返す", pm.insert_key().name == "callback")
check("insert_direction は callback を返す", pm.insert_direction("Left").name == "callback")
check("cancel_insert は callback を返す", pm.cancel_insert().name == "callback")

-- insert_flag(ADR 0005)
check("insert_flag Left → --left", pm.insert_flag("Left") == "--left")
check("insert_flag Right → --right", pm.insert_flag("Right") == "--right")
check("insert_flag Up → --top", pm.insert_flag("Up") == "--top")
check("insert_flag Down → --bottom", pm.insert_flag("Down") == "--bottom")
check("insert_flag 不正値は nil", pm.insert_flag("Center") == nil and pm.insert_flag(nil) == nil)

-- insert_key_action
check("LEADER+i: サイドバーなら ignore(切り取り中でも)", pm.insert_key_action(5, true, true) == "ignore")
check("LEADER+i: サイドバーなら ignore(切り取り無し)", pm.insert_key_action(nil, false, true) == "ignore")
check("LEADER+i: 切り取り無しなら cut", pm.insert_key_action(nil, false, false) == "cut")
check("LEADER+i: 切り取った pane が消えていたら cut", pm.insert_key_action(5, false, false) == "cut")
check("LEADER+i: 切り取り中なら paste_mode", pm.insert_key_action(5, true, false) == "paste_mode")

-- paste_action
check("貼り付け: 切り取り無しなら none", pm.paste_action(nil, false, 2, false) == "none")
check("貼り付け: 切り取った pane が消えていたら cancel", pm.paste_action(5, false, 2, false) == "cancel")
check("貼り付け: サイドバーでは noop", pm.paste_action(5, true, 1, true) == "noop")
check("貼り付け: 切り取った pane 自身では noop", pm.paste_action(5, true, 5, false) == "noop")
check("貼り付け: それ以外は insert", pm.paste_action(5, true, 2, false) == "insert")

-- cut_label
check("cut_label: 切り取り中は ✂ 移動待ち", pm.cut_label(5) == "✂ 移動待ち  ")
check("cut_label: 切り取り無しは空", pm.cut_label(nil) == "")

-- status_label: mux をテスト内だけで差し替える(get_pane が無い id で例外を投げる版も模す)
local wez = package.loaded.wezterm
local alive = { [5] = true }
wez.mux = { get_pane = function(id)
    if alive[id] then return { id = id } end
    error("pane not found")
end }
wez.GLOBAL.pane_move_cut = nil
check("status_label: 切り取り無しは空", pm.status_label() == "")
wez.GLOBAL.pane_move_cut = 5
check("status_label: 切り取った pane があれば表示", pm.status_label() == "✂ 移動待ち  " and wez.GLOBAL.pane_move_cut == 5)
alive[5] = nil
check("status_label: 切り取った pane が閉じられたら空にして取り消す", pm.status_label() == "" and wez.GLOBAL.pane_move_cut == nil)
wez.mux, wez.GLOBAL.pane_move_cut = nil, nil

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("all passed")
