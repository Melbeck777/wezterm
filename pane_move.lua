-- pane の配置変更(ADR 0003)
--   Super+h/j/k/l : 隣の pane と位置・大きさを入れ替える(フォーカスは自分について行く)
--   Super+s       : PaneSelect のラベルで選んだ pane と入れ替える
--   Super+m → t/w : 一覧から選んだタブ / ウィンドウへ移す(新しいタブ / ウィンドウも可)
-- フォーカスの方向移動(ADR 0008)
--   LEADER+h/j/k/l, LEADER+a → h/j/k/l : 隣がサイドバーなら移らない(マウス・PaneSelect では今までどおり入れる)
-- pane の差し込み(ADR 0005)
--   LEADER+i      : 今の pane を切り取る(右ステータスに「✂ 移動待ち」)
--   相手へ移動して LEADER+i → h/j/k/l : 相手の 左/下/上/右 に差し込む(相手を半分に割る)
--   相手がサイドバーなら l だけ有効: サイドバーの右隣(一番長く接している pane)の左に差し込む(サイドバーには触らない)
--   切り取り中は Esc で(どの段階でも)切り取りを取り消す(キーテーブル insert_pending)
-- 左端の AI セッション一覧サイドバー(agents.lua)は固定し、入れ替えの対象にしない。
-- 実際の移動は scripts/pane-move.sh(wezterm cli)が行う。ここでは相手の決定だけをする。
local wezterm = require("wezterm")
local act = wezterm.action

local agents = require("agents")

local M = {}

local SCRIPT = wezterm.config_dir .. "/scripts/pane-move.sh"
local WEZTERM_BIN = wezterm.executable_dir .. "/wezterm"
local REVERT_GUARD_SEC = 3 -- サイドバーを戻す処理を重ねて走らせないための間隔

-- ===== 純粋関数(tests/pane_move_spec.lua でテスト) =====

-- 区間 [a1, a1+al) と [b1, b1+bl) の重なり幅
local function overlap(a1, al, b1, bl)
    return math.max(0, math.min(a1 + al, b1 + bl) - math.max(a1, b1))
end

-- dir 方向で一番近い隣の pane の info を返す(サイドバーも含む)。端にいるときは nil
--   infos: { { id, left, top, width, height, sidebar } ... }(セル単位)
--   dir  : "Left" | "Right" | "Up" | "Down"
function M.nearest(infos, active_id, dir)
    local me
    for _, p in ipairs(infos) do
        if p.id == active_id then me = p end
    end
    if not me then return nil end

    local best, best_gap, best_ov
    for _, p in ipairs(infos) do
        if p.id ~= me.id then
            local gap, ov -- gap: 自分の辺からの距離(小さいほど近い)、ov: 辺の重なり
            if dir == "Left" and p.left + p.width <= me.left then
                gap, ov = me.left - (p.left + p.width), overlap(me.top, me.height, p.top, p.height)
            elseif dir == "Right" and p.left >= me.left + me.width then
                gap, ov = p.left - (me.left + me.width), overlap(me.top, me.height, p.top, p.height)
            elseif dir == "Up" and p.top + p.height <= me.top then
                gap, ov = me.top - (p.top + p.height), overlap(me.left, me.width, p.left, p.width)
            elseif dir == "Down" and p.top >= me.top + me.height then
                gap, ov = p.top - (me.top + me.height), overlap(me.left, me.width, p.left, p.width)
            end
            if gap and ov > 0 then
                if not best or gap < best_gap or (gap == best_gap and ov > best_ov) then
                    best, best_gap, best_ov = p, gap, ov
                end
            end
        end
    end
    return best
end

-- dir 方向の隣の pane の id を返す。サイドバーしか無い・端にいるときは nil
function M.neighbor(infos, active_id, dir)
    local best = M.nearest(infos, active_id, dir)
    if not best or best.sidebar then return nil end
    return best.id
end

-- フォーカスの方向移動(LEADER h/j/k/l)を止めるか: dir 方向の一番近い隣がサイドバーなら true(ADR 0008)
--   端・普通の pane なら false(ActivatePaneDirection に任せる。端なら WezTerm 側で何も起きない)
function M.focus_blocked(infos, active_id, dir)
    local best = M.nearest(infos, active_id, dir)
    return best ~= nil and best.sidebar == true
