-- luajit tests/patrol_spec.lua で実行する(wezterm モジュールは tests/stub.lua のスタブ)
package.path = "./?.lua;" .. package.path
local wezterm = dofile("tests/stub.lua")
local handlers = {}
local spawned = {}
wezterm.on = function(name, f) handlers[name] = f end
wezterm.background_child_process = function(args) table.insert(spawned, args) end
package.loaded.wezterm = wezterm
local patrol = require("patrol")

local failed = 0
local function check(name, cond)
    print((cond and "ok   " or "FAIL ") .. name)
    if not cond then failed = failed + 1 end
end

-- due: 一度も起動していなければ起動、以後は INTERVAL ごと
check("due when never spawned", patrol.due(nil, 100))
check("not due before interval", not patrol.due(100, 100 + patrol.INTERVAL - 1))
check("due at interval", patrol.due(100, 100 + patrol.INTERVAL))

-- command: patrol.py --if-due をログに足す形。パスは home から組み立てる(個人のパスを直書きしない)
local cmd = patrol.command("/tmp/home", "/tmp/bin")
check("command runs via sh", cmd[1] == "/bin/sh" and cmd[2] == "-c")
check("command passes --if-due", cmd[3]:find("--if-due", 1, true) ~= nil)
check("command skips when script missing", cmd[3]:find('[ -f "$1" ] || exit 0', 1, true) ~= nil)
check("command appends to log", cmd[3]:find('>> "$3" 2>&1', 1, true) ~= nil)
check("command script path", cmd[5] == "/tmp/home/.claude/skills/orchestrator/scripts/patrol.py")
check("command python", cmd[6] == "/usr/bin/python3")
check("command log path", cmd[7] == "/tmp/home/Library/Logs/claude-patrol.log")
-- PATH: Dock から起動した WezTerm の子は PATH が最小なので、wezterm cli・Homebrew の場所を前に足す
check("command prepends path", cmd[3]:find('PATH="$4:$PATH"; export PATH', 1, true) ~= nil)
check("path prefix has executable_dir first", cmd[8] == "/tmp/bin:/opt/homebrew/bin:/usr/local/bin")
check("path prefix without executable_dir", patrol.path_prefix(nil) == "/opt/homebrew/bin:/usr/local/bin")

-- tick: GLOBAL で 1 分に 1 回まで(ウィンドウが複数・設定の読み直しでも)
check("tick spawns first time", patrol.tick(1000) == true and #spawned == 1)
check("tick records time in GLOBAL", wezterm.GLOBAL.patrol_last_spawn == 1000)
check("tick skips within interval", patrol.tick(1030) == false and #spawned == 1)
check("tick spawns after interval", patrol.tick(1000 + patrol.INTERVAL) == true and #spawned == 2)
check("tick uses home_dir", spawned[1][5] == "/tmp/home/.claude/skills/orchestrator/scripts/patrol.py")
check("tick uses executable_dir", spawned[1][8]:sub(1, 9) == "/tmp/bin:")

-- setup: update-status に登録する
patrol.setup()
check("setup registers update-status", type(handlers["update-status"]) == "function")

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("all passed")
