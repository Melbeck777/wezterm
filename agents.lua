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

-- サイドバーを作ってよいか(純粋関数)。history = そのタブでサイドバーを作った時刻(秒)のリスト
--   作ったサイドバーがすぐ終了する(スクリプトが無い・落ちる)と、update-status のたびに作り直して画面全体がちらつく
--   (try-pr.sh の試し用ウィンドウで 15 秒に 1725 回)。直近 SIDEBAR_RETRY_WINDOW 秒に SIDEBAR_RETRY_MAX 回作っていたら、古いものが窓から外れるまで作らない
--   戻り値: 作ってよいか, 直近の履歴(古いものを捨てたもの)
M.SIDEBAR_RETRY_MAX = 3
M.SIDEBAR_RETRY_WINDOW = 10
function M.sidebar_create_allowed(history, now)
    local recent = {}
    for _, t in ipairs(history or {}) do
        if now - t < M.SIDEBAR_RETRY_WINDOW then table.insert(recent, t) end
    end
    return #recent < M.SIDEBAR_RETRY_MAX, recent
end

-- サイドバーのスクリプトがあるか(起動中は変わらないので 1 回だけ確かめる)
--   wezterm.config_dir は設定ファイルのあるディレクトリ。別の場所のラッパーから読ませると scripts/ が無い
local script_ok
local function sidebar_script_ok()
    if script_ok == nil then
        local f = io.open(SIDEBAR_SCRIPT, "r")
        script_ok = f ~= nil
        if f then f:close() else wezterm.log_warn("agents: サイドバーのスクリプトがありません: " .. SIDEBAR_SCRIPT) end
    end
    return script_ok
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

-- サイドバーを差し込む pane を選ぶ(純粋関数。infos は panes_with_info を {index,left,top,width,height} にしたもの)
--   WezTerm 20240203 の top_level 分割は、pane が複数あるタブでタブの幅(tab:get_size())を狂わせ、
--   次のリサイズで「サイドバー幅 + 1」列はみ出す(ADR 0007)。なので左上の pane(葉)を通常の分割で左に割る。
--   それが上から下まである pane なら全高のサイドバーになる(full)。左端の列が上下に分かれていれば左上の pane の高さだけ
--   戻り値: { index, full, fraction }(fraction は割る pane の幅に対する割合)。対象が無ければ nil
function M.sidebar_split_target(infos)
    local target, bottom = nil, 0
    for _, p in ipairs(infos) do
        if p.left == 0 and p.top == 0 then target = p end
        bottom = math.max(bottom, p.top + p.height)
    end
    if not target then return nil end
    local fraction = math.min(math.max(M.SIDEBAR_COLS / math.max(target.width, 1), 0.05), 0.5)
    return { index = target.index, full = target.height >= bottom, fraction = fraction }
end

-- サイドバーの幅を want 列へ戻す手順(純粋関数)
--   戻り値: { { index, direction, amount }, ... }(上から順に「その pane をアクティブにして AdjustPaneSize」)/ 直さないなら nil
--   meta: サイドバーの作り方(ensure_sidebar が記録)。{ nested = true, sibling = <割った pane の id> } / nil = タブ直下(従来の作り方)
--
--   WezTerm 20240203 の動き(ADR 0007。テスト用 GUI のログで確認):
--   - ウィンドウのリサイズの増減は、サイドバーと「その右側の一番左の pane」が半分ずつ受け持つ(右側の他の列は変わらない)
--   - サイドバーの境目を AdjustPaneSize で動かすと、増減は右側の「一番右の pane」に行く
--   そのままだと、広げたときに右の列へ渡した分を、縮めたときに WezTerm が一番左の列から削り、左の列が 1 列に潰れる。
--   なので右側が 2 列のときは、左の列の境目も同じだけ逆に動かし、増減を一番左の列に寄せる(縮めても元に戻る)。
--   2 手の順は、どの手でも右の列が狭くならないように選ぶ。
--   右側が 3 列以上のときは直さない(下のコメント)。
--   境目を確実に動かせない形(左の列に全幅の pane が無い・割った pane がさらに割られた等)や、直すと pane が
--   MIN_PANE_COLS 列より狭くなるときは直さない(補正を控える)。±1 列は許す(毎回動かさないため)。サイドバーは右側との合計の半分まで
local MIN_PANE_COLS = 10 -- 直した結果、どの pane もこれより狭くしない
local function step(index, delta)
    return { index = index, direction = delta > 0 and "Right" or "Left", amount = math.abs(delta) }
