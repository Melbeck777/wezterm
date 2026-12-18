-- 見回り(dotfiles-claude の orchestrator/scripts/patrol.py)を 1 分おきに起動する(dotfiles-claude ADR-0014)
--   launchd から起動した python3 は macOS の許可確認で ~/Documents の下を読めない。WezTerm の子プロセスなら
--   WezTerm が持つ書類への許可を引き継ぐので、ここから起動する
--   ここでは起動するだけ。間隔(15 分)・二重起動の防止・状態の置き場所は patrol.py --if-due が持つ
--   update-status(ウィンドウごとに約 1 秒おき)から呼び、前回の起動時刻は GLOBAL に持つ
--   (ウィンドウが複数あっても・設定を読み直しても 1 分に 1 回まで)
--   patrol.py が無い(dotfiles-claude を入れていない)ときは何もしない
--   Dock から起動した WezTerm の子は PATH が最小(/usr/bin:/bin:…)で、patrol.py が使う wezterm cli・ghq が見つからない
--   (pane が 0 個に見え、許可待ちなどを拾えない。2026-12-17 に確認)。WezTerm の実行ファイルのフォルダと Homebrew の場所を前に足す
local wezterm = require("wezterm")

local M = {}

M.INTERVAL = 60 -- 秒。patrol.py --if-due を呼ぶ間隔
M.PYTHON = "/usr/bin/python3"

function M.script_path(home)
    return home .. "/.claude/skills/orchestrator/scripts/patrol.py"
end

function M.log_path(home)
    return home .. "/Library/Logs/claude-patrol.log"
end

M.EXTRA_PATH = { "/opt/homebrew/bin", "/usr/local/bin" } -- ghq など(Homebrew)の場所

-- 子に渡す PATH の前に足す部分(純粋関数)。exe_dir は wezterm.executable_dir(wezterm cli のある所)
function M.path_prefix(exe_dir)
    local parts = {}
    if exe_dir and exe_dir ~= "" then table.insert(parts, exe_dir) end
    for _, p in ipairs(M.EXTRA_PATH) do table.insert(parts, p) end
    return table.concat(parts, ":")
end

-- background_child_process に渡す引数(純粋関数)。sh で patrol.py の有無を確かめ、PATH を補い、出力はログに足す
function M.command(home, exe_dir)
    return {
        "/bin/sh", "-c", '[ -f "$1" ] || exit 0; PATH="$4:$PATH"; export PATH; exec "$2" -B "$1" --if-due >> "$3" 2>&1',
        "patrol", M.script_path(home), M.PYTHON, M.log_path(home), M.path_prefix(exe_dir),
    }
end

-- 今起動するか(純粋関数)。last は前回の起動時刻(nil なら一度も起動していない)
function M.due(last, now)
    return last == nil or now - last >= M.INTERVAL
end

-- update-status から呼ぶ。起動したら true
function M.tick(now)
    now = now or os.time()
    if not M.due(wezterm.GLOBAL.patrol_last_spawn, now) then return false end
    wezterm.GLOBAL.patrol_last_spawn = now
    wezterm.background_child_process(M.command(wezterm.home_dir, wezterm.executable_dir))
    return true
end

function M.setup()
    wezterm.on("update-status", function() M.tick() end)
end

return M
