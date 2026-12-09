#!/bin/bash
# =============================================================================
# 构建 V520 recovery 的 initramfs（busybox + busybox-extras(httpd) + musl + Web 界面）
# 从 ref3588 的 Alpine rootfs 提取 busybox，加入 busybox-extras(httpd)，加入 Web 恢复界面
#
# 用法（板端执行）: bash build_initramfs.sh
# 产物: /vol2/uboot-build/initramfs.cpio.gz
# =============================================================================
set -euo pipefail

ROOTFS=/vol2/ref3588/rootfs
WORK=/vol2/uboot-build/initramfs
OUT=/vol2/uboot-build/initramfs.cpio.gz
HTTPD_EXTRA=/tmp/bex/bin/busybox-extras   # 含 httpd 的 busybox-extras

echo "==> 清理并创建 $WORK"
rm -rf "$WORK"
mkdir -p "$WORK"/{bin,sbin,etc,lib,proc,sys,dev,tmp,var,root,mnt,www/cgi-bin,www/uploads}

# 1. busybox + musl
cp -a "$ROOTFS/bin/busybox" "$WORK/bin/busybox"
cp -a "$ROOTFS/lib/ld-musl-aarch64.so.1" "$WORK/lib/" 2>/dev/null || true
cp -a "$ROOTFS/lib/libc.musl-aarch64.so.1" "$WORK/lib/" 2>/dev/null || true
for so in "$ROOTFS"/lib/*.so*; do
    [ -e "$so" ] && cp -a "$so" "$WORK/lib/" 2>/dev/null || true
done

# 1b. busybox-extras（提供 httpd），放进 sbin
if [ -f "$HTTPD_EXTRA" ]; then
    cp -a "$HTTPD_EXTRA" "$WORK/sbin/busybox-extras"
    echo "已加入 busybox-extras (httpd)"
else
    echo "警告: 找不到 $HTTPD_EXTRA，httpd 将不可用"
fi

# 2. 最小 /etc
cat > "$WORK/etc/passwd" <<'EOF'
root:x:0:0:root:/root:/bin/sh
EOF
cat > "$WORK/etc/group" <<'EOF'
root:x:0:
EOF
cat > "$WORK/etc/profile" <<'EOF'
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
export PS1='recovery# '
EOF

# 3. /init 脚本（全网口 DHCP + HDMI 显示 + Web）
cat > "$WORK/init" <<'INITEOF'
#!/bin/sh
export PATH=/bin:/sbin:/usr/bin:/usr/sbin

# 基础文件系统
mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mount -t devtmpfs devtmpfs /dev 2>/dev/null
mount -t tmpfs tmpfs /tmp 2>/dev/null
mount -t tmpfs tmpfs /var 2>/dev/null

# 设备节点
[ -c /dev/null ]    || mknod -m 666 /dev/null c 1 3
[ -c /dev/console ] || mknod -m 600 /dev/console c 5 1
[ -c /dev/ttyS2 ]   || mknod -m 666 /dev/ttyS2 c 4 66
[ -c /dev/tty0 ]    || mknod -m 666 /dev/tty0 c 4 0
[ -c /dev/tty1 ]    || mknod -m 666 /dev/tty1 c 4 1
[ -c /dev/urandom ] || mknod -m 666 /dev/urandom c 1 9

# 用 mdev 生成设备节点（eMMC/USB/NVMe/fb 需要）
mdev -s 2>/dev/null

hostname v520-recovery

# 日志：同时输出到串口 console 和 HDMI(tty0)
log() {
    echo "$@"
    echo "$@" > /dev/tty0 2>/dev/null
}

# 清屏并显示标题到 HDMI
echo -e "\033[2J\033[H" > /dev/tty0 2>/dev/null

log "=========================================="
log "      V520 RECOVERY 模式"
log "=========================================="
log ""
log "  正在初始化网络 (DHCP)..."
log ""

# 等待网卡就绪
sleep 3

# 收集所有网络接口（排除 lo），动态遍历不写死
IFACES=""
for iface in /sys/class/net/*/; do
    n=$(basename "$iface")
    [ "$n" = "lo" ] && continue
    IFACES="$IFACES $n"
done

log "  检测到网口:$(echo $IFACES | tr ' ' ',')"
log ""

