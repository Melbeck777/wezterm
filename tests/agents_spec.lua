-- luajit tests/agents_spec.lua で実行する(wezterm モジュールはスタブ)
package.path = "./?.lua;" .. package.path
local glyph = setmetatable({}, { __index = function(_, k) return "[" .. k .. "]" end })
package.loaded.wezterm = {
    home_dir = "/tmp/home",
    config_dir = "/tmp/cfg",
    executable_dir = "/tmp/bin",
    GLOBAL = {},
    nerdfonts = glyph,
    action = setmetatable({}, { __index = function() return function() end end }),
    truncate_right = function(s, n) return s:sub(1, n) end,
    on = function() end,
}
local agents = require("agents")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end
local function strip(s) return (s:gsub("\27%[[%d;]*m", "")) end
local function has(s, needle) return s:find(needle, 1, true) ~= nil end

-- parse_state: hooks の値
check("parse running", agents.parse_state("running:100") == "running")
check("parse idle", agents.parse_state("idle:100") == "idle")
check("parse since", select(2, agents.parse_state("done:123")) == 123)
check("parse ended -> nil(一覧から外す)", agents.parse_state("ended:100") == nil)
check("parse broken -> unknown", agents.parse_state("xyz") == "unknown")
check("parse unknown state -> unknown", agents.parse_state("foo:1") == "unknown")

-- title_state: hooks 未登録時のフォールバック
check("title ✳ -> idle", agents.title_state("✳ Raycast アップグレード") == "idle")
check("title ◑ -> running", agents.title_state("◑ WezTerm AIセッション") == "running")
check("title braille -> running", agents.title_state("⠋ working") == "running")
check("title nvim -> nil", agents.title_state("questions.md - Nvim") == nil)
check("title empty -> nil", agents.title_state("") == nil)

-- elapsed: 分単位
check("elapsed <1m", agents.elapsed(100, 130) == "<1m")
check("elapsed 2m", agents.elapsed(100, 220) == "2m")
check("elapsed 1h05m", agents.elapsed(0, 3900) == "1h05m")
check("elapsed nil", agents.elapsed(nil) == "")

-- render_sidebar
local out = strip(agents.render_sidebar({}, 28))
check("empty shows count 0", has(out, "AI SESSIONS 0"))
check("empty shows placeholder", has(out, "(セッションなし)"))

local now = 10000
local items = {
    { state = "waiting", since = now - 120, dir = "wezterm",                         name = "claude", workspace = "default", tab_index = 1 },
    { state = "done",    since = now - 30,  dir = "dotfiles",                        name = "claude", workspace = "default", tab_index = 2 },
    { state = "running", since = now - 5,   dir = "a-very-long-directory-name-here", name = "codex",  workspace = "default", tab_index = 3 },
    { state = "idle",    since = now - 600, dir = "todo",                            name = "claude", workspace = "default", tab_index = 4 },
}
out = strip(agents.render_sidebar(items, 28, now))
check("count", has(out, "AI SESSIONS 4"))
check("running label", has(out, "実行中 <1m"))
check("done label + elapsed", has(out, "完了 <1m"))
check("waiting elapsed in minutes", has(out, "入力待ち 2m"))
check("idle label", has(out, "待機 10m"))
check("dir + tab", has(out, "wezterm tab1"))
check("single workspace hidden", not has(out, "default:"))
for line in out:gmatch("[^\n]+") do
    if has(line, "tab3") then check("long dir truncated within width", #line <= 28) end
end
-- 同じ入力なら同じ出力(=再描画しない)
check("deterministic", agents.render_sidebar(items, 28, now) == agents.render_sidebar(items, 28, now))

items[2].workspace = "work"
out = strip(agents.render_sidebar(items, 28, now))
check("multi workspace shown", has(out, "work:tab2"))

out = strip(agents.render_sidebar(
{ { state = "unknown", dir = "", name = "claude", workspace = "default", tab_index = 1 } }, 28))
check("empty dir falls back to agent name", has(out, "claude tab1"))

if failed > 0 then
    print(failed .. " failed"); os.exit(1)
end
print("all passed")
