-- テスト用の wezterm モジュールのスタブ(luajit tests/*_spec.lua から require する)
--   action は act.Foo(args) / act(args) / act.Foo のどれでも { name, args } を返す
local glyph = setmetatable({}, { __index = function(_, k) return "[" .. k .. "]" end })
local action = setmetatable({}, {
    __index = function(_, name)
        return setmetatable({ name = name }, {
            __call = function(_, args) return { name = name, args = args } end,
        })
    end,
    __call = function(_, args) return { name = "table", args = args } end,
})
return {
    home_dir = "/tmp/home",
    config_dir = "/tmp/cfg",
    executable_dir = "/tmp/bin",
    GLOBAL = {},
    nerdfonts = glyph,
    action = action,
    action_callback = function(fn) return { name = "callback", fn = fn } end,
    truncate_right = function(s, n) return s:sub(1, n) end,
    on = function() end,
}
