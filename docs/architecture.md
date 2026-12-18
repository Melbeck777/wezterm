# Architecture

WezTerm の設定リポジトリ。`~/.config/wezterm` はこのリポジトリへの symlink。
`config.automatically_reload_config = true` なので、ファイルを保存すると起動中の WezTerm に即反映される。

## ファイル構成

| パス | 役割 |
| --- | --- |
| `wezterm.lua` | エントリポイント。見た目(フォント・色・タブ)、LEADER(Cmd+q)、各モジュールの `setup()` 呼び出し |
| `keybinds.lua` | キー割り当て(`keys`)とキーテーブル(`key_tables`)。動作の中身は各モジュールの関数を呼ぶだけにする |
| `agents.lua` | AI エージェントセッションの状態管理・一覧(ピッカー / 右ステータス / 左サイドバー)。ADR 0001・0002・0007・0009・0011 |
| `sidebar_tree.lua` | サイドバーの木(タブ → owner → 子)の組み立て・並び順。`.orchestra.json` を 5 秒に 1 回読む(書かない)。ADR 0009・0010 |
| `tab_name.lua` | タブバーのタブ名(付けた名前 → Claude のセッション名 → ディレクトリ名)と LEADER+. の名前変更 |
| `window_name.lua` | ウィンドウ名。`format-window-title` でネイティブのタイトルバーに表示、LEADER+, で変更。ADR 0004 |
| `patrol.lua` | 見回り（dotfiles-claude の patrol.py）を `update-status` から 1 分に 1 回まで `patrol.py --if-due` で起動する。間隔・ロックは patrol.py 側（dotfiles-claude ADR-0014） |
| `pane_move.lua` | pane の入れ替え・別タブ / ウィンドウへの移動。サイドバーは固定。ADR 0003。差し込み(切り取り→貼り付け)。ADR 0005。フォーカスの方向移動でサイドバーを飛ばす。ADR 0008 |
| `scripts/agent-sidebar.sh` | サイドバー pane で動くプロセス(入力待ちのみ。描画は agents.lua) |
| `scripts/agent-state.sh` | Claude Code hooks から呼ばれ、OSC 1337 で pane に状態を通知する |
| `scripts/claude-hooks.json` | `~/.claude/settings.json` に登録する hooks の定義 |
| `scripts/pane-move.sh` | `wezterm cli` で pane を移動する(pane_move.lua から呼ばれる。`relayout` は agents.lua から。ADR 0011) |
| `tests/` | luajit で動く単体テスト。`tests/stub.lua` が wezterm モジュールのスタブ |
| `docs/adr/` | 設計判断の記録 |

## モジュールの関係

```
wezterm.lua ──require──> agents.lua      (setup: update-status / window-resized / user-var-changed)
     │       │    └─require──> sidebar_tree.lua(木の組み立て・.orchestra.json の読み込み)
     │       ├─require──> tab_name.lua   (format-tab-title から for_tab。agents.title_state を関数内で require)
     │       ├─require──> pane_move.lua  (setup: update-status でサイドバーの位置を見張る)
     │       ├─require──> window_name.lua (setup: format-window-title)
     │       └─require──> patrol.lua (setup: update-status で patrol.py --if-due を起動)
     └─require──> keybinds.lua ──> agents.lua / pane_move.lua / window_name.lua の関数をキーに割り当てる
pane_move.lua ──background_child_process──> scripts/pane-move.sh ──> wezterm cli
pane_move.lua ──> agents.is_sidebar()(サイドバーを入れ替え・フォーカスの方向移動の対象から外す)
agents.lua ──(update-status 内で遅延 require)──> pane_move.status_label(window)(右ステータス先頭の「✂ 移動待ち」、残った差し込み用キーテーブルの片付け)
```

## イベント

- `update-status` は agents.lua と pane_move.lua の両方が登録している(登録順に両方呼ばれる)。
- right status(タブバー右端)は agents.lua の `update-status` だけが設定し、先頭に `pane_move.status_label(window)`(切り取り中だけ「✂ 移動待ち」。ADR 0005)を入れる。キーテーブル表示(`TABLE: ...`)は `insert_pending` のときだけ省く(「✂ 移動待ち」と重複するため)。pane_move.lua が agents.lua を require しているので、循環を避けるため関数の中で require する。
- left status(タブバー左端)は agents.lua の `update-status` だけが `set_left_status` で設定し、`window_name.left_status(window)`(フルスクリーン中だけウィンドウ名、通常時は空)を先頭に連結する。2 か所で set すると後勝ちになるため。
- 移動処理は GUI スレッドを止めないよう、`wezterm.background_child_process` でシェルスクリプトに任せる。
- `format-window-title` は window_name.lua だけが登録する。表示名は「明示名 → 最初のタブ名 → ワークスペース名 → "wezterm"」(ADR 0004)。
- タイトルバーは `window_decorations = "TITLE | RESIZE"` のネイティブ表示で、タブバーはその下に出る。
- サイドバーの作成と幅(ADR 0007): agents.lua の `update-status` が、アクティブなタブにサイドバーが無ければ左上の pane を通常の分割で左に割って作る
  (top_level 分割は WezTerm 20240203 の不具合でタブの幅がずれ、次のリサイズで右端がはみ出すので使わない)。
  続けて「タブのサイズ・pane の数」を前回値と比べ、変わったときだけ幅を確かめ、28 列からずれていれば
  `sidebar_width_plan` の手順(サイドバー、右側が 2 列なら左の列の pane も。順は右の列が途中で狭くならないように選ぶ)ごとに `ActivatePaneByIndex` → `AdjustPaneSize` を送り、
  最後に `ActivatePaneByIndex(元の pane)` を `perform_action` で 1 つずつ送る。右側が 3 列以上のタブなど、直すと列が潰れうる形は直さない
  (`act.Multiple` にまとめると GUI が固まる)。pane の合計幅が `tab:get_size()` を超えるタブは 1 回だけトーストで知らせる。
  サイドバーのスクリプトが無いときは作らず、すぐ終了するサイドバーは 1 タブ 10 秒に 3 回までしか作り直さない(ちらつき防止)。
  毎回の負荷はアクティブなタブの `get_size()` と文字列比較だけ。
  幅を確かめる前に、サイドバーが全高でなければ(左上の pane の高さだけ)`full_height_plan` の手順で pane を移し直す(`scripts/pane-move.sh relayout`。サイドバー以外を一時タブへ退避してから写して戻し、サイドバーは 28 列になる。3 秒のガード・サイドバーごとに 30 秒に 2 回まで。ADR 0011)。確かめ直すかはサイズ・pane の数・サイドバーの pane id で決める(`check_key`)。
