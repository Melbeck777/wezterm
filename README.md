# wezterm

WezTerm の設定。`~/.config/wezterm` をこのリポジトリへの symlink にして使う。
構成は [docs/architecture.md](docs/architecture.md)、設計判断は [docs/adr/](docs/adr/) を参照。

- LEADER は **Cmd+q**(押して離してから次のキー。2 秒で解除)。デフォルトのキー割り当ては無効化している。
- 左端に AI セッション一覧のサイドバーが常に出る(LEADER b で表示 / 非表示)。
  - 幅は 28 列前後に保たれる。リサイズで広がったら、そのタブを開いているときに自動で戻す(一瞬サイドバーにフォーカスが移る)。
    サイドバーの右側が 3 列以上に分かれたタブでは戻さない(列が潰れるのを避けるため。元の大きさに戻せばサイドバーも戻る。ADR 0007)。
  - 左端の列が上下に分かれたタブにあとから入るときは、左上の pane の高さだけになる(WezTerm の不具合で右端がはみ出すのを避けるため。ADR 0007)。
  - 「このタブは pane の幅がずれています」と通知が出たタブは、右端が切れることがある。pane を別のタブへ移すなどしてタブを作り直すと直る。
- 選択中でない pane は少し暗く表示される。
- 一番上の macOS タイトルバーにウィンドウ名、その下にタブバー(ADR 0004)。

## キー一覧

### pane

