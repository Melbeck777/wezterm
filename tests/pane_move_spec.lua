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

-- nearest: サイドバーも含めて一番近い隣を返す(ADR 0008)
check("nearest: A の左はサイドバー", pm.nearest(layout, 2, "Left") == S)
check("nearest: B の左は A", pm.nearest(layout, 3, "Left") == A)
check("nearest: 端なら nil", pm.nearest(layout, 3, "Right") == nil)
check("nearest: サイドバーの右は A", pm.nearest(layout, 1, "Right") == A)

-- focus_blocked: LEADER h/j/k/l で隣がサイドバーなら止める(ADR 0008)
check("focus_blocked: A から左(サイドバー)は止める", pm.focus_blocked(layout, 2, "Left") == true)
check("focus_blocked: B から左(A)は止めない", pm.focus_blocked(layout, 3, "Left") == false)
check("focus_blocked: A から右(C)は止めない", pm.focus_blocked(layout, 2, "Right") == false)
check("focus_blocked: B から下(C)は止めない", pm.focus_blocked(layout, 3, "Down") == false)
check("focus_blocked: 端(B の右)は止めない(WezTerm に任せる)", pm.focus_blocked(layout, 3, "Right") == false)
check("focus_blocked: サイドバーから右(A)へは出られる", pm.focus_blocked(layout, 1, "Right") == false)
check("focus_blocked: サイドバーから左(端)は止めない", pm.focus_blocked(layout, 1, "Left") == false)
check("focus_blocked: サイドバーが無いタブでは止めない", pm.focus_blocked({ A, B, C }, 2, "Left") == false)
check("focus_blocked: 存在しない pane は止めない", pm.focus_blocked(layout, 99, "Left") == false)
-- 上下に分割した pane(左端) の左もサイドバー
local TopL = { id = 20, left = 29, top = 0, width = 35, height = 11 }
local BotL = { id = 21, left = 29, top = 12, width = 35, height = 12 }
check("focus_blocked: 左列の下の pane から左も止める", pm.focus_blocked({ S, TopL, BotL }, 21, "Left") == true)
check("focus_blocked: 左列の上から下は止めない", pm.focus_blocked({ S, TopL, BotL }, 20, "Down") == false)

-- focus_direction: callback の中身(mock の tab / pane / window で実行)
local function focus_mocks(infos, active_id)
    local wez = package.loaded.wezterm
    wez.GLOBAL.agent_sidebar_panes = {}
    local list = {}
    for _, i in ipairs(infos) do
        if i.sidebar then wez.GLOBAL.agent_sidebar_panes[tostring(i.id)] = true end
        local p = { id = i.id }
        function p:pane_id() return self.id end
        function p:get_user_vars() return {} end
        table.insert(list, { pane = p, left = i.left, top = i.top, width = i.width, height = i.height })
    end
    local tab = { panes_with_info = function() return list end }
    local active
    for _, i in ipairs(list) do
        if i.pane.id == active_id then active = i.pane end
    end
    function active:tab() return tab end
    local window = { actions = {} }
    function window:perform_action(a, _) table.insert(self.actions, a) end
    return window, active
