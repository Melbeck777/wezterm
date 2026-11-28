# wezterm

WezTerm の設定。`~/.config/wezterm` をこのリポジトリへの symlink にして使う。
構成は [docs/architecture.md](docs/architecture.md)、設計判断は [docs/adr/](docs/adr/) を参照。

- LEADER は **Cmd+q**(押して離してから次のキー。2 秒で解除)。デフォルトのキー割り当ては無効化している。
- 左端に AI セッション一覧のサイドバーが常に出る(LEADER b で表示 / 非表示)。
- 選択中でない pane は少し暗く表示される。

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

pane の入れ替え・移動について(ADR 0003):
- サイドバーは固定。隣がサイドバーしかなければ Cmd+h は何もしない。Cmd+s でサイドバーを選んでも自動で元に戻る。
- 中のプロセスはそのまま(pane_id も変わらないので orchestrator の send / peek に影響しない)。
- 入れ替えの途中で一時的な pane / タブが一瞬見えることがある。
- Cmd+m のあとは 2 秒以内に t / w を押す。Esc で取り消し。

### タブ・ウィンドウ・ワークスペース

| キー | 動作 |
| --- | --- |
| Cmd+t / Cmd+w | 新しいタブ / タブを閉じる |
| Cmd+1〜8 / Cmd+9 | n 番目のタブ / 最後のタブ |
| Ctrl+Tab / Ctrl+Shift+Tab | 次 / 前のタブ |
| LEADER { / LEADER } | タブを左 / 右へ移動 |
| LEADER w | ワークスペースの切り替え |
| LEADER $ / LEADER Shift+w | ワークスペースの名前変更 / 新規作成 |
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

## テスト

```sh
luajit tests/agents_spec.lua && luajit tests/pane_move_spec.lua && luajit tests/keybinds_spec.lua
wezterm --config-file wezterm.lua show-keys --lua > /dev/null   # 設定の読み込み確認
```

詳しくは [docs/testRule.md](docs/testRule.md)。