# 每个网口独立后台 DHCP（并行，互不阻塞）
for n in $IFACES; do
    ifconfig "$n" up 2>/dev/null
    ( udhcpc -i "$n" -b -q -t 3 -T 2 2>/dev/null ) &
done

# 等待 DHCP 完成（最多 8 秒）
sleep 8

# 收集所有拿到的 IPv4
IPS=""
for n in $IFACES; do
    ip=$(ifconfig "$n" 2>/dev/null | grep 'inet ' | awk '{print $2}')
    if [ -n "$ip" ]; then
        IPS="$IPS $n=$ip"
        log "  [OK] $n -> $ip"
    else
        log "  [--] $n 未获取到 IP (可能未插网线)"
    fi
done

log ""
log "=========================================="
log "  V520 RECOVERY 已就绪"
if [ -n "$IPS" ]; then
    for p in $IPS; do
        log "  访问地址: http://${p#*=}"
    done
else
    log "  访问地址: 未获取到(请检查网线)"
fi
log "=========================================="
log "  串口 shell 可用"
log "=========================================="
log ""

# 启动 Web 服务（busybox-extras 的 httpd，CGI 模式）
mkdir -p /www/cgi-bin /www/uploads
httpd -h /www -p 80 2>/dev/null &

# 保存 IP 信息供 CGI 读取
: > /tmp/ipinfo.txt
for p in $IPS; do
    echo "$p" >> /tmp/ipinfo.txt
done

exec /bin/sh
INITEOF
chmod +x "$WORK/init"

