# 0001. AIセッション一覧を左端の専用ペインで表示する

- Status: Accepted (描画方式と状態判定は 0002 で更新)
- Date: 2026-11-26

## Context
WezTerm を開いている間、常に画面左端に AI エージェント(Claude Code 等)のセッションを縦に一覧表示し、
どれが実行中/完了/入力待ちかを把握したい。ウィンドウやタブを分けても表示されている必要がある。
WezTerm にはネイティブのサイドバー機能がなく、ステータスバー(set_left_status)は横一列しか描けない。

## Decision
- 各タブのアクティブ化時(update-status)に、サイドバーが無ければ `top_level = true` の Left split で
  `scripts/agent-sidebar.sh` を動かす幅 28 セルのペインを差し込む。
- 一覧の中身は Lua 側(agents.lua)が既存の `collect()` で全ウィンドウ・全ワークスペースを集計し、
  `~/.cache/wezterm-agents/sidebar.txt` に ANSI 付きテキストとして書き出す(tmp→rename でアトミック)。
  サイドバースクリプトはそれを 1 秒ごとに表示するだけ。
- サイドバーペインはユーザ変数 `agent_sidebar` と `wezterm.GLOBAL.agent_sidebar_panes` で識別する。
- 閉じるときはペインに `q` を送り、スクリプト自身が終了する。タブにサイドバーしか残っていない場合も同様。
- `LEADER + b` で全体の表示/非表示を切り替え。非表示中は従来どおりタブバー左に横並び表示する。
- 状態は Claude Code の hooks(scripts/claude-hooks.json)から OSC 1337 SetUserVar で受け取る(既存方式)。

## Consequences
- 集計ロジックが Lua の 1 箇所に集約され、ピッカー・右ステータス・サイドバーで同じ結果になる。
- サイドバーは通常のペインなので、`LEADER + h` で移動できてしまう・ズーム中は隠れる。
  (`LEADER + h/j/k/l` で入ってしまう点は ADR 0008 で塞いだ。マウス・PaneSelect では今も入れる)
- 手動でサイドバーを閉じても 1 秒以内に再生成される(常時表示の要件どおり)。消したいときは `LEADER + b`。
