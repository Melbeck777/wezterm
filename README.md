# wezterm

WezTerm（安定版 20240203）の設定。

## ウィンドウ名

ウィンドウごとに名前を付け、macOS のネイティブのタイトルバーに表示する（タブバーはその下）。実装は `window_name.lua`、判断の記録は `docs/adr/0004-window-name-in-native-titlebar.md`。

- **表示場所**: タイトルバー（`window_decorations = "TITLE | RESIZE"`）。出すのは名前だけ
- **表示名の決まり方**（上から順に、最初にあるものを使う。空・空白だけは「ない」扱い）
  1. ウィンドウに明示した名前
  2. 最初のタブのタブ名（orchestrator が `set-tab-title` で付けるタスク ID）
  3. ワークスペース名
  4. どれもなければ `wezterm`
- **名前の変更**: `LEADER` + `,` で入力プロンプトを開く
  - 名前を入れて Enter: その名前にする（前後の空白は削る）
  - 空のまま Enter: 名前を消して既定の表示（上の 2 → 3）に戻す
  - Esc: 変更しない
- **外から変える**: `wezterm cli set-window-title "名前"`（対象を指定するなら `--window-id <ID>`）
- 名前はメモリ上だけ。WezTerm を再起動すると消える

タブバーの各タブには、タブ名があればタブ名、なければ pane のタイトルを出す。

## テスト

```sh
luajit tests/window_name_spec.lua
luajit tests/agents_spec.lua
```