end
local fw, fp = focus_mocks(layout, 2)
pm.focus_direction("Left").fn(fw, fp)
check("focus_direction: 隣がサイドバーなら何もしない", #fw.actions == 0)
fw, fp = focus_mocks(layout, 2)
pm.focus_direction("Right").fn(fw, fp)
check("focus_direction: それ以外は ActivatePaneDirection", #fw.actions == 1 and fw.actions[1].name == "ActivatePaneDirection" and fw.actions[1].args == "Right")
fw, fp = focus_mocks(layout, 1)
pm.focus_direction("Right").fn(fw, fp)
check("focus_direction: サイドバーから右へは移れる", #fw.actions == 1 and fw.actions[1].args == "Right")
package.loaded.wezterm.GLOBAL.agent_sidebar_panes = nil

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
check("focus_direction は callback を返す", pm.focus_direction("Left").name == "callback")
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
check("LEADER+i: サイドバーで切り取り無しなら ignore", pm.insert_key_action(nil, false, true) == "ignore")
check("LEADER+i: サイドバーで切り取った pane が消えていたら ignore", pm.insert_key_action(5, false, true) == "ignore")
check("LEADER+i: サイドバーでも切り取り中なら paste_mode(右へ差し込むため)", pm.insert_key_action(5, true, true) == "paste_mode")
check("LEADER+i: 切り取り無しなら cut", pm.insert_key_action(nil, false, false) == "cut")
check("LEADER+i: 切り取った pane が消えていたら cut", pm.insert_key_action(5, false, false) == "cut")
check("LEADER+i: 切り取り中なら paste_mode", pm.insert_key_action(5, true, false) == "paste_mode")

-- paste_action
check("貼り付け: 切り取り無しなら none", pm.paste_action(nil, false, 2, false, "Left") == "none")
check("貼り付け: 切り取り無しならサイドバーでも none", pm.paste_action(nil, false, 1, true, "Right") == "none")
check("貼り付け: 切り取った pane が消えていたら cancel", pm.paste_action(5, false, 2, false, "Left") == "cancel")
check("貼り付け: サイドバーで Right なら insert_sidebar", pm.paste_action(5, true, 1, true, "Right") == "insert_sidebar")
for _, d in ipairs({ "Left", "Up", "Down" }) do
    check("貼り付け: サイドバーで " .. d .. " は noop", pm.paste_action(5, true, 1, true, d) == "noop")
end
check("貼り付け: 切り取った pane 自身では noop", pm.paste_action(5, true, 5, false, "Right") == "noop")
check("貼り付け: それ以外は insert", pm.paste_action(5, true, 2, false, "Left") == "insert")
check("貼り付け: それ以外は Right でも insert", pm.paste_action(5, true, 2, false, "Right") == "insert")

-- sidebar_insert_target: サイドバーの右隣(一番長く接している pane)。切り取った pane は除く
--   サイドバー | X(全高)| Y
local SB = { id = 1, left = 0, top = 0, width = 28, height = 24, sidebar = true }
local X = { id = 2, left = 29, top = 0, width = 25, height = 24 }
local Y = { id = 3, left = 55, top = 0, width = 25, height = 24 }
check("sidebar_insert_target: サイドバー | A(全高)| B → A", pm.sidebar_insert_target({ SB, X, Y }, 1, 9) == 2)
--   サイドバー | P(上 2/3)/ Q(下 1/3)| Y
local P = { id = 4, left = 29, top = 0, width = 25, height = 16 }
local Q = { id = 5, left = 29, top = 17, width = 25, height = 7 }
check("sidebar_insert_target: 列が分かれていれば長く接している方(上 2/3)", pm.sidebar_insert_target({ SB, P, Q, Y }, 1, 9) == 4)
check("sidebar_insert_target: 切り取った pane が右隣ならその先の pane", pm.sidebar_insert_target({ SB, X, Y }, 1, 2) == 3)
check("sidebar_insert_target: サイドバー | 切り取った pane だけなら nil", pm.sidebar_insert_target({ SB, X }, 1, 2) == nil)
check("sidebar_insert_target: サイドバーが infos に無ければ nil", pm.sidebar_insert_target({ X, Y }, 1, 9) == nil)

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
-- モックの window: active_key_table と perform_action だけ持つ
local function mock_window(kt)
    local w = { kt = kt, actions = {} }
    function w:active_key_table() return self.kt end
    function w:active_pane() return { id = 2 } end
    function w:perform_action(a, p) table.insert(self.actions, a) end
    return w
end
local w = mock_window(nil)
wez.GLOBAL.pane_move_cut = nil
check("status_label: 切り取り無しは空", pm.status_label(w) == "" and #w.actions == 0)
wez.GLOBAL.pane_move_cut = 5
w = mock_window("insert_pending")
check("status_label: 切り取った pane があれば表示", pm.status_label(w) == "✂ 移動待ち  " and wez.GLOBAL.pane_move_cut == 5)
check("status_label: 切り取り中は insert_pending を残す", #w.actions == 0)
alive[5] = nil
check("status_label: 切り取った pane が閉じられたら空にして取り消す", pm.status_label(w) == "" and wez.GLOBAL.pane_move_cut == nil)
check("status_label: 切り取りが無いのに残った insert_pending を ClearKeyTableStack で片付ける",
    #w.actions == 1 and w.actions[1].name == "ClearKeyTableStack")
w = mock_window("insert_pane")
pm.status_label(w)
check("status_label: 切り取り無しで残った insert_pane も片付ける", #w.actions == 1 and w.actions[1].name == "ClearKeyTableStack")
w = mock_window("resize_pane")
pm.status_label(w)
check("status_label: 他のテーブル(resize_pane)には触らない", #w.actions == 0)
check("status_label: window 無しでも落ちない", pm.status_label() == "")

wez.mux, wez.GLOBAL.pane_move_cut = nil, nil

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("all passed")