end

function M.sidebar_width_plan(infos, want, meta)
    local sb
    local others = {}
    for _, p in ipairs(infos) do
        if p.sidebar then sb = sb or p else table.insert(others, p) end
    end
    if not sb or #others == 0 then return nil end
    local rest_left = sb.left + sb.width + 1
    local function rows_overlap(p) return p.top < sb.top + sb.height and sb.top < p.top + p.height end

    if meta and meta.nested then
        -- 左端の pane を割って作ったサイドバー: 割った pane(sibling)が 1 枚のまま隣にあるときだけ直す
        local sib
        for _, p in ipairs(others) do
            if p.id == meta.sibling then sib = p end
        end
        if not sib or sib.left ~= rest_left or sib.top ~= sb.top or sib.height ~= sb.height then return nil end
        for _, p in ipairs(others) do
            -- サイドバーより後にできた pane が sibling のすぐ右にある = sibling が右に割られたかもしれない
            if p.id and sb.id and p.id > sb.id and p.left == sib.left + sib.width + 1 and rows_overlap(p) then return nil end
        end
        local target = math.min(want, math.floor((sb.width + sib.width) / 2))
        local d = target - sb.width
        if math.abs(d) <= 1 or sib.width - d < MIN_PANE_COLS then return nil end
        return { step(sb.index, d) }
    end

    -- タブ直下のサイドバー: 左端・全高で、他の pane はすべて右側にある
    local bottom, right = 0, 0
    for _, p in ipairs(infos) do
        bottom = math.max(bottom, p.top + p.height)
        right = math.max(right, p.left + p.width)
    end
    if sb.left ~= 0 or sb.top ~= 0 or sb.height < bottom then return nil end
    for _, p in ipairs(others) do
        if p.left < rest_left then return nil end
    end
    local target = math.min(want, math.floor((right - sb.left - 1) / 2))
    local d = target - sb.width
    if math.abs(d) <= 1 then return nil end

    -- 右側の縦の切れ目(上から下までどの pane も跨いでいない区切りの列)
    local cuts, seen = {}, {}
    for _, p in ipairs(others) do
        local s = p.left - 1
        if p.left > rest_left and not seen[s] then
            seen[s] = true
            local crossed = false
            for _, q in ipairs(others) do
                if q.left <= s and s <= q.left + q.width - 1 then crossed = true; break end
            end
            if not crossed then table.insert(cuts, s) end
        end
    end

    if #cuts == 0 then
        -- 1 列: どの pane も右側の全幅(縦に積んだだけ)なら、増減はそのまま全 pane に行く
        for _, p in ipairs(others) do
            if p.left ~= rest_left or p.left + p.width ~= right then return nil end
            if p.width - d < MIN_PANE_COLS then return nil end
        end
        return { step(sb.index, d) }
    end
    -- 3 列以上は直さない: 分割の入れ子が右寄り(H[左列, H[2 列目, 3 列目]])なら 2 手目で戻せるが、
    -- 左寄り(H[H[左列, 2 列目], 3 列目])だと 2 手目が 2 列目から取り、2 列目が細っていく。形からは見分けられない
    -- (テスト用 GUI で確認。直さなければ origin/main と同じく、サイドバーは広がっても元の大きさに戻せば戻る)
    if #cuts >= 2 then return nil end
    -- 2 列: 左の列に全幅の pane(その列の中では縦にしか割られていない)があれば、そこから境目を動かせる
    local col_width = cuts[1] - rest_left
    local leaf
    for _, p in ipairs(others) do
        if p.left == rest_left and p.width == col_width then leaf = leaf or p end
    end
    if not leaf then return nil end
    -- 左の列は最終的に d だけ増減する(d > 0 で減る)
    if col_width - d < MIN_PANE_COLS then return nil end
    -- 右の列が途中で狭くならない順に動かす(右の列は最後に元の幅へ戻る):
    --   サイドバーを縮める(d < 0): サイドバー → 右の列が広がる → 左の列の境目を右へ(右の列から左の列へ)
    --   サイドバーを広げる(d > 0): 左の列の境目を左へ(左の列から右の列へ) → サイドバー → 右の列が戻る
    --   (以前はいつもサイドバーから動かし、d > 0 で右の列が一時的に d 列減るため、右の列が狭いと直せずサイドバーが 1 列のまま残った)
    if d < 0 then return { step(sb.index, d), step(leaf.index, -d) } end
    return { step(leaf.index, -d), step(sb.index, d) }
