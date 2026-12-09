#!/bin/sh
# CGI: 枚举存储介质。?list=1 时输出 JSON 供下拉框使用，否则输出文本。
listmode=0
echo "$QUERY_STRING" | grep -q 'list=1' && listmode=1

# 收集介质信息: 遍历块设备
get_disks() {
    for d in /dev/mmcblk* /dev/sd* /dev/nvme*; do
        [ -b "$d" ] || continue
        # 跳过分区，只取整盘
        case "$d" in
            *p[0-9]*) continue ;;
        esac
        [ "$d" = "/dev/mmcblk0boot0" ] && continue
        [ "$d" = "/dev/mmcblk0boot1" ] && continue
        base=$(basename "$d")
        sz=$(cat /sys/class/block/$base/size 2>/dev/null)
        sz_mb=0
        [ -n "$sz" ] && sz_mb=$((sz*512/1024/1024))
        # 类型识别
        case "$d" in
            /dev/mmcblk*) type="eMMC/SD" ;;
            /dev/nvme*)   type="M.2 NVMe" ;;
            /dev/sd*)     type="USB/SATA" ;;
            *)            type="未知" ;;
        esac
        echo "$d|$type|$sz_mb"
    done
}

if [ "$listmode" = "1" ]; then
    echo "Content-Type: application/json; charset=utf-8"
    echo ""
    echo "["
    first=1
    get_disks | while IFS='|' read dev type sz; do
        [ $first -eq 0 ] && echo ","
        first=0
        printf '{"dev":"%s","type":"%s","size":%s}' "$dev" "$type" "$sz"
    done
    echo ""
    echo "]"
else
    echo "Content-Type: text/plain; charset=utf-8"
    echo ""
    echo "块设备列表:"
    get_disks | while IFS='|' read dev type sz; do
        printf '  %-22s %-10s %s MB\n' "$dev" "$type" "$sz"
    done
    echo ""
    echo "分区:"
    for d in /dev/mmcblk*p* /dev/sd*[0-9] /dev/nvme*p*; do
        [ -b "$d" ] || continue
        base=$(basename "$d")
        sz=$(cat /sys/class/block/$base/size 2>/dev/null)
        sz_mb=0
        [ -n "$sz" ] && sz_mb=$((sz*512/1024/1024))
        echo "  $d (${sz_mb} MB)"
    done
    echo ""
    echo "挂载点:"
    mount | grep -vE 'proc|sysfs|devpts|tmpfs|devtmpfs'
fi