# 4. Web 界面
cat > "$WORK/www/index.html" <<'HTMLEOF'
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>V520 Recovery</title>
<style>
body{font-family:sans-serif;margin:40px;background:#f5f5f5;max-width:900px;margin-left:auto;margin-right:auto}
h1{color:#333}
.card{background:#fff;border:1px solid #ddd;border-radius:8px;padding:20px;margin:15px 0}
h2{color:#555;margin-top:0}
.btn{background:#007bff;color:#fff;border:none;padding:10px 20px;border-radius:4px;cursor:pointer;font-size:14px}
.btn-danger{background:#dc3545}
.btn-warn{background:#ffc107;color:#333}
pre{background:#f0f0f0;padding:10px;border-radius:4px;overflow-x:auto;font-size:13px}
input[type=file]{margin:10px 0}
select,input[type=text]{padding:6px;font-size:14px;border:1px solid #ccc;border-radius:4px}
label{font-size:14px}
.ok{color:green}.err{color:red}
.hint{color:#888;font-size:12px}
</style>
</head>
<body>
<h1>V520 Recovery 恢复系统</h1>

<div class="card">
<h2>系统信息</h2>
<pre id="sysinfo">加载中...</pre>
</div>

<div class="card">
<h2>存储介质</h2>
<pre id="diskinfo">加载中...</pre>
</div>

<div class="card">
<h2>整盘镜像烧录</h2>
<p>上传完整磁盘镜像（含分区表），烧录到目标介质。可跳过 U-Boot 引导区避免覆盖引导程序。</p>
<input type="file" id="fwfile">
<div style="margin:10px 0">
<label>目标介质: </label>
<select id="target"></select>
<button class="btn" onclick="refreshDisks()">刷新介质列表</button>
</div>
<div style="margin:8px 0">
<label><input type="checkbox" id="skipuboot" checked> 跳过 U-Boot 引导区（32KB~32MB，保护 idbloader/u-boot/rec/env）</label>
</div>
<div class="hint">跳过逻辑：介质 [0,32KB) 和 [32MB,结束) 正常写入，[32KB,32MB) 保持不动。</div>
<div style="margin:10px 0">
<button class="btn btn-danger" onclick="doFlash()">开始烧录</button>
</div>
<div id="flash_result"></div>
</div>

<div class="card">
<h2>操作</h2>
<button class="btn" onclick="doAction('reboot')">重启系统</button>
<button class="btn" onclick="doAction('poweroff')">关机</button>
</div>

<script>
function loadInfo() {
    fetch('/cgi-bin/sysinfo.cgi').then(r=>r.text()).then(t=>document.getElementById('sysinfo').textContent=t);
    refreshDisks();
}
function refreshDisks() {
    fetch('/cgi-bin/diskinfo.cgi').then(r=>r.text()).then(t=>document.getElementById('diskinfo').textContent=t);
    fetch('/cgi-bin/diskinfo.cgi?list=1').then(r=>r.json()).then(list=>{
        var sel=document.getElementById('target');
        sel.innerHTML='';
        list.forEach(function(d){
            var o=document.createElement('option');
            o.value=d.dev;
            o.textContent=d.dev+' ('+d.type+' '+d.size+'MB)';
            sel.appendChild(o);
        });
    }).catch(()=>{});
}
function doFlash() {
    var f=document.getElementById('fwfile').files[0];
    var t=document.getElementById('target').value;
    var skip=document.getElementById('skipuboot').checked?'1':'0';
    if(!f){alert('请先选择固件文件');return;}
    if(!t){alert('请先选择目标介质');return;}
    if(!confirm('确定要烧录 '+f.name+' 到 '+t+' 吗？\n'+(skip==='1'?'将跳过 U-Boot 引导区(32KB~32MB)。':'将覆盖整个介质(含 U-Boot 区域)。')+'\n此操作不可逆！'))return;
    var fd=new FormData();
    fd.append('fw',f);
    fd.append('target',t);
    fd.append('skipuboot',skip);
    document.getElementById('flash_result').innerHTML='<pre>烧录中，请稍候...</pre>';
    fetch('/cgi-bin/flash.cgi',{method:'POST',body:fd})
        .then(r=>r.text()).then(t=>document.getElementById('flash_result').innerHTML='<pre>'+t+'</pre>');
}
function doAction(a) {
    if(!confirm('确定执行 '+a+' 吗？'))return;
    fetch('/cgi-bin/action.cgi?act='+a).then(r=>r.text()).then(t=>alert(t));
}
loadInfo();
</script>
</body>
</html>
HTMLEOF

# 5. CGI 脚本
cat > "$WORK/www/cgi-bin/sysinfo.cgi" <<'CGIEOF'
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
CGIEOF
chmod +x "$WORK/www/cgi-bin/sysinfo.cgi"

cat > "$WORK/www/cgi-bin/diskinfo.cgi" <<'CGIEOF'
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
CGIEOF
chmod +x "$WORK/www/cgi-bin/diskinfo.cgi"

cat > "$WORK/www/cgi-bin/flash.cgi" <<'CGIEOF'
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
CGIEOF
chmod +x "$WORK/www/cgi-bin/flash.cgi"

cat > "$WORK/www/cgi-bin/action.cgi" <<'CGIEOF'
#!/bin/sh
echo "Content-Type: text/plain; charset=utf-8"
echo ""
ACT=$(echo "$QUERY_STRING" | sed -n 's/.*act=\([a-z]*\).*/\1/p')
case "$ACT" in
    reboot) echo "正在重启..."; sync; reboot;;
    poweroff) echo "正在关机..."; sync; poweroff;;
    *) echo "未知动作: $ACT";;
esac
CGIEOF
chmod +x "$WORK/www/cgi-bin/action.cgi"

# 6. busybox 软链接（含网络和 web 所需命令）
cd "$WORK/bin"
for cmd in sh ls cat cp mv rm mkdir rmdir mount umount mknod chmod chown \
           echo printf sleep sync dd df du grep head tail sed awk cut \
           ifconfig udhcpc wget nc ping reboot poweroff halt \
           fdisk partprobe mdev hostname dmesg free ps top kill killall \
           ln readlink basename dirname tar gzip gunzip hexdump od md5sum \
           find xargs test [ expr true false stty tty clear more less vi \
           route ip stat blkid tr tee seq sort uniq wc touch chroot \
           switch_root pivot_root; do
    ln -sf busybox "$cmd" 2>/dev/null || true
done
cd - >/dev/null

# httpd 软链接（指向 busybox-extras）
cd "$WORK/sbin"
ln -sf busybox-extras httpd 2>/dev/null || true
for cmd in ftpd tftpd telnetd; do
    ln -sf busybox-extras "$cmd" 2>/dev/null || true
done
cd - >/dev/null

# 7. 打包 cpio.gz
echo "==> 打包 $OUT"
cd "$WORK"
find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$OUT"
cd - >/dev/null

echo ""
echo "==> 完成"
ls -la "$OUT"
echo "initramfs 大小: $(du -h "$OUT" | cut -f1)"
