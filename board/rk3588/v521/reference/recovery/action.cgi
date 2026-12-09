#!/bin/sh
echo "Content-Type: text/plain; charset=utf-8"
echo ""
ACT=$(echo "$QUERY_STRING" | sed -n 's/.*act=\([a-z]*\).*/\1/p')
case "$ACT" in
    reboot) echo "正在重启..."; sync; reboot;;
    poweroff) echo "正在关机..."; sync; poweroff;;
    *) echo "未知动作: $ACT";;
esac
