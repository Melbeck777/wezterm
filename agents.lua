-- エージェントセッション(Claude Code 等)の一覧表示・状態管理
--   状態は Claude Code の hooks(scripts/agent-state.sh)から OSC 1337 SetUserVar で
--   "agent_state" を受け取る。値の形式: "<state>:<unix秒>"
--   state = idle | running | waiting | done | ended
--   hooks 未登録のセッションはペインタイトル(Claude Code のスピナー/✳)から推定する
--
-- 負荷を抑えるための方針
--   - 判定はペインのユーザ変数とタイトル(どちらも WezTerm のメモリ上の値)だけで行う
--   - OS へのプロセス問い合わせは「エージェントらしいペイン」に限り、SWEEP_SEC ごとに1回
--   - サイドバーは WezTerm が inject_output で直接描画し、内容が変わったときだけ描き直す
--   - AI(LLM)は一切呼ばないので token 消費は 0
local wezterm = require("wezterm")
local act = wezterm.action
local tree = require("sidebar_tree") -- タブ → owner → 子の木(ADR-0009)

local M = {}

-- 検出対象のエージェント(実行ファイル名 / argv のbasename)
local AGENTS = { claude = true, codex = true, gemini = true, cagent = true, junie = true, aider = true }
local SHELLS = { zsh = true, bash = true, fish = true, sh = true }
local SWEEP_SEC = 10 -- プロセス確認(終了済みの取りこぼし対策)の間隔

local nf = wezterm.nerdfonts
local STATE = {
    waiting = { icon = nf.md_bell_ring, color = "#f7768e", label = "入力待ち", order = 1 },
    done    = { icon = nf.md_check_circle, color = "#9ece6a", label = "完了", order = 2 },
    running = { icon = nf.md_progress_clock, color = "#e0af68", label = "実行中", order = 3 },
    idle    = { icon = nf.md_sleep, color = "#7aa2f7", label = "待機", order = 4 },
    unknown = { icon = nf.md_robot, color = "#7a8288", label = "不明", order = 5 },
}
M.STATE = STATE

local function basename(path)
    return path and path:match("([^/]+)$") or nil
end

-- ペインで動いているエージェント名を返す(なければ nil)。OS への問い合わせが発生するので頻繁に呼ばない
local function agent_name(pane)
    local ok, info = pcall(function() return pane:get_foreground_process_info() end)
    if not ok or not info then return nil end
    local exe = info.executable or ""
    -- ネイティブ版 Claude Code は ~/.local/share/claude/versions/<ver> が実体
    if exe:find("/claude/versions/", 1, true) then return "claude" end
    local base = basename(exe) or info.name
    if AGENTS[base] then return base end
    for _, arg in ipairs(info.argv or {}) do
        local b = basename(arg)
        if b and AGENTS[b] then return b end
    end
    return nil
end

-- hooks の値 → state, since。ended は nil(一覧から外す)
function M.parse_state(raw)
    local state, ts = (raw or ""):match("^(%a+):(%d+)$")
    if not state then return "unknown", nil end
    if state == "ended" then return nil, nil end
    if not STATE[state] then return "unknown", nil end
    return state, tonumber(ts)
end

local parse_state = M.parse_state

-- Claude Code はタイトル先頭に状態を出す: 実行中はスピナー、停止中は ✳
local SPINNERS = { ["◐"] = true, ["◓"] = true, ["◑"] = true, ["◒"] = true, ["·"] = true, ["✢"] = true, ["✶"] = true,
    ["✻"] = true, ["✽"] = true }
function M.title_state(title)
    local first = (title or ""):match("^[%z\1-\127\194-\244][\128-\191]*")
    if not first then return nil end
    if first == "✳" then return "idle" end
    if SPINNERS[first] then return "running" end
    -- 点字スピナー(U+2800〜U+28FF)
    local b1, b2 = first:byte(1, 2)
    if b1 == 0xE2 and b2 and b2 >= 0xA0 and b2 <= 0xA3 then return "running" end
    return nil
end

local function cwd_short(pane)
    local url = pane:get_current_working_dir()
    if not url then return "" end
    local path = type(url) == "userdata" and url.file_path or tostring(url):gsub("^file://[^/]*", "")
    return basename(path:gsub("/$", "")) or path
end

-- 経過時間(分単位。毎秒の描き直しを避けるため秒は出さない)
function M.elapsed(since, now)
    if not since then return "" end
    local s = (now or os.time()) - since
    if s < 60 then return "<1m" end
    if s < 3600 then return math.floor(s / 60) .. "m" end
    return string.format("%dh%02dm", math.floor(s / 3600), math.floor(s % 3600 / 60))
