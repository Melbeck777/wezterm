#!/bin/bash
# WezTerm 左サイドバー用のペインで動かすプロセス
#   表示は agents.lua が inject_output で直接描画するので、ここは入力を待つだけ(CPU ほぼ 0)
#   "q" を受け取ると終了する(agents.lua が不要になったサイドバーを閉じるのに使う)

# agents.lua がサイドバーペインを識別するためのユーザ変数とタイトル
printf '\033]1337;SetUserVar=agent_sidebar=%s\007' "$(printf 1 | base64)"
printf '\033]2;agents\007'
stty -echo 2>/dev/null

while IFS= read -rsn1 key; do
    [ "$key" = q ] && break
done