end

-- サイドバーを全高にするための移し直しの手順(純粋関数。ADR 0011)
--   ADR 0007 の作り方(左上の pane を左に割る)では、左端の列が上下に分かれたタブでサイドバーが左上の pane の高さだけになり、
--   その下に pane が全幅で入り込む。Lua には pane を移す API が無いので、cli(scripts/pane-move.sh relayout)で
--   サイドバーの相方 A 以外の pane を、A を起点に元の配置のまま写して移し直す。
--   手順はサイドバー以外の全 pane(相方を含む)を一時タブへ退避してから前から順に戻す前提(pane-move.sh relayout)。
--   1 手目は相方をサイドバーの右へ(サイドバーが SIDEBAR_COLS 列になる割合で)。
--   配置の座標からは分割の木が分からないので、上から下(左から右)まで通る切れ目で再帰的に二つに分け、
--   分けるたびに「後ろ側の左上の pane を、前側の起点 pane の下(右)へ、元の割合で移す」を 1 手とする(横の切れ目を先に)。
--   infos: pane_infos と同じ形 { index, id, left, top, width, height, sidebar }
--   戻り値: { { pane, anchor, dir = "bottom"|"right", percent = 1..99 }, ... }(前から順に行う)/ 直さない・直せないなら nil
function M.full_height_plan(infos)
    local sb
    local others = {}
    for _, p in ipairs(infos) do
        if p.sidebar then sb = sb or p else table.insert(others, p) end
    end
    if not sb or #others == 0 then return nil end
    local bottom = 0
    for _, p in ipairs(infos) do bottom = math.max(bottom, p.top + p.height) end
    if sb.left == 0 and sb.top == 0 and sb.height >= bottom then return nil end -- すでに全高
    if sb.left ~= 0 or sb.top ~= 0 then return nil end

    -- 相方: サイドバーの右隣で、上端・高さがサイドバーと同じ 1 枚の pane(割られていたら写し方が決まらないので直さない)
    local partner
    for _, p in ipairs(others) do
        if p.left == sb.left + sb.width + 1 and p.top == sb.top and p.height == sb.height then partner = p; break end
    end
    if not partner then return nil end

    -- 仮の配置: サイドバーが無かったときの形(相方がサイドバーの場所まで広がっている)
    local set = {}
    for _, p in ipairs(others) do
        local c = { id = p.id, left = p.left, top = p.top, width = p.width, height = p.height }
        if p == partner then
            c.left = sb.left
            c.width = p.width + sb.width + 1
        end
        table.insert(set, c)
    end

    local moves = {}
    local function clamp(x) return math.min(math.max(math.floor(x + 0.5), 1), 99) end
    local function bounds(s)
        local r = { left = math.huge, top = math.huge, right = 0, bottom = 0 }
        for _, p in ipairs(s) do
            r.left = math.min(r.left, p.left)
            r.top = math.min(r.top, p.top)
            r.right = math.max(r.right, p.left + p.width)
            r.bottom = math.max(r.bottom, p.top + p.height)
        end
        return r
    end
    -- 区切り(横なら top/height、縦なら left/width)で最小の有効な切れ目を返す
    local function find_cut(s, r, pos, len)
        local best
        for _, p in ipairs(s) do
            if p[pos] > r[pos] then
                local c = p[pos] - 1
                local ok = true
                for _, q in ipairs(s) do
                    if not (q[pos] + q[len] <= c or q[pos] >= c + 1) then ok = false; break end
                end
                if ok and (not best or c < best) then best = c end
            end
        end
        return best
    end

    -- 起点(anchor)は set の左上の pane。その手順の時点でまだ割られていない(set の領域全体を占めている)
    local function split(s, anchor_id)
        if #s == 1 then return true end
        local r = bounds(s)
        local pos, len, dir, far = "top", "height", "bottom", "bottom"
        local c = find_cut(s, r, pos, len)
        if not c then
            pos, len, dir, far = "left", "width", "right", "right"
            c = find_cut(s, r, pos, len)
        end
        if not c then return false end -- 2 枚以上なのに切れ目で分けられない
        local first, second = {}, {}
        for _, p in ipairs(s) do
            table.insert(p[pos] < c and first or second, p)
        end
        local r2 = bounds(second)
        local f
        for _, p in ipairs(second) do
            if p.left == r2.left and p.top == r2.top then f = p; break end
        end
        if not f then return false end
        local start = r[pos] -- r.top / r.left
        table.insert(moves, {
            pane = f.id,
            anchor = anchor_id,
            dir = dir,
            percent = clamp(100 * (r[far] - (c + 1)) / (r[far] - start)),
        })
        return split(first, anchor_id) and split(second, f.id)
    end

    -- 最初の 1 手: 相方をサイドバーの右へ戻す。全 pane を退避するとタブにはサイドバーだけが残るので、
    -- ここでサイドバーの幅をちょうど want 列にできる(残りは元の割合で写す)。
    -- 相方の下を割る形だと、細い相方を割ったサイドバーが細いまま残り、LEADER b で消して戻すたびに左の列が痩せた(テスト用 GUI)
    local whole = bounds(set)
    local W = whole.right - whole.left
    local want = math.min(M.SIDEBAR_COLS, math.floor((W - 1) / 2))
    table.insert(moves, { pane = partner.id, anchor = sb.id, dir = "right", percent = clamp(100 * (W - want - 1) / W) })
    if not split(set, partner.id) then return nil end
    return moves