end

local elapsed = M.elapsed

-- サイドバーペインかどうか
local function is_sidebar(p)
    local known = wezterm.GLOBAL.agent_sidebar_panes or {}
    return known[tostring(p:pane_id())] == true or p:get_user_vars().agent_sidebar ~= nil
end
M.is_sidebar = is_sidebar -- pane_move.lua でサイドバーを入れ替え対象から外すために使う

-- プロセス確認の結果キャッシュ: pane_id -> { name, dir, at }
local sweep = {}
local function inspect(p, now)
    local id = p:pane_id()
    local c = sweep[id]
    if c and now - c.at < SWEEP_SEC then return c end
    c = { name = agent_name(p), dir = cwd_short(p), at = now }
    sweep[id] = c
    return c
end

-- 全ワークスペースのエージェントセッションを収集
--   並びはウィンドウ → タブ → pane の順(状態では並べ替えない。ADR-0009)。対応待ちの順が要るときは M.by_attention
local cache = { at = -1, items = {} }
function M.collect()
    local now = os.time()
    if cache.at == now then return cache.items end -- 同じ秒の中では使い回す
    local list = {}
    for window_index, win in ipairs(wezterm.mux.all_windows()) do
        for tab_index, tab in ipairs(win:tabs()) do
            local tab_title = tab:get_title()
            for pos, p in ipairs(tab:panes()) do
                local vars = p:get_user_vars()
                if vars.agent_sidebar == nil then
                    local state, since
                    if vars.agent_state then
                        state, since = parse_state(vars.agent_state)
                    else
                        state = M.title_state(p:get_title())
                    end
                    if state then
                        local info = inspect(p, now)
                        if info.name then
                            table.insert(list, {
                                pane = p,
                                tab = tab,
                                window = win,
                                workspace = win:get_workspace(),
                                name = info.name,
                                state = state,
                                since = since,
                                dir = info.dir,
                                tab_index = tab_index,
                                window_index = window_index,
                                tab_title = tab_title,
                                pane_id = p:pane_id(),
                                title = p:get_title(),
                                pos = pos,
                            })
                        end
                    end
                end
            end
        end
    end
    cache = { at = now, items = list }
    return list
end

-- 対応が必要な順(入力待ち → 完了 → 実行中 → 待機、同じ状態なら長く待たせている順)に並べた写し
function M.by_attention(items)
    local list = {}
    for i, it in ipairs(items) do list[i] = it end
    table.sort(list, function(a, b)
        local oa, ob = STATE[a.state].order, STATE[b.state].order
        if oa ~= ob then return oa < ob end
        local sa, sb = a.since or math.huge, b.since or math.huge
        if sa ~= sb then return sa < sb end
        return (a.pane_id or 0) < (b.pane_id or 0)
    end)
    return list
end

-- 木(タブ → owner → 子)。.orchestra.json は sidebar_tree.load が 5 秒に 1 回だけ読む
function M.groups(items)
    return tree.build(items, tree.load())
end

local function invalidate() cache.at = -1 end

local function focus(window, pane, item)
    if item.workspace ~= wezterm.mux.get_active_workspace() then
        window:perform_action(act.SwitchToWorkspace({ name = item.workspace }), pane)
    end
    item.tab:activate()
    item.pane:activate()
end

-- 一覧ピッカー(選択でそのペインへジャンプ)
function M.picker()
    return wezterm.action_callback(function(window, pane)
        -- サイドバーと同じ順・同じ名前(ADR-0009)
        local rows = tree.flatten(M.groups(M.collect()))
        if #rows == 0 then
            window:toast_notification("agents", "起動中のエージェントはありません", nil, 2000)
            return
        end
        local choices, items = {}, {}
        for i, r in ipairs(rows) do
            local it = r.item
            items[i] = it
            local st = STATE[it.state]
            local label = wezterm.format({
                { Foreground = { Color = st.color } },
                { Text = string.format("%s %-4s", st.icon, st.label) },
                "ResetAttributes",
                { Text = string.format("  %s  %s  [%s]  %s", r.group.title, r.name, it.workspace, elapsed(it.since)) },
            })
            table.insert(choices, { id = tostring(i), label = label })
        end
        window:perform_action(act.InputSelector({
            title = "Agent sessions",
            choices = choices,
            fuzzy = true,
            fuzzy_description = "agent> ",
            action = wezterm.action_callback(function(win, p, id)
                if id then focus(win, p, items[tonumber(id)]) end
            end),
        }), pane)
    end)
end