end

-- サイドバーが左端以外に動いていたら { sidebar = id, occupant = 左端にいる pane の id } を返す
function M.misplaced_sidebar(infos)
    local sidebar, occupant
    for _, p in ipairs(infos) do
        if p.sidebar then
            sidebar = sidebar or p
        elseif p.left == 0 and p.top == 0 then
            occupant = p
        end
    end
    if not sidebar or sidebar.left == 0 or not occupant then return nil end
    return { sidebar = sidebar.id, occupant = occupant.id }
end

-- 移動先の一覧(InputSelector の choices)。id は "tab:<tab_id>" / "window:<window_id>" / "new"
--   targets: { { id, label } ... }(呼び出し側で現在のタブ / ウィンドウを除いたもの)
function M.choices(targets, new_label)
    local list = {}
    for _, t in ipairs(targets) do
        table.insert(list, { id = t.id, label = t.label })
    end
    table.insert(list, { id = "new", label = new_label })
    return list
end

-- 差し込む方向 → split-pane のフラグ
local INSERT_FLAGS = { Left = "--left", Right = "--right", Up = "--top", Down = "--bottom" }

function M.insert_flag(dir)
    return INSERT_FLAGS[dir]
end

-- LEADER+i で何をするか: "ignore"(サイドバーは切り取れない)/ "cut"(切り取る)/ "paste_mode"(方向選択へ)
--   cut_exists: 切り取った pane がまだあるか
--   切り取り中ならサイドバーでも方向選択へ進む(l でサイドバーの右へ差し込めるため。Q5)
function M.insert_key_action(cut_id, cut_exists, active_is_sidebar)
    if cut_id == nil or not cut_exists then
        return active_is_sidebar and "ignore" or "cut"
    end
    return "paste_mode"
end

-- 方向キーで何をするか: "none"(切り取り無し)/ "cancel"(切り取った pane が消えた)/
--   "noop"(自分自身・サイドバーの右以外へは差し込まない。切り取りは残す)/
--   "insert_sidebar"(サイドバーの右へ。サイドバーの左は左端固定が崩れ、上下はサイドバーを割るため右だけ)/ "insert"
function M.paste_action(cut_id, cut_exists, active_id, active_is_sidebar, dir)
    if cut_id == nil then return "none" end
    if not cut_exists then return "cancel" end
    if active_id == cut_id then return "noop" end
    if active_is_sidebar then
        return dir == "Right" and "insert_sidebar" or "noop"
    end
    return "insert"
end

-- サイドバーの右への差し込み先: サイドバーの右隣で一番近く・辺の重なりが一番長い pane。無ければ nil
--   切り取った pane は除く(サイドバーの右隣が切り取った pane 自身のとき、その先の pane を相手にする。
--   切り取った pane は一時タブへ退避してから差し込むため)
function M.sidebar_insert_target(infos, sidebar_id, cut_id)
    local rest = {}
    for _, p in ipairs(infos) do
        if p.id ~= cut_id then table.insert(rest, p) end
    end
    return M.neighbor(rest, sidebar_id, "Right")
end

-- 右ステータスの先頭に出す表示
function M.cut_label(cut_id)
    if cut_id ~= nil then return "✂ 移動待ち  " end
    return ""
end

-- ===== WezTerm との接点 =====

local function infos_of(tab)
    local list = {}
    for _, i in ipairs(tab:panes_with_info()) do
        table.insert(list, {
            id = i.pane:pane_id(),
            left = i.left,
            top = i.top,
            width = i.width,
            height = i.height,
            sidebar = agents.is_sidebar(i.pane),
        })
    end
    return list
end

local function run(op, ...)
    local args = { "/bin/sh", SCRIPT, WEZTERM_BIN, op }
    for _, v in ipairs({ ... }) do
        table.insert(args, tostring(v))
    end
    wezterm.background_child_process(args)
end

-- 切り取った pane がまだあるか。無い id で get_pane が例外を投げる版があるため pcall で包む
local function pane_exists(id)
    if id == nil then return false end
    local ok, p = pcall(wezterm.mux.get_pane, id)
    return ok and p ~= nil
end

