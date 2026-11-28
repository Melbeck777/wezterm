# Coding Rule

既存コードの書き方をまとめたもの。

- インデントは 4 スペース。文字列はダブルクォート。
- モジュールは `local M = {}` … `return M` の形。外から使う関数だけ `M.` に載せ、他は `local function`。
- キーに割り当てる処理は `wezterm.action_callback` を返す関数にして、`keybinds.lua` からは呼ぶだけにする。
- イベント登録は各モジュールの `M.setup()` にまとめ、`wezterm.lua` から呼ぶ。
- 状態をリロードをまたいで持つときは `wezterm.GLOBAL` を使う(キー名はモジュール名を接頭辞にする)。
- コメントは日本語。「なぜそうしているか」(WezTerm のバグ・制約の回避など)を必ず書く。
- 負荷を増やさない: update-status で毎回 OS のプロセスを呼ばない。外部コマンドは操作時だけ、
  GUI を止めないよう `wezterm.background_child_process` で呼ぶ。
- 判断の背景は `docs/adr/` に残す(ファイル名は `000N-kebab-case.md`、既存の書式に合わせる)。