-- 対応が必要なセッション(入力待ち→完了の順、古い順)へジャンプ
function M.next_attention()
    return wezterm.action_callback(function(window, pane)
        for _, it in ipairs(M.by_attention(M.collect())) do
            if (it.state == "waiting" or it.state == "done") and it.pane:pane_id() ~= pane:pane_id() then
                focus(window, pane, it)
                return
            end
        end
        window:toast_notification("agents", "対応待ちのセッションはありません", nil, 2000)
    end)
end

-- タブタイトル用: アクティブペインのエージェント状態アイコン(PaneInformation を受け取る)
function M.tab_badge(pane_info)
    local proc = basename(pane_info.foreground_process_name or "") or ""
    if SHELLS[proc] then return nil end
    local raw = (pane_info.user_vars or {}).agent_state
    local state
    if raw then state = parse_state(raw) else state = M.title_state(pane_info.title) end
    if not state or state == "unknown" then return nil end
    return STATE[state]
end

-- 左ステータス(サイドバー非表示時のみ): セッションごとの状態を横に並べる
local LEFT_MAX_ITEMS = 6  -- これ以上は "+N" にまとめる
local LEFT_DIR_WIDTH = 14 -- ディレクトリ名の最大幅

function M.left_status()
    local items = M.by_attention(M.collect())
    if #items == 0 then return "" end
    local cells = { { Foreground = { Color = "#7a8288" } }, { Text = " " .. nf.md_robot .. " " .. #items .. "  " } }
    for i, it in ipairs(items) do
        if i > LEFT_MAX_ITEMS then
            table.insert(cells, { Foreground = { Color = "#7a8288" } })
            table.insert(cells, { Text = "+" .. (#items - LEFT_MAX_ITEMS) .. "  " })
            break
        end
        local st = STATE[it.state]
        local t = elapsed(it.since)
        table.insert(cells, { Foreground = { Color = st.color } })
        table.insert(cells, { Text = st.icon .. " " })
        table.insert(cells, { Foreground = { Color = "#c8ccd4" } })
        table.insert(cells, { Text = wezterm.truncate_right(it.dir, LEFT_DIR_WIDTH) })
        if t ~= "" then
            table.insert(cells, { Foreground = { Color = "#7a8288" } })
            table.insert(cells, { Text = " " .. t })
        end
        table.insert(cells, { Text = "  " })
    end
    table.insert(cells, { Foreground = { Color = "#5c6d74" } })
    table.insert(cells, { Text = "│ " })
    return wezterm.format(cells)
end

----------------------------------------------------
-- 左サイドバー
--   各タブの一番左に scripts/agent-sidebar.sh(入力を待つだけ)のペインを差し込み、
--   中身は WezTerm が inject_output で直接描画する
----------------------------------------------------
M.SIDEBAR_COLS = 28
local SIDEBAR_SCRIPT = wezterm.config_dir .. "/scripts/agent-sidebar.sh"
local SIDEBAR_VERSION = 2 -- 描画方式を変えたら上げる(古いサイドバーを作り直す)

local function ansi_fg(hex)
    local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
    return string.format("\27[38;2;%d;%d;%dm", tonumber(r, 16), tonumber(g, 16), tonumber(b, 16))
end
local RESET = "\27[0m"
local GRAY, TEXT = "#7a8288", "#c8ccd4"

-- サイドバーに表示するテキスト(ANSI カラー付き、改行は \n)を items から組み立てる
--   上部: 件数・対応待ち(入力待ち + 完了)の数・状態別の数
--   本体: タブ見出し(タブ番号 + タブ名)→ その下の pane。owner のタブは owner → 子を ├ └ で 1 段下げる(ADR-0009)
--   idx: sidebar_tree.index の結果(省略時は .orchestra.json を読んだもの)
local HEAD, TREE_LINE = "#a9b1d6", "#565f89"
function M.render_sidebar(items, width, now, idx)
    width = width or M.SIDEBAR_COLS
    local inner = math.max(width - 2, 8)
    local lines = {}
    local function add(s) table.insert(lines, s) end

    local count = {}
    for _, it in ipairs(items) do count[it.state] = (count[it.state] or 0) + 1 end
    local summary = {}
    for _, key in ipairs({ "running", "waiting", "done", "idle", "unknown" }) do
        if count[key] then
            table.insert(summary, ansi_fg(STATE[key].color) .. STATE[key].icon .. " " .. count[key])
        end
    end
    local attention = (count.waiting or 0) + (count.done or 0)

    add(ansi_fg(GRAY) .. " " .. nf.md_robot .. " AI SESSIONS " .. #items .. RESET)
    if attention > 0 then
        add(" " .. ansi_fg(STATE.waiting.color) .. STATE.waiting.icon .. " 対応待ち " .. attention .. " 件" .. RESET)
    else
        add(" " .. ansi_fg(GRAY) .. "対応待ちなし" .. RESET)
    end
    if #summary > 0 then add(" " .. table.concat(summary, "  ") .. RESET) end
    add(ansi_fg("#3b4252") .. " " .. string.rep("─", inner) .. RESET)
    if #items == 0 then
        add(ansi_fg(GRAY) .. "  (セッションなし)" .. RESET)
    end

    -- ワークスペースが複数あるときだけ見出しにワークスペース名を出す
    local workspaces = {}
    for _, it in ipairs(items) do workspaces[it.workspace] = true end
    local first_ws = next(workspaces)
    local multi_ws = first_ws ~= nil and next(workspaces, first_ws) ~= nil

    local groups = tree.build(items, idx or tree.load())
    for _, g in ipairs(groups) do
        local ws = (multi_ws and g.rows[1]) and (g.rows[1].item.workspace .. ":") or ""
        local num = ws .. tostring(g.tab_index)
        add(" " .. ansi_fg(HEAD) .. num .. " " .. wezterm.truncate_right(g.title, math.max(inner - #num - 1, 4)) .. RESET)
        for _, r in ipairs(g.rows) do
            local it = r.item
            local st = STATE[it.state]
            local t = elapsed(it.since, now)
            local prefix = r.depth > 0 and ("   " .. ansi_fg(TREE_LINE) .. (r.last and "└ " or "├ ") .. RESET) or "  "
            local prefix_cols = r.depth > 0 and 5 or 2
            -- アイコン(1)+ 空白(1)+ 名前 + 経過時間
            local tail = t ~= "" and (" " .. t) or ""
            local budget = math.max(inner + 1 - prefix_cols - 2 - #tail, 4)
            local attn = it.state == "waiting" or it.state == "done"
            add(prefix .. ansi_fg(st.color) .. st.icon .. " "
                .. ansi_fg(attn and st.color or TEXT) .. wezterm.truncate_right(r.name, budget) .. RESET
                .. (tail ~= "" and (ansi_fg(GRAY) .. tail .. RESET) or ""))
        end
    end
    return table.concat(lines, "\n") .. "\n"
end

local function sidebar_enabled()
    return wezterm.GLOBAL.agent_sidebar_disabled ~= true
end

local function remember_sidebar(p)
    local known = wezterm.GLOBAL.agent_sidebar_panes or {}
    known[tostring(p:pane_id())] = true
    wezterm.GLOBAL.agent_sidebar_panes = known
end

-- サイドバーペインに "q" を送って終了させる(スクリプト側が q で exit する)
local function close_sidebar(p)
    p:send_text("q")
end

local function each_pane(fn)
    for _, win in ipairs(wezterm.mux.all_windows()) do
        for _, tab in ipairs(win:tabs()) do
            for _, p in ipairs(tab:panes()) do fn(p) end
        end
    end
end

-- 全サイドバーを描き直す(内容・幅が前回と同じペインは何もしない)
-- 全サイドバーを描き直す(内容・サイズが前回と同じペインは何もしない)
--   ウィンドウのリサイズ中はペインが一瞬細くなり、WezTerm のリフローで中身が崩れるため
--   window-resized で drawn を空にして必ず描き直す
local drawn = {} -- pane_id -> { text, cols, rows }
local function draw_sidebars(items)
    local now = os.time()
    each_pane(function(p)
        if not is_sidebar(p) then return end
        local dims = p:get_dimensions()
        local text = M.render_sidebar(items, dims.cols, now)
        local id = p:pane_id()
        local last = drawn[id]
        if last and last.text == text and last.cols == dims.cols and last.rows == dims.viewport_rows then return end
        local body = text:gsub("\n", "\r\n")
        -- カーソル非表示 + 自動折り返し無効 + 画面とスクロールバックを消去 の後に本文
        p:inject_output("\27[?25l\27[?7l\27[H\27[2J\27[3J" .. body)
        drawn[id] = { text = text, cols = dims.cols, rows = dims.viewport_rows }
    end)
end

-- アクティブタブにサイドバーが無ければ左端に差し込む/不要なら閉じる
local function ensure_sidebar(window)
    local tab = window:mux_window():active_tab()
    if not tab then return end
    local sidebars, others = {}, {}
    for _, p in ipairs(tab:panes()) do
        table.insert(is_sidebar(p) and sidebars or others, p)
    end

    if not sidebar_enabled() or #others == 0 then
        for _, p in ipairs(sidebars) do close_sidebar(p) end
        return
    end
    -- 重複して作られていたら1つ残して閉じる
    for i = 2, #sidebars do close_sidebar(sidebars[i]) end
    if #sidebars > 0 then
        -- 幅の自動調整はしない: wezterm cli adjust-pane-size は --pane-id ではなく
        -- タブのアクティブペインを動かすため、入力中のペインが縮み続けてしまう
        return
    end

    -- top_level split の size をセル数で渡すと、ペインが複数あるタブで幅が崩れるため
    -- タブ全体の幅に対する割合で指定する
    local tab_cols = tab:get_size().cols
    local fraction = math.min(math.max(M.SIDEBAR_COLS / math.max(tab_cols, 1), 0.05), 0.5)
    local active = tab:active_pane()
    local ok, new_pane = pcall(function()
        return active:split({
            direction = "Left",
            top_level = true,
            size = fraction,
            args = { "/bin/bash", SIDEBAR_SCRIPT },
        })
    end)
    if ok and new_pane then
        remember_sidebar(new_pane)
        active:activate() -- フォーカスは元のペインに戻す
    end
end

-- サイドバーの表示/非表示切り替え
function M.toggle_sidebar()
    return wezterm.action_callback(function(window, pane)
        wezterm.GLOBAL.agent_sidebar_disabled = sidebar_enabled()
        if not sidebar_enabled() then
            each_pane(function(p) if is_sidebar(p) then close_sidebar(p) end end)
        else
            ensure_sidebar(window)
            draw_sidebars(M.collect())
        end
    end)
end

-- 旧方式(ファイルを毎秒読むスクリプト)のサイドバーが残っていたら閉じて作り直させる
local function migrate_sidebars()
    if wezterm.GLOBAL.agent_sidebar_version == SIDEBAR_VERSION then return end
    each_pane(function(p) if is_sidebar(p) then close_sidebar(p) end end)
    wezterm.GLOBAL.agent_sidebar_panes = {}
    wezterm.GLOBAL.agent_sidebar_version = SIDEBAR_VERSION
end

function M.setup()
    wezterm.on("update-status", function(window, pane)
        migrate_sidebars()
        ensure_sidebar(window)
        local items = M.collect()
        draw_sidebars(items)

        -- 右ステータス: 切り取り中表示(ADR 0005) + キーテーブル表示 + エージェント状態のサマリ
        local cells = {}
        -- pane_move は agents を require しているので、ファイル先頭で require すると循環する。ここで遅延 require する
        --   status_label は切り取りが無いのに残った差し込み用のキーテーブルも片付けるので window を渡す
        local cut_label = require("pane_move").status_label(window)
        if cut_label ~= "" then
            table.insert(cells, { Text = cut_label })
        end
        local kt = window:active_key_table()
        -- insert_pending(切り取り中の Esc 待ち)は「✂ 移動待ち」と重複するので出さない
        if kt and kt ~= "insert_pending" then
            table.insert(cells, { Text = "TABLE: " .. kt .. "  " })
        end
        local count = {}
        for _, it in ipairs(items) do
            count[it.state] = (count[it.state] or 0) + 1
        end
        for _, key in ipairs({ "waiting", "done", "running", "idle", "unknown" }) do
            if count[key] then
                table.insert(cells, { Foreground = { Color = STATE[key].color } })
                table.insert(cells, { Text = STATE[key].icon .. " " .. count[key] .. "  " })
            end
        end
        window:set_right_status(wezterm.format(cells))
        -- タブバー左: フルスクリーン中はウィンドウ名(window_name.lua)、続けてサイドバー無効時だけエージェント一覧
        window:set_left_status(require("window_name").left_status(window) .. (sidebar_enabled() and "" or M.left_status()))
    end)

    -- フルスクリーン切り替えなどでウィンドウのサイズが変わったら、全サイドバーを描き直す
    wezterm.on("window-resized", function(window, pane)
        drawn = {}
        draw_sidebars(M.collect())
    end)

    wezterm.on("user-var-changed", function(window, pane, name, value)
        if name ~= "agent_state" then return end
        -- hooks から状態が届いたら即座に描き直す
        invalidate()
        draw_sidebars(M.collect())

        -- 裏のペインが入力待ち/完了になったら通知
        local state = parse_state(value)
        if state ~= "waiting" and state ~= "done" then return end
        local active = window:active_pane()
        if window:is_focused() and active and active:pane_id() == pane:pane_id() then return end
        window:toast_notification(
            "Agent: " .. STATE[state].label,
            cwd_short(pane) .. " (" .. window:active_workspace() .. ")",
            nil, 4000)
    end)
end

return M