-- 移動先タブに差し込む相手: アクティブな pane(サイドバーなら他の pane)
local function landing_pane(tab)
    local active = tab:active_pane()
    if active and not agents.is_sidebar(active) then return active end
    for _, p in ipairs(tab:panes()) do
        if not agents.is_sidebar(p) then return p end
    end
    return nil
end

local function tab_title(tab)
    local title = tab:get_title()
    if title == "" then
        local p = tab:active_pane()
        title = p and p:get_title() or ""
    end
    return title
end

-- Super+h/j/k/l
function M.swap_direction(dir)
    return wezterm.action_callback(function(window, pane)
        if agents.is_sidebar(pane) then return end
        local tab = pane:tab()
        if not tab then return end
        local target = M.neighbor(infos_of(tab), pane:pane_id(), dir)
        if target then run("swap", pane:pane_id(), target) end
    end)
end

-- LEADER h/j/k/l・LEADER a → h/j/k/l: 隣がサイドバーなら何もしない。それ以外は ActivatePaneDirection
--   (ズーム中の扱い・隣が複数あるときの選び方は WezTerm のまま。ADR 0008)
function M.focus_direction(dir)
    return wezterm.action_callback(function(window, pane)
        local tab = pane:tab()
        if tab and M.focus_blocked(infos_of(tab), pane:pane_id(), dir) then return end
        window:perform_action(act.ActivatePaneDirection(dir), pane)
    end)
end

-- Super+s(サイドバーを選んでしまった場合は update-status で戻す)
M.swap_select = act.PaneSelect({ mode = "SwapWithActive" })

-- Super+m → t
function M.move_to_tab()
    return wezterm.action_callback(function(window, pane)
        if agents.is_sidebar(pane) then return end
        local current = pane:tab()
        local targets = {}
        for i, t in ipairs(window:mux_window():tabs()) do
            if t:tab_id() ~= current:tab_id() and landing_pane(t) then
                table.insert(targets, { id = "tab:" .. t:tab_id(), label = "tab" .. i .. ": " .. tab_title(t) })
            end
        end
        window:perform_action(act.InputSelector({
            title = "pane の移動先タブ",
            choices = M.choices(targets, "+ 新しいタブ"),
            action = wezterm.action_callback(function(_, _, id)
                if not id then return end
                if id == "new" then
                    local tab = pane:move_to_new_tab()
                    tab:activate()
                    pane:activate()
                    return
                end
                local tab_id = tonumber(id:match("^tab:(%d+)$"))
                for _, t in ipairs(window:mux_window():tabs()) do
                    if t:tab_id() == tab_id then
                        local dest = landing_pane(t)
                        if dest then run("into", pane:pane_id(), dest:pane_id()) end
                    end
                end
            end),
        }), pane)
    end)
end

-- Super+m → w
function M.move_to_window()
    return wezterm.action_callback(function(window, pane)
        if agents.is_sidebar(pane) then return end
        local current = window:mux_window():window_id()
        local targets, dests = {}, {}
        for _, w in ipairs(wezterm.mux.all_windows()) do
            local tab = w:active_tab()
            local dest = tab and landing_pane(tab)
            if w:window_id() ~= current and dest then
                local key = "window:" .. w:window_id()
                dests[key] = dest
                table.insert(targets, {
                    id = key,
                    label = "window" .. w:window_id() .. " [" .. w:get_workspace() .. "]: " .. tab_title(tab),
                })
            end
        end
        window:perform_action(act.InputSelector({
            title = "pane の移動先ウィンドウ",
            choices = M.choices(targets, "+ 新しいウィンドウ"),
            action = wezterm.action_callback(function(_, _, id)
                if not id then return end
                if id == "new" then
                    local _, new_window = pane:move_to_new_window()
                    local gui = new_window and new_window:gui_window()
                    if gui then gui:focus() end
                    return
                end
                local dest = dests[id]
                if dest then
                    run("into", pane:pane_id(), dest:pane_id())
                    local gui = dest:window() and dest:window():gui_window()
                    if gui then gui:focus() end
                end
            end),
        }), pane)
    end)
end

-- 切り取りを終える(差し込み・取り消しのあと)。insert_pending の上に insert_pane が重なっていることがあるため、
-- PopKeyTable(1 段だけ)ではなく ClearKeyTableStack で全部抜ける
local function finish_insert(window, pane)
    wezterm.GLOBAL.pane_move_cut = nil
    window:perform_action(act.ClearKeyTableStack, pane)
