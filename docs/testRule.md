# Test Rule

## 実行方法

```sh
luajit tests/agents_spec.lua
luajit tests/pane_move_spec.lua
luajit tests/keybinds_spec.lua
luajit tests/window_name_spec.lua
# 設定がエラーなく読み込めるか(再読み込みでエラーが出ないことの代替確認)
wezterm --config-file wezterm.lua show-keys --lua > /dev/null
```

リポジトリのルートで実行する。全テストが `all passed` を出し、失敗があれば終了コード 1 になる。
busted / luacheck / stylua は使っていない(未導入)。シェルスクリプトは `sh -n` で構文だけ確認する。

## 書き方

- ファイルは `tests/<モジュール名>_spec.lua`。`check(名前, 条件)` を並べる既存の形に合わせる。
- wezterm モジュールは `tests/stub.lua` を `package.loaded.wezterm` に入れて差し替える
  (`act.Foo(args)` は `{ name = "Foo", args = args }`、`action_callback` は `{ name = "callback" }` を返す)。
- WezTerm の実体(pane・tab・mux)に触る部分は薄くし、判定ロジックは純粋関数に分けてテストする
  (例: `pane_move.neighbor` は座標の表だけを受け取る)。
- キーを追加・変更したら `tests/keybinds_spec.lua` に存在確認を足す。重複チェックは自動で全キーにかかる。

## テストで確かめられないもの

- 実際の pane の移動やキー入力は GUI が必要なので、`wezterm cli spawn --new-window` で作ったテスト用ウィンドウで
  確認し、終わったら `wezterm cli kill-pane` で閉じる。ユーザが使っている pane には触らない。
- worktree の設定を取り込み前に目で見るときは、別プロセスで開く:
  `wezterm --config-file <dir>/wezterm.lua start --always-new-process`。`<dir>/wezterm.lua` は package.path の先頭に worktree を足して
  worktree の wezterm.lua を dofile するラッパーにし、**同じ `<dir>` に `scripts -> <worktree>/scripts` の symlink を置く**
  (`wezterm.config_dir` が `<dir>` になり、サイドバーのスクリプトが見つからないとサイドバー pane が作られては消えて点滅する)。
