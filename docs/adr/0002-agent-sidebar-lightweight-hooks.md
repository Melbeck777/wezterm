# 0002. サイドバーを WezTerm 直接描画にし、状態は hooks + タイトルで判定する

- Status: Accepted
- Date: 2026-11-26
- Supersedes: 0001 の「一覧ファイル書き出し」「プロセス問い合わせによる検出」部分

## Context
0001 の実装では全セッションが「不明」のまま変化せず、また
サイドバーのスクリプトが毎秒 `cat` を起動し、Lua が毎秒全ペインのプロセス情報を OS に問い合わせていた。
要件として「WezTerm の機能として表現」「CPU・メモリを抑える」「token 消費 0」が加わった。

## Decision
- 状態の一次情報は Claude Code hooks(`scripts/claude-hooks.json` を `~/.claude/settings.json` に登録)。
  SessionStart=idle / UserPromptSubmit・PostToolUse=running / Notification=waiting / Stop=done / SessionEnd=ended。
  自動 compact の SessionStart と 60 秒放置通知(idle_prompt)は無視する。hooks はシェルのみで AI を呼ばない。
- hooks の値が無いペインはタイトル先頭(✳=待機、スピナー=実行中)で推定する。
- プロセス問い合わせは状態を持つペインに限り 10 秒に 1 回(終了済みの取りこぼし対策)。
- サイドバーペインのプロセスは入力待ちのみ。描画は Lua が `pane:inject_output()` で行い、
  内容・幅が変わったときだけ描き直す。経過時間は分単位にして再描画回数を抑える。
- top_level split の size はセル数だと複数ペインのタブで幅が崩れるため、タブ幅に対する割合で指定。

## Consequences
- 状態変化は hooks 経由で即時反映、それ以外の CPU 負荷はメモリ上の値の比較程度。
- hooks 登録前から動いているセッションは「完了」と「入力待ち」を区別できない(待機と表示)。

## 追記 (2026-11-27): リサイズ時の扱い
- フルスクリーン切り替えなどでペインが一瞬細くなり、リフローで中身が崩れるため、
  `window-resized` とサイズ変化時に必ず描き直す(スクロールバックも消去)。
- サイドバー幅の自動補正はしない。`wezterm cli adjust-pane-size --pane-id` は指定ペインではなく
  タブのアクティブペインを動かすため、入力中のペインが縮み続けた。幅のずれは手で調整する。
- 幅が大きくずれたら作り直す処理も、分割のやり直しで他ペインを潰したため廃止。
