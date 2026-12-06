#!/bin/sh
# pane を中のプロセスを保ったまま移動する(ADR 0003)。pane_move.lua から呼ばれる
#   usage: pane-move.sh <wezterm 実行ファイル> swap <pane A> <pane B>   A と B の位置・大きさを入れ替え、A にフォーカス
#          pane-move.sh <wezterm 実行ファイル> into <pane A> <pane D>   A を D の右に差し込み、A にフォーカス(別タブ/別ウィンドウ用)
#          pane-move.sh <wezterm 実行ファイル> insert <pane A> <pane D> <--left|--right|--top|--bottom>
#                                                  A を D の指定側に差し込み(D を半分に割る)、A にフォーカス(ADR 0005)
#
# 同じタブの中で `split-pane --move-pane-id` を使うと、移動元を外した後の pane 番号のずれで
# "invalid pane_index" になり、移動中の pane が画面から消えることがある(20240203)。
# そのため swap は、仮 pane で元の場所を確保 → 一時タブへ退避 → 仮 pane の隣へ戻す、の順で行う。
set -e
wez=$1
op=$2
a=$3
b=$4
c=$5
# 呼び出した GUI(親プロセス = wezterm-gui)に命令する。WEZTERM_UNIX_SOCKET が無いと wezterm cli は既定の
# GUI(最初に起動したもの)に繋がり、GUI を別の GUI の pane から起動した場合は WEZTERM_UNIX_SOCKET がその別の GUI を指している。
# どちらも GUI を 2 つ動かしているとき(worktree の設定での確認中など)に別の GUI の pane を動かしてしまうため、親の GUI のソケットを優先する
if [ -S "$HOME/.local/share/wezterm/gui-sock-$PPID" ]; then
    export WEZTERM_UNIX_SOCKET="$HOME/.local/share/wezterm/gui-sock-$PPID"
fi
cli() { "$wez" cli "$@"; }

case "$op" in
    swap)
        # 1. 両方の場所を仮 pane で確保する(大きさは仮 pane が引き継ぐ)
        pa=$(cli split-pane --pane-id "$a" --bottom --cells 1 -- sleep 60)
        pb=$(cli split-pane --pane-id "$b" --bottom --cells 1 -- sleep 60)
        # 2. 本体を一時タブへ退避する(同じタブ内の移動を避ける)
        cli move-pane-to-new-tab --pane-id "$a" >/dev/null
        cli move-pane-to-new-tab --pane-id "$b" >/dev/null
        # 3. 相手の仮 pane の隣へ戻し、仮 pane を閉じる → 仮 pane の場所をそのまま引き継ぐ
        cli split-pane --pane-id "$pb" --bottom --move-pane-id "$a" >/dev/null
        cli kill-pane --pane-id "$pb"
        cli split-pane --pane-id "$pa" --bottom --move-pane-id "$b" >/dev/null
        cli kill-pane --pane-id "$pa"
        cli activate-pane --pane-id "$a"
        ;;
    into)
        # 別タブ/別ウィンドウへの移動は番号ずれが起きないので直接移す
        cli split-pane --pane-id "$b" --right --move-pane-id "$a" >/dev/null
        cli activate-pane --pane-id "$a"
        ;;
    insert)
        case "$c" in
            --left|--right|--top|--bottom) ;;
            *)
                echo "invalid direction: $c" >&2
                exit 2
                ;;
        esac
        # 1. A を一時タブへ退避する。A と D が同じタブだと split-pane --move-pane-id で
        #    pane 番号がずれて A が消えることがあるため、常にタブをまたぐ移動にする(ADR 0003/0005)
        cli move-pane-to-new-tab --pane-id "$a" >/dev/null
        # 2. D の指定側へ戻す(大きさは split-pane の既定 = D を半分に割る)
        cli split-pane --pane-id "$b" "$c" --move-pane-id "$a" >/dev/null
        cli activate-pane --pane-id "$a"
        ;;
    *)
        echo "unknown op: $op" >&2
        exit 2
        ;;
esac