| キー | 動作 |
| --- | --- |
| LEADER d / LEADER r | 上下に分割 / 左右に分割 |
| LEADER x | pane を閉じる |
| LEADER h / j / k / l | 左 / 下 / 上 / 右の pane へフォーカス移動 |
| LEADER a → h / j / k / l | 同上(1 秒間のキーテーブル) |
| LEADER s → h / j / k / l | サイズ調整(連打可。Enter で抜ける) |
| LEADER z | ズーム(選択中の pane だけ表示)の切り替え |
| Ctrl+Shift+[ | ラベルで pane を選んでフォーカス |
| **Cmd+h / j / k / l** | 選択中の pane を左 / 下 / 上 / 右の隣と入れ替える(位置と大きさを交換。フォーカスはついて行く) |
| **Cmd+s** | 各 pane にラベルが出る → 押した文字の pane と入れ替える |
| **Cmd+m → t** | 選択中の pane を別のタブへ移す(一覧から選ぶ。「+ 新しいタブ」も可) |
| **Cmd+m → w** | 選択中の pane を別のウィンドウへ移す(一覧から選ぶ。「+ 新しいウィンドウ」も可) |
| **LEADER i → (相手へ移動) → LEADER i → h / j / k / l** | 選択中の pane を切り取り、相手の pane の左 / 下 / 上 / 右に差し込む(相手を半分に割る)。Esc で取り消し |

pane の入れ替え・移動について(ADR 0003):
- サイドバーは固定。隣がサイドバーしかなければ Cmd+h は何もしない。Cmd+s でサイドバーを選んでも自動で元に戻る。
- 中のプロセスはそのまま(pane_id も変わらないので orchestrator の send / peek に影響しない)。
- 入れ替えの途中で一時的な pane / タブが一瞬見えることがある。
- Cmd+m のあとは 2 秒以内に t / w を押す。Esc で取り消し。

pane の差し込みについて(ADR 0005):
- 1 回目の LEADER i で今の pane を切り取る(右ステータスに「✂ 移動待ち」が出る)。いつもの操作で相手の pane へ移り、
  もう一度 LEADER i → 3 秒以内に h / j / k / l で、相手の左 / 下 / 上 / 右に差し込む。フォーカスは動かした pane に移る。
- 切り取り中はいつでも Esc で切り取りを取り消す。そのため切り取り中は Esc が vim などに届かない(取り消すと普段どおり)。
  切り取った pane を閉じた場合も自動で取り消される。
- 別タブ・別ウィンドウの pane の隣にも差し込める。
- サイドバーは切り取れない。差し込み先がサイドバーのときは `l` だけ有効で、サイドバーの右隣の pane(一番長く接している pane)の
  左に差し込む(サイドバーには触らない)。右隣の列が 1 つの pane なら全高になり、列が分かれていれば一番長く接している pane だけを割る。
  h / j / k は何もしない。
- 移動は一時タブを経由するので、一瞬タブが見えることがある。

### タブ・ウィンドウ・ワークスペース

| キー | 動作 |
| --- | --- |
| Cmd+t / Cmd+w | 新しいタブ / タブを閉じる |
| Cmd+1〜8 / Cmd+9 | n 番目のタブ / 最後のタブ |
| Ctrl+Tab / Ctrl+Shift+Tab | 次 / 前のタブ |
| LEADER { / LEADER } | タブを左 / 右へ移動 |
| LEADER w | ワークスペースの切り替え |
| LEADER $ / LEADER Shift+w | ワークスペースの名前変更 / 新規作成 |
| LEADER , | ウィンドウ名の変更(タイトルバーに表示。空で Enter なら既定に戻す。下の「ウィンドウ名」) |
| Alt+Enter | フルスクリーン切り替え |

### AI セッション

| キー | 動作 |
| --- | --- |
| LEADER c | セッション一覧から選んでジャンプ |
| LEADER n | 入力待ち / 完了のセッションへジャンプ |
| LEADER b | サイドバーの表示 / 非表示 |

### その他

| キー | 動作 |
| --- | --- |
| Cmd+c / Cmd+v | コピー / 貼り付け |
| LEADER [ | コピーモード(vim 風。q / Esc で終了) |
| Cmd+p / Ctrl+Shift+p | コマンドパレット |
| Ctrl+Shift+r | 設定の再読み込み |
| Ctrl++ / Ctrl+- / Ctrl+0 | フォントサイズ拡大 / 縮小 / リセット |

## ウィンドウ名

ウィンドウごとに名前を付け、macOS のネイティブのタイトルバーに表示する（タブバーはその下）。実装は `window_name.lua`、判断の記録は `docs/adr/0004-window-name-in-native-titlebar.md`。

- **表示場所**: タイトルバー（`window_decorations = "TITLE | RESIZE"`）。出すのは名前だけ
- **フルスクリーン中**: タイトルバーが隠れるので、タブバーの左端にも同じ名前を `名前 │` の形で出す（通常時は出さない）
- **表示名の決まり方**（上から順に、最初にあるものを使う。空・空白だけは「ない」扱い）
  1. ウィンドウに明示した名前
  2. 最初のタブのタブ名（orchestrator が `set-tab-title` で付けるタスク ID）
  3. ワークスペース名
  4. どれもなければ `wezterm`
- **名前の変更**: `LEADER` + `,` で入力プロンプトを開く
  - 名前を入れて Enter: その名前にする（前後の空白は削る）
  - 空のまま Enter: 名前を消して既定の表示（上の 2 → 3）に戻す
  - Esc: 変更しない
- **外から名前を出す**: `wezterm cli set-tab-title "名前"`（最初のタブのタブ名として 2 の位置で出る）。`wezterm cli set-window-title` は pane のタイトル出力（OSC 2）ですぐ上書きされるので使わない
- 名前は GUI プロセスのメモリ上だけ（`wezterm.GLOBAL`）。設定の再読み込みでは残り、WezTerm を再起動すると消える

タブバーの各タブには、タブ名があればタブ名、なければ pane のタイトルを出す。

## テスト

```sh
luajit tests/agents_spec.lua && luajit tests/pane_move_spec.lua && luajit tests/keybinds_spec.lua && luajit tests/window_name_spec.lua
wezterm --config-file wezterm.lua show-keys --lua > /dev/null   # 設定の読み込み確認
```

詳しくは [docs/testRule.md](docs/testRule.md)。
