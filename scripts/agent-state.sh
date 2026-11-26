#!/bin/sh
# Claude Code hooks から呼ばれ、WezTerm のペインに agent_state を通知する(AI は呼ばない)
#   usage: agent-state.sh <idle|running|waiting|done|ended>
input=$(cat 2>/dev/null)   # hook の JSON 入力
[ -n "$WEZTERM_PANE" ] || exit 0
state=$1
case "$state" in
    idle)
        # 自動 compact でも SessionStart が来るが、作業中なので状態は変えない
        case "$input" in *'"compact"'*) exit 0 ;; esac ;;
    waiting)
        # 60秒放置の通知(idle_prompt)は「入力待ち」ではないので無視(完了のままにする)
        case "$input" in *idle_prompt*|*'waiting for your input'*) exit 0 ;; esac ;;
esac
val=$(printf '%s:%s' "$state" "$(date +%s)" | base64 | tr -d '\n')
printf '\033]1337;SetUserVar=%s=%s\007' agent_state "$val" > /dev/tty 2>/dev/null
exit 0
