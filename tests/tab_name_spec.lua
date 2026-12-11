-- luajit tests/tab_name_spec.lua で実行する(wezterm モジュールは tests/stub.lua のスタブ)
package.path = "./?.lua;" .. package.path
local wezterm = dofile("tests/stub.lua")
package.loaded.wezterm = wezterm
local tn = require("tab_name")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end

-- dir_name: Url オブジェクト / 文字列 / nil
check("dir_name url string", tn.dir_name("file://host/Users/me/proj/") == "proj")
check("dir_name url object", tn.dir_name({ file_path = "/Users/me/wezterm" }) == "wezterm")
check("dir_name plain path", tn.dir_name("/tmp/x") == "x")
check("dir_name root", tn.dir_name("file:///") == "/")
check("dir_name nil", tn.dir_name(nil) == nil)

-- auto: Claude ならセッション名、それ以外はディレクトリ名(oil:// やファイル名は出さない)
check("auto claude session name", tn.auto("✳ サイドバーの並べ替え", "file:///x/wezterm", true) == "サイドバーの並べ替え")
check("auto nvim oil -> dir", tn.auto("oil:///Users/me/proj/ - Nvim", "file:///Users/me/proj", false) == "proj")
check("auto nvim file -> dir", tn.auto("init.lua - Nvim", "file:///Users/me/dotfiles", false) == "dotfiles")
check("auto shell -> dir", tn.auto("zsh", "file:///Users/me/todo", false) == "todo")
check("auto claude empty title -> dir", tn.auto("✳ ", "file:///a/b", true) == "b")
check("auto no cwd -> title", tn.auto("zsh", nil, false) == "zsh")
check("auto nothing -> empty", tn.auto(nil, nil, false) == "")

-- label: 付けた名前が最優先
check("label explicit", tn.label("neovim/coverage", "✳ x", "file:///a", true) == "neovim/coverage")
check("label blank explicit -> auto", tn.label("  ", "✳ x", "file:///a", true) == "x")
check("label nil explicit -> auto", tn.label(nil, "nvim", "file:///a/b", false) == "b")

-- is_agent_info / for_tab(TabInformation)
check("agent by hooks", tn.is_agent_info({ user_vars = { agent_state = "idle:1" }, title = "x" }))
check("ended is not agent", not tn.is_agent_info({ user_vars = { agent_state = "ended:1" }, title = "x" }))
check("agent by title", tn.is_agent_info({ title = "◐ running" }))
check("nvim not agent", not tn.is_agent_info({ title = "oil:///x - Nvim" }))
check("for_tab claude", tn.for_tab({ tab_title = "", active_pane = { title = "✳ 作業名", current_working_dir = "file:///a/b" } }) == "作業名")
check("for_tab nvim", tn.for_tab({ tab_title = "", active_pane = { title = "oil:///a/b/ - Nvim", current_working_dir = "file:///a/b" } }) == "b")
check("for_tab explicit", tn.for_tab({ tab_title = "mine", active_pane = { title = "zsh" } }) == "mine")
check("for_tab no active pane", tn.for_tab({ tab_title = "" }) == "")

-- normalize_input
check("normalize nil -> nil", tn.normalize_input(nil) == nil)
check("normalize blank -> empty", tn.normalize_input("   ") == "")
check("normalize trims", tn.normalize_input("  名前 ") == "名前")

-- rename_action: PromptInputLine → tab:set_title
local a = tn.rename_action()
check("rename is PromptInputLine", a.name == "PromptInputLine")
local set
local win = { active_tab = function() return { set_title = function(_, v) set = v end } end }
a.args.action.fn(win, nil, "  新しい名前 ")
check("rename sets trimmed title", set == "新しい名前")
a.args.action.fn(win, nil, "")
check("rename empty resets to auto", set == "")
set = "unchanged"
a.args.action.fn(win, nil, nil)
check("rename esc keeps", set == "unchanged")

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
