# 0003. pane の配置変更は `wezterm cli split-pane --move-pane-id` による入れ替えで行い、サイドバーは固定する

- Status: Accepted
- Date: 2026-11-28

## Context
開いた後の pane の並びを手軽に組み替えたい(orchestrator が子セッションを pane で並べるため)。
希望する操作は「選択中の pane を上下左右の隣と入れ替える」「ラベルで選んだ pane と入れ替える」
「別のタブ / ウィンドウへ移す」。左端の AI セッション一覧サイドバー(0001)は固定のまま動かしたくない。

WezTerm は安定版 20240203 を使い続ける(nightly は互換性・安定性の面で上げない)。この版の機能:
- `PaneSelect`(mode = SwapWithActive): ラベルで選んだ pane と入れ替える。サイドバーもラベルの対象になり、除外できない。
- `RotatePanes`: タブ内の全 pane を回す。サイドバーも回ってしまう。
- 方向を指定して隣と入れ替えるアクションは無い。
- `wezterm cli split-pane --pane-id X --left|--right|--top|--bottom --move-pane-id Y`:
  pane Y を中のプロセスを保ったまま X の隣へ移す。タブをまたいでも動く(2026-11-28 に実機で確認)。

検討した方向移動の動き:
- (a) 隣の pane と位置・大きさをそっくり交換する
- (b) 隣の pane を半分に割って、そこへ差し込む(i3 の move と同様。大きさは変わる)

## Decision
- 方向移動(Super+h/j/k/l)は **(a) 入れ替え**にする。入れ替えは `scripts/pane-move.sh` で次のように組み立てる:
  1. A・B それぞれを割って仮 pane(`sleep` するだけ)を作り、元の場所を確保する
  2. A・B を `move-pane-to-new-tab` で一時タブへ退避する
  3. A を B の仮 pane の隣へ、B を A の仮 pane の隣へ `--move-pane-id` で戻し、仮 pane を閉じる
     → 仮 pane の場所(＝相手の元の場所と大きさ)をそのまま引き継ぐ
- **同じタブの中で `--move-pane-id` を使わない。** 20240203 では、移動元を外した後の pane 番号のずれで
  `invalid pane_index` になり、移動中の pane が画面から消えて(プロセスだけ残って)しまった(2026-11-28 に実機で発生)。
- 隣の pane はタブ内の座標から計算する(`wezterm cli get-pane-direction --pane-id` は指定した pane ではなく
  アクティブな pane を基準にした結果を返したため使わない)。
- サイドバーは入れ替えの対象外にする:
  - 方向移動では、隣がサイドバーしかなければ何もしない。
  - PaneSelect でサイドバーと入れ替わってしまった場合は、update-status で検知して同じ入れ替え処理で元に戻す。
- 別タブ / 別ウィンドウへの移動も `--move-pane-id` で行う(移動先のアクティブな pane の右に差し込む)。
  新しいタブ / ウィンドウへは `pane:move_to_new_tab()` / `pane:move_to_new_window()` を使う。
- RotatePanes は使わない(サイドバーが回ってしまうため)。

## Consequences
- pane_id は変わらないので、orchestrator(orch.py)の send / peek はそのまま使える。
- 入れ替えの途中で仮 pane と一時タブが一瞬見えて、ちらつく可能性がある(実機では入れ替え全体で約 0.4 秒)。
- PaneSelect でサイドバーを選ぶと、一瞬入れ替わってから元に戻る。
- 方向・入れ替えのロジックは座標計算だけを純粋関数にしてテストし、実際の移動は実機で確認する。