end

-- LEADER+i: 切り取り / 切り取り中なら方向選択のキーテーブルへ
function M.insert_key()
    return wezterm.action_callback(function(window, pane)
        local cut = wezterm.GLOBAL.pane_move_cut
        local action = M.insert_key_action(cut, pane_exists(cut), agents.is_sidebar(pane))
        if action == "cut" then
            wezterm.GLOBAL.pane_move_cut = pane:pane_id()
            -- 切り取り中はどこでも Esc で取り消せるようにする(Q6 (a))。prevent_fallback は既定(false)のままなので
            -- Esc 以外のキーは普段どおり動く。Esc はこの間 vim などに届かない
            window:perform_action(act.ActivateKeyTable({ name = "insert_pending", one_shot = false }), pane)
        elseif action == "paste_mode" then
            window:perform_action(act.ActivateKeyTable({ name = "insert_pane", one_shot = true, timeout_milliseconds = 3000 }), pane)
        end
    end)
end

-- サイドバーの右へ差し込む: サイドバーの右隣の pane の左に入れる(サイドバーは割らない・外さない。ADR 0005)
--   相手が無い(サイドバーの右が切り取った pane だけ)なら何もしない。差し込んだら true
local function insert_beside_sidebar(cut, sidebar)
    local tab = sidebar:tab()
    if not tab then return false end
    local target = M.sidebar_insert_target(infos_of(tab), sidebar:pane_id(), cut)
    if not target then return false end
    run("insert", cut, target, "--left")
    return true
end

-- insert_pane テーブルの h/j/k/l: 切り取った pane を今の pane の dir 側へ差し込む
function M.insert_direction(dir)
    return wezterm.action_callback(function(window, pane)
        local cut = wezterm.GLOBAL.pane_move_cut
        local action = M.paste_action(cut, pane_exists(cut), pane:pane_id(), agents.is_sidebar(pane), dir)
        if action == "insert" then
            run("insert", cut, pane:pane_id(), M.insert_flag(dir))
            finish_insert(window, pane)
        elseif action == "insert_sidebar" then
            if insert_beside_sidebar(cut, pane) then finish_insert(window, pane) end
        elseif action == "cancel" then
            finish_insert(window, pane)
        end
    end)
end

-- insert_pending / insert_pane テーブルの Escape: 切り取りを取り消してテーブルを全部抜ける
function M.cancel_insert()
    return wezterm.action_callback(function(window, pane)
        finish_insert(window, pane)
    end)
end

-- 切り取り中だけ積むキーテーブル(切り取りが無いのに残っていたら片付ける)
local INSERT_TABLES = { insert_pending = true, insert_pane = true }

-- 右ステータス用(agents.lua の update-status から毎回呼ばれる)。mux を見るだけで OS のプロセスは呼ばない
function M.status_label(window)
    local cut = wezterm.GLOBAL.pane_move_cut
    if cut ~= nil and not pane_exists(cut) then
        -- 切り取った pane が閉じられていたら取り消す
        wezterm.GLOBAL.pane_move_cut = nil
        cut = nil
    end
    -- 切り取った pane が閉じられた・別ウィンドウで取り消された等で、切り取りが無いのにテーブルが残っていたら抜ける
    -- (キーテーブルはウィンドウごとなので、他のウィンドウの分はそのウィンドウの update-status で片付く)
    if cut == nil and window and INSERT_TABLES[window:active_key_table() or ""] then
        window:perform_action(act.ClearKeyTableStack, window:active_pane())
    end
    return M.cut_label(cut)
end

-- PaneSelect でサイドバーと入れ替わってしまったら元に戻す
local function revert_sidebar(window)
    local tab = window:mux_window():active_tab()
    if not tab then return end
    local m = M.misplaced_sidebar(infos_of(tab))
    if not m then return end
    local now = os.time()
    if (wezterm.GLOBAL.pane_move_revert_at or 0) + REVERT_GUARD_SEC > now then return end
    wezterm.GLOBAL.pane_move_revert_at = now
    run("swap", m.occupant, m.sidebar)
end

function M.setup()
    wezterm.on("update-status", function(window, pane)
        revert_sidebar(window)
    end)
end

return M
