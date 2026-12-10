# 0008. サイドバーへのフォーカス移動はキー操作(LEADER h/j/k/l)だけ塞ぐ

- Status: Accepted
- Date: 2026-12-10

## Context
左端の AI セッション一覧サイドバー(0001)は一覧を見るためのもので、操作対象の pane ではない。
「サイドバーは選べないようになっていることが理想」という要望があった(pane-layout Q17)。

WezTerm 20240203 には「この pane にフォーカスさせない」設定が無い。フォーカスが入る経路は次のとおり:
- LEADER h/j/k/l・LEADER a → h/j/k/l(`ActivatePaneDirection`): 左端の pane で h を押すとサイドバーへ入る
- マウスのクリック: GUI の固定動作で、mouse_bindings では止められない
- Ctrl+Shift+[(`PaneSelect`): サイドバーにもラベルが出る。ラベルは消せない
- Super+h/j/k/l・Super+s(入れ替え、0003): 対策済み(隣がサイドバーなら何もしない / 入れ替わったら戻す)

検討した選択肢:
- (a) 全経路を塞ぐ。キーは自前の判定で飛ばし、マウス・PaneSelect は update-status で検知して直前の pane へ戻す
  (最大 1 秒ほどサイドバーに留まって見える。PaneSelect のラベルは残る)
- (b) キー操作(LEADER h/j/k/l)だけ塞ぐ。マウスと PaneSelect は今のまま
- (c) (a) に加え、Ctrl+Shift+[ をサイドバーを含まない文字の一覧(InputSelector)に替える

## Decision
**(b) キー操作だけ塞ぐ。** LEADER h/j/k/l と LEADER a → h/j/k/l は、移動先の隣がサイドバーなら何もしない。
それ以外は今までどおり `ActivatePaneDirection` に任せる(ズーム中の扱い・隣が複数あるときの選び方を変えないため)。
隣の判定は Super+h/j/k/l と同じ座標計算(pane_move.lua)を使う。
マウスのクリックと PaneSelect(Ctrl+Shift+[)では、これまでどおりサイドバーにフォーカスできる。

## Consequences
- 普段の移動(キー)ではサイドバーに入らない。一瞬も入らないので、戻す処理やちらつきは無い。
- update-status に処理を足さないので、頻繁に呼ばれる処理の負荷は増えない。
- マウス・PaneSelect でサイドバーに入った場合は、LEADER l で右の pane へ出られる(サイドバーから右への移動は塞がない)。
- 0001 の Consequences「`LEADER + h` で移動できてしまう」は、この ADR で解消される。