end

-- 移し直しをしてよいか(純粋関数。sidebar_create_allowed と同じ形)。直らない形で移し直しを繰り返さないための回数制限
--   戻り値: してよいか, 直近の履歴(古いものを捨てたもの)
M.RELAYOUT_MAX = 2
M.RELAYOUT_WINDOW = 30
M.RELAYOUT_GUARD = 3 -- 移し直しを始めたタブは、この秒数のあいだ移し直し・幅の補正をしない(cli の移動が終わるのを待つ)
function M.relayout_allowed(history, now)
    local recent = {}
    for _, t in ipairs(history or {}) do
        if now - t < M.RELAYOUT_WINDOW then table.insert(recent, t) end
    end
    return #recent < M.RELAYOUT_MAX, recent
end

-- pane の合計幅がタブの幅を超えている列数(純粋関数)。top_level 分割で一度ずれたタブは Lua からは直せない(ADR 0007)
function M.tab_overflow(infos, tab_cols)
    local max_right = 0
    for _, p in ipairs(infos) do max_right = math.max(max_right, p.left + p.width) end
    return math.max(max_right - tab_cols, 0)
end

-- panes_with_info を純粋関数に渡せる形にする(pane も持たせる)
local function pane_infos(tab)
    local list = {}
    for _, i in ipairs(tab:panes_with_info()) do
        table.insert(list, {
            index = i.index,
            left = i.left,
            top = i.top,
            width = i.width,
            height = i.height,
            is_active = i.is_active,
            is_zoomed = i.is_zoomed,
            pane = i.pane,
            id = i.pane:pane_id(),
            sidebar = is_sidebar(i.pane),
        })
    end
    return list
end

