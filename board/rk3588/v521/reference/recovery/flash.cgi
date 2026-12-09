#!/bin/sh
# CGI: 整盘镜像烧录（multipart 上传）
# 参数: target=设备, skipuboot=1/0
# 上传文件通过 stdin 读取（busybox httpd 将 POST body 传入 stdin）
echo "Content-Type: text/plain; charset=utf-8"
echo ""

TARGET=""
SKIP=0

# 解析 multipart: 读取 CONTENT_TYPE 获取 boundary
CT="$CONTENT_TYPE"
BOUNDARY=$(echo "$CT" | sed -n 's/.*boundary=\(.*\)/\1/p')
BOUNDARY=$(echo "$BOUNDARY" | tr -d '"')

if [ -z "$BOUNDARY" ]; then
    echo "错误: 无法解析 multipart boundary"
    exit 1
fi

# 把整个 body 读入临时文件（先解析出字段和文件）
TMPBODY=/tmp/flash_body.bin
TMPFW=/tmp/flash_fw.img
cat > "$TMPBODY"

# 提取 target 字段
TARGET=$(grep -a -A3 'name="target"' "$TMPBODY" 2>/dev/null | tail -1 | tr -d '\r')
# 提取 skipuboot 字段
SKIP=$(grep -a -A3 'name="skipuboot"' "$TMPBODY" 2>/dev/null | tail -1 | tr -d '\r')
# 提取 fw 文件内容（name="fw" 段之后，到下一个 boundary 之前）
# 用 awk 提取 fw 文件二进制段
awk -v b="$BOUNDARY" '
    BEGIN{infw=0}
    /name="fw"/{infw=1; next}
    infw && index($0, b)!=0 {exit}
    infw {print}
' "$TMPBODY" | tail -n +3 > "$TMPFW"   # 跳过 content-type 和空行

if [ -z "$TARGET" ]; then
    echo "错误: 未指定目标介质"
    exit 1
fi

if [ ! -b "$TARGET" ]; then
    echo "错误: 目标 $TARGET 不是有效的块设备"
    exit 1
fi

FWSIZE=$(stat -c%s "$TMPFW" 2>/dev/null || echo 0)
if [ "$FWSIZE" -lt 1048576 ]; then
    echo "错误: 固件文件异常（大小 $FWSIZE 字节）"
    exit 1
fi

echo "目标介质: $TARGET"
echo "固件大小: $FWSIZE 字节 ($((FWSIZE/1024/1024)) MB)"
echo "跳过 U-Boot: $([ "$SKIP" = "1" ] && echo '是(32KB~32MB)' || echo '否')"
echo ""

# 卸载目标上的挂载（避免写入冲突）
for mp in $(mount | grep "^$TARGET" | awk '{print $3}'); do
    umount "$mp" 2>/dev/null || true
done

if [ "$SKIP" = "1" ]; then
    # ============ 跳过 U-Boot 区域：分三段写入 ============
    # 第1段: [0, 32KB) 即 0~0x8000 字节 = 前 64 扇区 (GPT头/MBR)
    echo "[1/3] 写入 0~32KB (前64扇区)..."
    dd if="$TMPFW" of="$TARGET" bs=512 skip=0 seek=0 count=64 conv=notrunc 2>/dev/null
    # 第2段跳过 [32KB, 32MB) = [0x8000, 0x2000000)
    echo "[2/3] 跳过 32KB~32MB (U-Boot 引导区，保护中)..."
    # 第3段: [32MB, 固件结束)
    echo "[3/3] 写入 32MB~结束..."
    dd if="$TMPFW" of="$TARGET" bs=1048576 skip=32 seek=32 conv=notrunc 2>/dev/null
    echo ""
    echo "完成：已烧录整盘镜像（跳过 32KB~32MB 引导区）"
else
    # ============ 完整烧录（覆盖一切）============
    echo "[1/1] 完整烧录整盘镜像..."
    dd if="$TMPFW" of="$TARGET" bs=1048576 conv=notrunc 2>/dev/null
    echo ""
    echo "完成：已完整烧录整盘镜像"
fi

sync
rm -f "$TMPBODY" "$TMPFW"
echo ""
echo "请重启系统进入新固件。"
