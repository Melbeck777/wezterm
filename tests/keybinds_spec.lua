-- luajit tests/keybinds_spec.lua で実行する(wezterm モジュールはスタブ)
package.path = "./?.lua;./tests/?.lua;" .. package.path
package.loaded.wezterm = require("stub")
local kb = require("keybinds")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end

-- mods の表記ゆれ("SHIFT|CTRL" と "CTRL|SHIFT"、nil と "NONE")をそろえる
local function norm(mods)
    if not mods or mods == "NONE" then return "" end
    local parts = {}
    for m in mods:gmatch("[^|]+") do table.insert(parts, m) end
    table.sort(parts)
    return table.concat(parts, "|")
end

local function find(list, key, mods)
    for _, k in ipairs(list) do
        if k.key == key and norm(k.mods) == norm(mods) then return k end
    end
end

local function no_duplicates(name, list)
    local seen, dup = {}, {}
    for _, k in ipairs(list) do
        local id = k.key .. "+" .. norm(k.mods)
        if seen[id] then table.insert(dup, id) end
        seen[id] = true
    end
    check(name .. " に重複なし" .. (#dup > 0 and (" (" .. table.concat(dup, ", ") .. ")") or ""), #dup == 0)
end

no_duplicates("keys", kb.keys)
for name, list in pairs(kb.key_tables) do
    no_duplicates("key_tables." .. name, list)
end

-- 追加したバインド
for _, key in ipairs({ "h", "j", "k", "l" }) do
    local k = find(kb.keys, key, "SUPER")
    check("Super+" .. key .. " は入れ替え(callback)", k and k.action.name == "callback")
end
local s = find(kb.keys, "s", "SUPER")
check("Super+s は PaneSelect SwapWithActive", s and s.action.name == "PaneSelect" and s.action.args.mode == "SwapWithActive")
local m = find(kb.keys, "m", "SUPER")
check("Super+m は move_pane テーブル", m and m.action.name == "ActivateKeyTable" and m.action.args.name == "move_pane")
local mt = kb.key_tables.move_pane
check("move_pane テーブルがある", mt ~= nil)
check("move_pane: t は callback", mt and find(mt, "t") and find(mt, "t").action.name == "callback")
check("move_pane: w は callback", mt and find(mt, "w") and find(mt, "w").action.name == "callback")
check("move_pane: Escape で抜けられる", mt and find(mt, "Escape") ~= nil)

-- pane 差し込み(ADR 0005)
local ins = find(kb.keys, "i", "LEADER")
check("LEADER+i は差し込み(callback)", ins and ins.action.name == "callback")
local it = kb.key_tables.insert_pane
check("insert_pane テーブルがある", it ~= nil)
for _, key in ipairs({ "h", "j", "k", "l" }) do
    check("insert_pane: " .. key .. " は callback", it and find(it, key) and find(it, key).action.name == "callback")
end
check("insert_pane: Escape で取り消し(callback)", it and find(it, "Escape") and find(it, "Escape").action.name == "callback")
local ip = kb.key_tables.insert_pending
check("insert_pending テーブルがある", ip ~= nil)
check("insert_pending: Escape で取り消し(callback)", ip and find(ip, "Escape") and find(ip, "Escape").action.name == "callback")
check("insert_pending: Escape だけ(他のキーは普段どおり)", ip and #ip == 1)

-- 既存のバインドを壊していない
check("Super+t は新規タブのまま", find(kb.keys, "t", "SUPER").action.name == "table")
check("Super+c はコピーのまま", find(kb.keys, "c", "SUPER").action.name == "CopyTo")
-- フォーカスの方向移動: サイドバーを飛ばす callback に置き換え(ADR 0008)
for _, key in ipairs({ "h", "j", "k", "l" }) do
    local b = find(kb.keys, key, "LEADER")
    check("LEADER+" .. key .. " はサイドバーを飛ばす移動(callback)", b and b.action.name == "callback")
    local ap = kb.key_tables.activate_pane
    check("activate_pane: " .. key .. " もサイドバーを飛ばす移動(callback)", ap and find(ap, key) and find(ap, key).action.name == "callback")
end
check("Ctrl+Shift+[ は PaneSelect のまま(マウス・PaneSelect は塞がない)", find(kb.keys, "[", "CTRL|SHIFT").action.name == "PaneSelect")

-- ウィンドウ名(ADR 0004)
local wn = find(kb.keys, ",", "LEADER")
check("LEADER+, はウィンドウ名の入力(PromptInputLine)", wn and wn.action.name == "PromptInputLine")
local tn = find(kb.keys, ".", "LEADER")
check("LEADER+. はタブ名の入力(PromptInputLine)", tn and tn.action.name == "PromptInputLine")
check("LEADER+$ はワークスペース名変更のまま", find(kb.keys, "$", "LEADER").action.name == "PromptInputLine")

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("all passed")
