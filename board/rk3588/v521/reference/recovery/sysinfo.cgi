#!/bin/sh
echo "Content-Type: text/plain; charset=utf-8"
echo ""
echo "主机名: $(hostname)"
echo "内核: $(uname -r)"
echo "架构: $(uname -m)"
echo "IP地址:"
for i in /sys/class/net/*/; do
    n=$(basename $i)
    [ "$n" = "lo" ] && continue
    ip=$(ifconfig $n 2>/dev/null | grep 'inet ' | awk '{print $2}')
    [ -n "$ip" ] && echo "  $n: $ip"
done
echo "运行时间: $(cat /proc/uptime 2>/dev/null | awk '{print $1" 秒"}')"
echo "内存: $(free 2>/dev/null | grep Mem | awk '{print $3"/"$2" KB"}')"
