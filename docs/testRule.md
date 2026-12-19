# Test Rule

## 実行方法

```sh
luajit tests/agents_spec.lua
luajit tests/pane_move_spec.lua
luajit tests/keybinds_spec.lua
luajit tests/window_name_spec.lua
luajit tests/patrol_spec.lua
luajit tests/sidebar_tree_spec.lua
luajit tests/tab_name_spec.lua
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
- `.orchestra.json` を読むテストは `sidebar_tree.ORCH_PATH` を存在しないパスにするか、`render_sidebar` に `sidebar_tree.index(...)` を渡す(実ファイルを読まない)。
- キーを追加・変更したら `tests/keybinds_spec.lua` に存在確認を足す。重複チェックは自動で全キーにかかる。

## テストで確かめられないもの

- worktree で `wezterm --config-file wezterm.lua show-keys` を実行すると、`require` が `~/.config/wezterm`(本体)のモジュールを読むことがある
  (新しいキーが出ない)。worktree を確かめるときは下の「別プロセスで開く」と同じラッパー(package.path の先頭に worktree)を `--config-file` に渡す。
  設定がエラーになると show-keys は黙って既定のキーを出すので、追加したキーが一覧にあるかで確かめる。

- 実際の pane の移動やキー入力は GUI が必要なので、`wezterm cli spawn --new-window` で作ったテスト用ウィンドウで
  確認し、終わったら `wezterm cli kill-pane` で閉じる。ユーザが使っている pane には触らない。
- worktree の設定を取り込み前に目で見るときは、別プロセスで開く:
  `wezterm --config-file <dir>/wezterm.lua start --always-new-process`。`<dir>/wezterm.lua` は package.path の先頭に worktree を足して
  worktree の wezterm.lua を dofile するラッパーにし、**同じ `<dir>` に `scripts -> <worktree>/scripts` の symlink を置く**
  (`wezterm.config_dir` が `<dir>` になり、サイドバーのスクリプトが見つからないとサイドバー pane が作られては消えて点滅する)。
- リサイズ後の表示(サイドバー幅・はみ出し)は、ラッパーに `user-var-changed` のテスト用ハンドラを足して確かめる
  (例: `test_resize=<w>x<h>` で `window:set_inner_size`、`test_fs` で `window:toggle_fullscreen()`、`test_dump` で `tab:get_size()` と pane の合計幅をログに出す)。
  値は テスト用 GUI の zsh に `wezterm cli send-text` で `printf '\033]1337;SetUserVar=...'` を送って渡す。cli には必ず `WEZTERM_UNIX_SOCKET=<テスト用 GUI のソケット>` を付ける。
  確認の目安: 各タブで `left_col + cols` の最大がウィンドウの列数以下、`tab:get_size().cols` と pane の合計幅が一致、サイドバー(title が `agents`)が 28±1 列。
- テスト用 GUI の最初のウィンドウは 80x24 と狭く、幅の補正の「pane が 10 列を切るなら直さない」に当たってサイドバーが 1 列に残ることがある。
  リサイズの確認は先に `set_inner_size(1600, 1000)` などで普段に近い大きさにしてから行う。
- サイドバーが全高にならない形(ADR 0011)は、orch の resume と同じ順(spawn → すぐ分割)ではサイドバーの方が先にできて再現しにくい。
  左端を上下に分けたタブでサイドバーの pane を `kill-pane` する(作り直しで左上の pane を割る)か、LEADER b(テスト用ハンドラで `toggle_sidebar`)で消して戻すと再現できる。
- テスト用ハンドラで `act.Multiple` に `ActivatePaneByIndex` を複数入れると、WezTerm 20240203 の GUI が CPU 90% 超で固まり cli も応答しなくなる(ADR 0007)。
  使わない。固まったらテスト用 GUI のプロセスだけを kill し、`~/.local/share/wezterm/gui-sock-<pid>` も消す。
