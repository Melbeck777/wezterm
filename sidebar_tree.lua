-- サイドバーの木(タブ → owner → 子タスク)を組み立てる ADR-0009・ADR-0010
--   pane とタスク ID の対応・優先順位は orch.py の記録 ~/Documents/private/todo/.orchestra.json から読む(書かない)
--     owners.{P}.pane_id      … プロジェクト P の owner の pane
--     tasks.{ID}.pane_id      … タスク ID(`{P}/{タスク}`)の pane
--     priority.{P}            … プロジェクトの優先順位(小さいほど上)。無ければタブ番号順
--   負荷: ファイルを読むのは READ_SEC 秒に 1 回まで、中身が前回と同じなら解析しない(update-status から毎秒呼ばれるため)
--   木の組み立て・並べ替え・名前の決め方は純粋関数にしてテストする(tests/sidebar_tree_spec.lua)
local wezterm = require("wezterm")

local M = {}

M.ORCH_PATH = wezterm.home_dir .. "/Documents/private/todo/.orchestra.json"
M.READ_SEC = 5

-- 前後の空白を削った文字列。nil・空・空白だけなら nil
local function present(s)
    if type(s) ~= "string" then return nil end
    local t = s:match("^%s*(.-)%s*$")
    if t == "" then return nil end
    return t
end
M.present = present

-- pane_id を文字列キーにそろえる(JSON の数値と WezTerm の数値の型ゆれ対策)
local function key(id)
    if id == nil then return nil end
    return tostring(math.floor(tonumber(id) or -1))
end

-- .orchestra.json を解析した表 → { panes = { [pane_id] = { id, owner = P|nil } }, priority = { [P] = n } }
--   形が想定と違うところは無視する(壊れていても表示は落とさない)
function M.index(data)
    local idx = { panes = {}, priority = {} }
    if type(data) ~= "table" then return idx end
    if type(data.tasks) == "table" then
        for id, t in pairs(data.tasks) do
            if type(id) == "string" and type(t) == "table" and t.pane_id ~= nil and tonumber(t.pane_id) then
                idx.panes[key(t.pane_id)] = { id = id }
            end
        end
    end
    -- owner はタスクより優先(同じ pane が両方に載っていたら owner として扱う)
    if type(data.owners) == "table" then
        for p, o in pairs(data.owners) do
            if type(p) == "string" and type(o) == "table" and o.pane_id ~= nil and tonumber(o.pane_id) then
                idx.panes[key(o.pane_id)] = { id = p .. "/owner", owner = p }
            end
        end
    end
    if type(data.priority) == "table" then
        for p, n in pairs(data.priority) do
            if type(p) == "string" and type(n) == "number" then idx.priority[p] = n end
        end
    end
    return idx
end

