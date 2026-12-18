# wezterm

WezTerm の設定。`~/.config/wezterm` をこのリポジトリへの symlink にして使う。
構成は [docs/architecture.md](docs/architecture.md)、設計判断は [docs/adr/](docs/adr/) を参照。

- LEADER は **Cmd+q**(押して離してから次のキー。2 秒で解除)。デフォルトのキー割り当ては無効化している。
- 左端に AI セッション一覧のサイドバーが常に出る(LEADER b で表示 / 非表示)。
  - 幅は 28 列前後に保たれる。リサイズで広がったら、そのタブを開いているときに自動で戻す(一瞬サイドバーにフォーカスが移る)。
    サイドバーの右側が 3 列以上に分かれたタブでは戻さない(列が潰れるのを避けるため。元の大きさに戻せばサイドバーも戻る。ADR 0007)。
  - 左端の列が上下に分かれたタブでもサイドバーは全高になる。サイドバーの下に入った pane は、自動でサイドバーの右側へ移し直す
    (中のプロセスはそのまま。移し直しの間、一時タブができて一瞬ちらつく。ADR 0011)。
  - 「このタブは pane の幅がずれています」と通知が出たタブは、右端が切れることがある。pane を別のタブへ移すなどしてタブを作り直すと直る。
- 選択中でない pane は少し暗く表示される。
- 一番上の macOS タイトルバーにウィンドウ名、その下にタブバー(ADR 0004)。

## キー一覧

### pane

| キー | 動作 |
| --- | --- |
| LEADER d / LEADER r | 上下に分割 / 左右に分割 |
| LEADER x | pane を閉じる |
| LEADER h / j / k / l | 左 / 下 / 上 / 右の pane へフォーカス移動(サイドバーには移らない) |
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
- サイドバーには LEADER h / j / k / l(LEADER a → h / j / k / l も)でフォーカスが移らない(隣がサイドバーなら何もしない。ADR 0008)。
  マウスのクリックと Ctrl+Shift+[ では今までどおり入れるので、出るときは LEADER l。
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
| LEADER . | タブ名の変更(空で Enter なら自動の名前に戻す。下の「タブ名」) |
| Alt+Enter | フルスクリーン切り替え |

### AI セッション

| キー | 動作 |
| --- | --- |
| LEADER c | セッション一覧から選んでジャンプ(サイドバーと同じ順・同じ名前) |
| LEADER n | 入力待ち / 完了のセッションへジャンプ(長く待たせている順) |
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

## タブ名

タブバーの各タブの名前（実装は `tab_name.lua`）。上から順に、最初にあるものを使う。

1. タブに付けた名前（orchestrator の `set-tab-title`、または `LEADER` + `.` で付けた名前）
2. アクティブな pane が Claude なら、セッション名（タイトル先頭の ✳・スピナーを除いたもの）
3. それ以外（シェル・Neovim など）はカレントディレクトリ名。`oil://…` やファイル名は出さない

`LEADER` + `.` で名前を入れて Enter するとその名前、空のまま Enter で自動（2・3）に戻る。Esc は変更しない。

## AI サイドバー

左端のサイドバーには、タブごとに Claude のセッションをまとめて出す（実装は `agents.lua`・`sidebar_tree.lua`、判断は ADR 0009・0010）。

```
 󰚩 AI SESSIONS 5
 󰂞 対応待ち 2 件              ← 入力待ち + 完了の数
 󰦖 2  󰂞 1  󰗠 1  󰒲 1
 ──────────────────────────
 1 wezterm/owner              ← タブ番号 + タブ名
  󰦖 owner <1m
   ├ 󰦖 sidebar-overflow <1m    ← owner が分割で起動した子タスク
   └ 󰂞 sidebar-order 3m
 2 手で開いた作業
  󰗠 手で開いた作業 <1m
```

- **どの pane がどのタスクか**: orchestrator の記録 `~/Documents/private/todo/.orchestra.json`（`owners.{P}.pane_id`・`tasks.{ID}.pane_id`）を読む（書かない）。載っていない Claude の pane はセッション名を出す。Claude が動いていない pane・未起動のタスクは出さない
- **並び**: タブは優先順位順（`.orchestra.json` の `priority`: `{"プロジェクト": 数値}`、小さいほど上）→ 無いタブはタブ番号順。タブの中は pane の並び順。状態が変わっても順番は入れ替わらない（状態は色とアイコンで示す）。上のタブバーの並びは変えない
- **負荷**: `.orchestra.json` を読むのは 5 秒に 1 回まで、中身が変わったときだけ解析する。orchestrator の変更の反映は最大 5 秒遅れる（状態の変化は hooks で即時）

## テスト

```sh
for t in tests/*_spec.lua; do luajit "$t" || break; done
wezterm --config-file wezterm.lua show-keys --lua > /dev/null   # 設定の読み込み確認
```

詳しくは [docs/testRule.md](docs/testRule.md)。

## 見回り（patrol）の起動

Claude のオーケストレータの見回り（dotfiles-claude の `skills/orchestrator/scripts/patrol.py`）を、WezTerm の子プロセスとして 1 分おきに `--if-due` で呼ぶ（15 分たっていなければ patrol.py が何もしない）。
launchd から起動した python3 は macOS の許可確認で ~/Documents の下を読めないため、書類への許可を持つ WezTerm から起動する。実装は `patrol.lua`、判断の記録は dotfiles-claude の ADR-0014。
patrol.py が無ければ何もしない。ログは `~/Library/Logs/claude-patrol.log`。
