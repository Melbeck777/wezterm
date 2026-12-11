# 0009. サイドバーをタブ → owner → 子タスクの木で表示し、pane とタスクの対応は .orchestra.json から読む

- Status: Accepted
- Date: 2026-12-10
- Updates: 0001・0002 の「一覧の並び（状態順）と 1 件の表示（ディレクトリ名 + tabN）」部分

## Context
サイドバーは全 pane を平たく集め、状態順（入力待ち → 完了 → 実行中 → 待機）に並べていた。
状態が変わるたびに順番が入れ替わり、どのセッションがどのタスクか（orch.py で起動したタスク ID）、
どのタブで動いているか、owner と子の関係が分からなかった（todo/project/wezterm/sidebar-order の questions.md Q2・Q5〜Q8）。
pane とタスクの対応を知る手段として次を検討した。
- (a) orch.py の記録 `~/Documents/private/todo/.orchestra.json`（`tasks.{ID}.pane_id`・`owners.{P}.pane_id`）を WezTerm が読む
- (b) pane のタイトル（`claude --name {ID}` のセッション名）から推定する
- (c) orch.py が spawn 時に pane のユーザ変数を書く（orch.py の変更が要る。プロジェクト方針 P6 で別プロジェクト）

## Decision
- サイドバーは「タブ見出し（タブ番号 + タブ名）→ その下の Claude の pane」のまとまりで表示する。
  owner がいるタブは owner の下に子タスクを `├ └` で 1 段下げる。Claude が動いていない pane・未起動のタスクは出さない。
- タブ見出しの並びは優先順位順、優先順位が無いタブはタブ番号順。タブの中は pane の並び（左上から）。状態では並べ替えない（色とアイコンで示す）。
  上のタブバーの並びは変えない。優先順位の出どころは ADR-0010。
- pane とタスクの対応は (a)。.orchestra.json に無い Claude の pane は (b) のタイトルで名前を補う。
- .orchestra.json は update-status の中で読むが、読むのは 5 秒に 1 回まで、中身が前回と同じなら解析しない。
  読めない・壊れているときは前回の値（初回は空）を使い、表示は落とさない。
- 上部の要約は「対応待ち N 件」（入力待ち + 完了）を先頭に出す。

## Consequences
- orch.py を変えずに、タスク ID と owner の階層を出せる。orch.py が .orchestra.json の形を変えたら追従が要る（読むのは pane_id だけに絞る）。
- orch.py の更新からサイドバーへの反映は最大 5 秒遅れる。状態（hooks）の反映は今どおり即時。
- 状態順の並びをやめたので、「一番待たせているもの」は LEADER+n（今どおり待たせている順）で辿る。
