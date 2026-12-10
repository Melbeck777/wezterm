-- タブバーのタブ名(sidebar-order questions.md Q4・Q12)
--   表示名の優先順:
--     1. タブに付けた名前(orch.py の set-tab-title、または LEADER + . で付けた名前。tab:set_title に持つ)
--     2. アクティブ pane が Claude なら、タイトルの先頭の状態記号(✳・スピナー)を除いたセッション名
--     3. それ以外(シェル・Neovim など)はカレントディレクトリ名(oil:// やファイル名は出さない)
--     4. どれも無ければ pane のタイトル
--   format-tab-title から毎回呼ばれるので、PaneInformation の値(WezTerm のメモリ上)だけを使い、OS には問い合わせない
local wezterm = require("wezterm")
local act = wezterm.action
local tree = require("sidebar_tree")

local M = {}

local present = tree.present

-- current_working_dir(Url オブジェクト / "file://host/path" 文字列 / nil)の最後のディレクトリ名
function M.dir_name(cwd)
    if cwd == nil then return nil end
    local path
    if type(cwd) == "userdata" or type(cwd) == "table" then
        local ok, p = pcall(function() return cwd.file_path end)
        path = ok and p or nil
        if not path then path = tostring(cwd) end
    else
        path = tostring(cwd)
    end
    path = path:gsub("^file://[^/]*", ""):gsub("/+$", "")
    if path == "" then return "/" end
    return path:match("([^/]+)$")
end

-- 自動の名前(純粋関数)。is_agent: アクティブ pane で Claude などが動いているか
function M.auto(pane_title, cwd, is_agent)
    if is_agent then
        local name = tree.session_name(pane_title)
        if name then return name end
    end
    return M.dir_name(cwd) or pane_title or ""
end

-- タブバーに出す名前(純粋関数)
function M.label(tab_title, pane_title, cwd, is_agent)
    return present(tab_title) or M.auto(pane_title, cwd, is_agent)
end

-- PaneInformation がエージェント(Claude など)の pane か。hooks の状態かタイトルの状態記号で判定する
function M.is_agent_info(pane_info)
    local vars = pane_info.user_vars or {}
    if vars.agent_state and not tostring(vars.agent_state):match("^ended:") then return true end
    return require("agents").title_state(pane_info.title) ~= nil
end

-- format-tab-title 用: TabInformation から名前を決める
function M.for_tab(tab)
    local p = tab.active_pane or {}
    return M.label(tab.tab_title, p.title, p.current_working_dir, M.is_agent_info(p))
end

-- 入力値の整形: nil(Esc) -> nil(変更なし) / 空・空白だけ -> ""(名前を消して自動に戻す) / それ以外 -> 前後の空白を削る
function M.normalize_input(line)
    if line == nil then return nil end
    return present(line) or ""
end

-- タブ名を付けるアクション(LEADER + .)
function M.rename_action()
    return act.PromptInputLine({
        description = "(wezterm) Set tab name (empty = auto):",
        action = wezterm.action_callback(function(window, pane, line)
            local v = M.normalize_input(line)
            if v == nil then return end
            local tab = window:active_tab()
            if tab then tab:set_title(v) end
        end),
    })
end

return M