-- アクティブタブにサイドバーが無ければ左端に差し込む/不要なら閉じる。そのタブと pane 一覧を返す
local giveup = {} -- tab_id -> true(作り直しを控えたことを知らせた。1 タブ 1 回)
local relayout_until = {} -- tab_id -> この時刻(秒)までは移し直し中(ADR 0011)
local function ensure_sidebar(window)
    local tab = window:mux_window():active_tab()
    if not tab then return nil, nil end
    -- 移し直しの途中はタブにサイドバーだけが残る瞬間がある。ここで「他の pane が無い」と閉じないよう、何もしない
    if relayout_until[tab:tab_id()] and relayout_until[tab:tab_id()] > os.time() then return tab, nil end
    local infos = pane_infos(tab)
    local sidebars, others = {}, {}
    for _, i in ipairs(infos) do
        table.insert(i.sidebar and sidebars or others, i)
    end

    if not sidebar_enabled() or #others == 0 then
        for _, i in ipairs(sidebars) do close_sidebar(i.pane) end
        return tab, infos
    end
    -- 重複して作られていたら1つ残して閉じる
    for n = 2, #sidebars do close_sidebar(sidebars[n].pane) end
    if #sidebars > 0 then return tab, infos end

    local target = M.sidebar_split_target(others)
    if not target then return tab, infos end
    if not sidebar_script_ok() then return tab, infos end
    local tries = wezterm.GLOBAL.agent_sidebar_tries or {}
    local tab_key = tostring(tab:tab_id())
    local allowed, recent = M.sidebar_create_allowed(tries[tab_key], os.time())
    if not allowed then
        if not giveup[tab_key] then
            giveup[tab_key] = true
            wezterm.log_warn("agents: サイドバーがすぐ終了するため、タブ " .. tab_key .. " では作り直しを控えます")
            window:toast_notification("agents", "サイドバーがすぐ終了するため、作り直しを控えています(10 秒に 3 回まで)", nil, 6000)
        end
        return tab, infos
    end
    table.insert(recent, os.time())
    tries[tab_key] = recent
    wezterm.GLOBAL.agent_sidebar_tries = tries
    local active = tab:active_pane()
    local ok, new_pane = pcall(function()
        return infos[target.index + 1].pane:split({
            direction = "Left",
            size = target.fraction,
            args = { "/bin/bash", SIDEBAR_SCRIPT },
        })
    end)
    if ok and new_pane then
        remember_sidebar(new_pane)
        -- pane が 1 つだけのタブを割ったサイドバーはタブ直下になる(記録しない)。
        -- pane が複数あるタブでは割った pane と組になる(幅の直し方が違うので覚えておく。sidebar_width_plan)
        if #others > 1 then
            local meta = wezterm.GLOBAL.agent_sidebar_meta or {}
            meta[tostring(new_pane:pane_id())] = { nested = true, sibling = infos[target.index + 1].id }
            wezterm.GLOBAL.agent_sidebar_meta = meta
        end
        active:activate() -- フォーカスは元のペインに戻す
    end
    return tab, infos
end

-- サイドバーの幅を 28 列へ戻す(タブのサイズ・pane の数が前回と変わったときだけ)・ずれたタブを知らせる
--   AdjustPaneSize はタブのアクティブ pane に効くので、手順ごとに対象の pane を一度アクティブにしてから送り、最後に元に戻す。
--   act.Multiple にまとめると GUI が固まった(ADR 0007)ので、perform_action を 1 つずつ送る(GUI が順に処理する)
local checked = {} -- tab_id -> M.check_key(...)

-- 幅・全高を確かめ直すかを決めるキー(純粋関数)。タブのサイズ・pane の数・サイドバーの pane id
--   サイドバーの id を入れないと、LEADER b で消して戻したタブ(サイズも pane の数も前と同じ)を確かめず、
--   戻したサイドバーが全高にも 28 列にもならなかった(テスト用 GUI で発見。ADR 0011)
function M.check_key(cols, rows, infos)
    local sb = "-"
    for _, i in ipairs(infos) do
        if i.sidebar then sb = tostring(i.id); break end
    end
    return cols .. "x" .. rows .. "/" .. #infos .. "/" .. sb
end
local warned = {}  -- tab_id -> true(ずれの通知は 1 タブ 1 回)

