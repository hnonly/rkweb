#!/bin/bash
# =============================================================================
# 生成 V520 recovery 的 FIT 镜像（recovery.itb）
#
# 组成:
#   - kernel    : ref3588 编译的裸 Image（lzma 压缩后）
#   - fdt       : rk3588-aiot-3588a.dtb（V520 目标板 DTB）
#   - ramdisk   : initramfs.cpio.gz（busybox 恢复环境 + Web）
#
# 产物: recovery.itb，烧录到 eMMC 0x1000000(16MB) 起
#
# 用法（板端执行）:
#   bash build_recovery_itb.sh
# =============================================================================
set -euo pipefail

WORK=/vol2/uboot-build
KERNEL_IMAGE=/vol2/ref3588/arch/arm64/boot/Image           # 编译产物
DTB=/vol2/uboot-build/rk3588-aiot-3588a-net.dtb   # V520 DTB (6网口全启用 + HDMI)
INITRAMFS="$WORK/initramfs.cpio.gz"

echo "==> 检查素材"
[ -f "$KERNEL_IMAGE" ] || { echo "错误: 找不到内核 Image $KERNEL_IMAGE"; exit 1; }
[ -f "$DTB" ] || { echo "错误: 找不到 DTB $DTB"; exit 1; }
[ -f "$INITRAMFS" ] || { echo "错误: 找不到 initramfs $INITRAMFS（先跑 build_initramfs.sh）"; exit 1; }

ls -la "$KERNEL_IMAGE" "$DTB" "$INITRAMFS"

echo ""
echo "==> 压缩内核 (lzma)"
xz --format=lzma -k -c "$KERNEL_IMAGE" > "$WORK/kernel.lzma"
ls -la "$WORK/kernel.lzma"

echo ""
echo "==> 生成 recovery FIT (its)"
cat > "$WORK/recovery.its" <<'ITS'
/dts-v1/;

/ {
	description = "V520 recovery FIT";
	#address-cells = <1>;

	images {
		kernel {
			description = "V520 recovery kernel";
			data = /incbin/("kernel.lzma");
			type = "kernel";
			arch = "arm64";
			os = "linux";
			compression = "lzma";
			load = <0x02000000>;
			entry = <0x02000000>;
			hash-1 {
				algo = "sha256";
			};
		};
		fdt {
			description = "V520 recovery fdt";
			data = /incbin/("rec.dtb");
			type = "flat_dt";
			arch = "arm64";
			compression = "none";
			hash-1 {
				algo = "sha256";
			};
		};
		ramdisk {
			description = "V520 recovery initramfs";
			data = /incbin/("initramfs.cpio.gz");
			type = "ramdisk";
			arch = "arm64";
			os = "linux";
			compression = "gzip";
			hash-1 {
				algo = "sha256";
			};
		};
	};

	configurations {
		default = "recovery";
		recovery {
			description = "V520 recovery boot";
			kernel = "kernel";
			fdt = "fdt";
			ramdisk = "ramdisk";
			bootargs = "console=ttyS2,1500000 console=tty0";
		};
	};
};
ITS

# 准备 incbin 引用的文件到当前目录
cp "$DTB" "$WORK/rec.dtb"
cd "$WORK"
mkimage -f recovery.its recovery.itb

echo ""
echo "==> 完成"
ls -la "$WORK/recovery.itb"
echo "recovery.itb 大小: $(du -h "$WORK/recovery.itb" | cut -f1)"

# 校验: 必须 < 15MB (0x1000000~0x1F00000 之间)
SIZE=$(stat -c%s "$WORK/recovery.itb")
if [ "$SIZE" -gt 15728640 ]; then
    echo "警告: recovery.itb ($SIZE B) 超过 15MB，需要精简！"
else
    echo "OK: recovery.itb ($SIZE B) 在 15MB 限制内"
fi