-- ファイルの読み込み(READ_SEC 秒に 1 回、変わったときだけ解析)
--   read(path) -> 文字列|nil、parse(文字列) -> 表 は差し替え可能(テスト用)
local cache = { at = nil, raw = nil, index = M.index(nil) }
local function default_read(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end
local function default_parse(s) return wezterm.json_parse(s) end

function M.load(now, read, parse)
    now = now or os.time()
    if cache.at and now - cache.at < M.READ_SEC then return cache.index end
    cache.at = now
    local ok, raw = pcall(read or default_read, M.ORCH_PATH)
    if not ok or raw == nil then return cache.index end -- 読めないときは前回の値
    if raw == cache.raw then return cache.index end
    local pok, data = pcall(parse or default_parse, raw)
    if not pok or type(data) ~= "table" then return cache.index end -- 書きかけ・壊れているときも前回の値
    cache.raw = raw
    cache.index = M.index(data)
    return cache.index
end

function M.reset_cache() cache = { at = nil, raw = nil, index = M.index(nil) } end

-- タスク ID のプロジェクト部分(`{P}/…` の P)。無ければ nil
function M.project_of(id)
    if type(id) ~= "string" then return nil end
    return id:match("^([^/%s]+)/.")
end

-- タスク ID の後ろ半分(`neovim/coverage` → `coverage`)
function M.short_name(id)
    return (id or ""):match("^[^/]+/(.+)$") or id or ""
end

-- Claude Code のタイトルから先頭の状態記号(✳・スピナー)を除いたセッション名
--   最初の文字が英数字・かな漢字以外の記号 1 文字 + 空白のときだけ除く
function M.session_name(title)
    title = title or ""
    local first, rest = title:match("^([%z\1-\127\194-\244][\128-\191]*)%s+(.*)$")
    if first and #first > 1 then
        -- 2 バイト以上の文字のうち、記号(U+2000〜U+2BFF)だけを状態記号とみなす
        local b1, b2 = first:byte(1, 2)
        if b1 == 0xE2 or (b1 == 0xC2 and b2 == 0xB7) then return present(rest) end
    elseif first == "*" or first == "·" then
        return present(rest)
    end
    return present(title)
end

-- 木を組み立てる(純粋関数)
--   items: collect() の各要素。使う項目: pane_id, window_index, tab_index, tab_title, state, since, title, dir, pos
--   idx: M.index の結果
--   戻り値: 並べ終えたグループの配列
--     { window_index, tab_index, title, project, prio, rows = { { item, name, depth, last, kind } } }
--     kind = "owner" | "child" | "task" | "free"(.orchestra.json に無い pane)
function M.build(items, idx)
    idx = idx or M.index(nil)
    local groups, by_tab = {}, {}
    for _, it in ipairs(items) do
        local gk = (it.window_index or 0) .. ":" .. (it.tab_index or 0)
        local g = by_tab[gk]
        if not g then
            g = { window_index = it.window_index or 0, tab_index = it.tab_index or 0, tab_title = it.tab_title, entries = {} }
            by_tab[gk] = g
            table.insert(groups, g)
        end
        table.insert(g.entries, it)
    end

    for _, g in ipairs(groups) do
        table.sort(g.entries, function(a, b) return (a.pos or 0) < (b.pos or 0) end)
        local owner, tasks, free = nil, {}, {}
        for _, it in ipairs(g.entries) do
            local rec = idx.panes[key(it.pane_id)]
            if rec and rec.owner and not owner then
                owner = { item = it, rec = rec }
            elseif rec then
                table.insert(tasks, { item = it, rec = rec })
            else
                table.insert(free, { item = it })
            end
        end
        local rows = {}
        local function free_name(it)
            return M.session_name(it.title) or present(it.dir) or it.name or "?"
        end
        if owner then
            table.insert(rows, { item = owner.item, name = "owner", depth = 0, kind = "owner" })
            for i, t in ipairs(tasks) do
                table.insert(rows, { item = t.item, name = M.short_name(t.rec.id), depth = 1, last = i == #tasks, kind = "child" })
            end
        else
            for _, t in ipairs(tasks) do
                table.insert(rows, { item = t.item, name = M.short_name(t.rec.id), depth = 0, kind = "task" })
            end
        end
        for _, f in ipairs(free) do
            table.insert(rows, { item = f.item, name = free_name(f.item), depth = 0, kind = "free" })
        end
        g.rows = rows

        -- タブのプロジェクト: owner → タスク ID の先頭 → タブ名の先頭
        g.project = (owner and owner.rec.owner)
            or (tasks[1] and M.project_of(tasks[1].rec.id))
            or M.project_of(g.tab_title)
        g.prio = g.project and idx.priority[g.project] or nil
        -- 見出し: タブ名 → owner なら `{P}/owner`・タスク 1 つならその ID → 最初の pane の名前
        g.title = present(g.tab_title)
            or (owner and owner.rec.id)
            or (#tasks == 1 and tasks[1].rec.id)
            or (rows[1] and rows[1].name)
            or ""
        g.entries = nil
    end

    -- 優先順位あり(小さい順)→ なし。同じならウィンドウ順 → タブ番号順。状態では並べ替えない
    table.sort(groups, function(a, b)
        local pa, pb = a.prio or math.huge, b.prio or math.huge
        if pa ~= pb then return pa < pb end
        if a.window_index ~= b.window_index then return a.window_index < b.window_index end
        return a.tab_index < b.tab_index
    end)
    return groups
end

-- 木を表示順の 1 列にする(ピッカー用)。各要素は { item, name, group }
function M.flatten(groups)
    local list = {}
    for _, g in ipairs(groups) do
        for _, r in ipairs(g.rows) do
            table.insert(list, { item = r.item, name = r.name, group = g, row = r })
        end
    end
    return list
end

return M