-- サイドバーを全高にする移し直し(ADR 0011)
--   pane_move.lua と同じ scripts/pane-move.sh を使う。pane_move は agents を require しているので、
--   ここで require すると循環する。スクリプトと wezterm 実行ファイルの場所は pane_move.lua と同じ式で求める
local PANE_MOVE_SCRIPT = wezterm.config_dir .. "/scripts/pane-move.sh"
local WEZTERM_BIN = wezterm.executable_dir .. "/wezterm"
local relayout_giveup = {} -- サイドバーの pane id -> true(回数制限を超えたことのログは 1 タブ 1 回)
local function start_relayout(window, tab, infos, moves, active)
    local tab_id = tab:tab_id()
    local tab_key = tostring(tab_id)
    -- 回数はサイドバーごとに数える。LEADER b で消して戻すと新しいサイドバーになるので、続けて戻しても毎回直す。
    -- 同じサイドバーで直らないとき(cli の失敗など)だけ止まる(タブごとに数えると、30 秒に 3 回戻したとき 3 回目が直らなかった)
    local sb_key = tab_key
    for _, i in ipairs(infos) do
        if i.sidebar then sb_key = tostring(i.id); break end
    end
    local tries = wezterm.GLOBAL.agent_relayout_tries or {}
    local now = os.time()
    local allowed, recent = M.relayout_allowed(tries[sb_key], now)
    if not allowed then
        if not relayout_giveup[sb_key] then
            relayout_giveup[sb_key] = true
            wezterm.log_warn("agents: タブ " .. tab_key .. " のサイドバーを全高に直せないため、移し直しを控えます("
                .. M.RELAYOUT_WINDOW .. " 秒に " .. M.RELAYOUT_MAX .. " 回まで)")
        end
        return
    end
    table.insert(recent, now)
    tries[sb_key] = recent
    wezterm.GLOBAL.agent_relayout_tries = tries

    -- 移し直した後のサイドバーはタブ直下になる(幅の補正はタブ直下の手順を使う)ので、作り方の記録を消す
    local meta = wezterm.GLOBAL.agent_sidebar_meta or {}
    for _, i in ipairs(infos) do
        if i.sidebar then meta[tostring(i.id)] = nil; break end
    end
    wezterm.GLOBAL.agent_sidebar_meta = meta

    relayout_until[tab_id] = now + M.RELAYOUT_GUARD
    checked[tab_id] = nil

    local active_id = active and active.id or tab:active_pane():pane_id()
    local args = { "/bin/sh", PANE_MOVE_SCRIPT, WEZTERM_BIN, "relayout", tostring(active_id) }
    for _, m in ipairs(moves) do
        table.insert(args, string.format("%d:%d:%s:%d", m.pane, m.anchor, m.dir, m.percent))
    end
    -- 手順は順番どおりに行う必要があるので、1 プロセスにまとめて渡す(別々に起動すると順番が保証されない)
    wezterm.background_child_process(args)
    wezterm.log_info("agents: タブ " .. tab_key .. " のサイドバーを全高にするため pane を移し直します(" .. #moves .. " 手)")
end
local function keep_sidebar_width(window, pane, tab, infos)
    if not tab or not infos or not sidebar_enabled() then return end
    local size = tab:get_size()
    local key = M.check_key(size.cols, size.rows, infos)
    local id = tab:tab_id()
    if checked[id] == key then return end
    checked[id] = key
    local active
    for _, i in ipairs(infos) do
        if i.is_zoomed then return end -- ズーム中は位置が当てにならない
        if i.is_active then active = i end
    end

    -- サイドバーが全高でなければ移し直す(ADR 0011)。移し直した後の幅は次の確認で直す
    if relayout_until[id] and relayout_until[id] > os.time() then
        checked[id] = nil -- 移し直しの途中は配置が当てにならない。終わったら次の update-status で確かめ直す
        return
    end
    local moves = M.full_height_plan(infos)
    if moves then
        start_relayout(window, tab, infos, moves, active)
        return
    end

    if not warned[id] and M.tab_overflow(infos, size.cols) > 0 then
        warned[id] = true
        window:toast_notification("agents",
            "このタブは pane の幅がずれています(WezTerm の不具合)。右端が切れたら、タブを作り直してください", nil, 6000)
    end

    local meta
    for _, i in ipairs(infos) do
        if i.sidebar then meta = (wezterm.GLOBAL.agent_sidebar_meta or {})[tostring(i.id)]; break end
    end
    local steps = M.sidebar_width_plan(infos, M.SIDEBAR_COLS, meta)
    if not steps or not active then return end
    for _, st in ipairs(steps) do
        window:perform_action(act.ActivatePaneByIndex(st.index), pane)
        window:perform_action(act.AdjustPaneSize({ st.direction, st.amount }), pane)
    end
    window:perform_action(act.ActivatePaneByIndex(active.index), pane)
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
        local tab, infos = ensure_sidebar(window)
        -- 毎回の処理はタブのサイズと前回値の比較だけ(変わったときだけ幅を直す)
        keep_sidebar_width(window, pane, tab, infos)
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
