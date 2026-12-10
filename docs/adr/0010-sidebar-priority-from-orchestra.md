# 0010. サイドバーのタブの優先順位は、オーケストレータが .orchestra.json に書く priority から読む

- Status: Proposed（ユーザ不在のため /goal 指示によるオーナー判断で決定。ユーザの確認待ち）
- Date: 2026-12-10

## Context
サイドバーのタブ見出しを優先順位順に並べる（ADR-0009）。WezTerm は優先順位を知らない。
ユーザの回答（sidebar-order questions.md Q1）は「オーケストレータが作るファイルから取る。biweekly-plan の計画ファイルを直接読むのではない」。
いまの orch.py は plan/ から優先度を内部計算するだけで、ファイルには書いていない。orch.py の変更はプロジェクト方針 P6 で別プロジェクト（claude）。
検討した置き場所: (a) `.orchestra.json` に `priority` を足す / (b) 別ファイル `todo/.priority.json`。
値の出どころ: (c) orch.py が計算済みの plan の順 / (d) 手で付けるコマンドを足し、付けた値を優先、無ければ (c)。

## Decision
- **(a) + (d)**。WezTerm は `~/Documents/private/todo/.orchestra.json` のトップレベル `priority` を読む。
  形式は `{"<プロジェクト名>": <数値>}`。小さいほど上。数値でない値は無視する。
- タブのプロジェクトは、タブ内の owner（`owners.{P}`）→ タブ内のタスク ID の先頭（`{P}/…`）→ タブ名の先頭（`{P}/…`）の順で決める。
- `priority` が無い・そのプロジェクトが載っていないタブは、優先順位ありのタブの後ろにタブ番号順で並べる。
- 書く側（orch.py）の実装は claude プロジェクトのタスクとしてオーナーに依頼する。WezTerm 側は書かれる前から動く。

## Consequences
- 読むファイルは ADR-0009 の .orchestra.json だけで増えない（5 秒に 1 回、中身が変わったときだけ解析）。
- orch.py に priority が入るまでは、サイドバーはタブ番号順になる。
- 上のタブバーの並びは変えない（ユーザ指示）。
