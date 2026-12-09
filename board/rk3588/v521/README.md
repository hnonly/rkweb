# V521（Kenexs，RK3588）

RK3588 + LPDDR4 板，硬件特征：**2 个板载 GMAC + 5 个 PCIe = 6 网口 + NGFF/M.2**。

## 板型依据

- 用户提供的可用 DTB 反编译文件 `reference/rk3588-v521-working.dts`（10303 行）。
  文件头沿用了 `Radxa ROCK 5B` 的 model/compatible（板子借用了 rock-5b 的 DTS 基础），
  但实际硬件是 V521。
- 该 DTB 与远程编译机 `192.168.99.17:/vol2/ref3588`（6.18.57 内核树）的
  `rk3588-rock-5b.dts` 系列 **92% 节点一致**，是仓库里能找到的最接近源码。
- V521 相对标准 rock-5b 的板级差异（已写进 `-over.dtsi`）：
  - `gmac0`(fe1b0000)、`gmac1`(fe1c0000) 都启用，`phy-mode = rgmii-rxid`
  - 5 个 PCIe host 全部启用：fe150000/fe160000/fe170000/fe180000/fe190000
  - NGFF/M.2 由 `vcc3v3_pcie30` 供电

> V520 曾借用过 AIoT-3588A 的 recovery 代码，但那是另一块板子；
> `reference/aiot-3588a-net.dtb.bin` 只作资料留存，不是板型依据。

## 本目录内容

| 文件 | 说明 |
|---|---|
| `board.conf` | 板名、defconfig、DDR bin、可刷目标 |
| `files/dts/upstream/src/arm64/rockchip/rk3588-v521.dts` | 主 DTS，只放板级身份（SoC 节点由 u-boot.dtsi 后引入） |
| `files/arch/arm/dts/rk3588-v521-u-boot.dtsi` | U-Boot glue（引入 rk3588-u-boot.dtsi、SPL 启动顺序、删除 optee） |
| `files/arch/arm/dts/rk3588-v521-over.dtsi` | 2 GMAC + 5 PCIe + rkdev-web 节点（构建时追加到主 DTS 末尾） |
| `files/configs/rkdev-v521_defconfig` | 指向 `rockchip/rk3588-v521` 设备树 |
| `reference/` | 用户可用 DTS、备份 DTB、分区布局、recovery/Web 代码；仅供参考，不参与编译 |

DTB 以 `.dtb.bin` 后缀存放，绕开仓库根目录的 `*.dtb` 忽略规则。

## 编译

```bash
./build.sh rk3588/v521
```

产物：

- `out/v521-rkweb-16m.img` —— maskrom 写 0x0
- `out/v521-uboot.img` —— 写 0x800000，只换 U-Boot

## 验证记录

DTS 在 192.168.99.17 用 `cpp + dtc` 按 rkweb 的真实拼接顺序
（主 DTS → `rk3588-v521-u-boot.dtsi` → `rk3588-v521-over.dtsi`）编译通过。
反编译产物确认：2 个 GMAC 与 5 个 PCIe 节点全部 `status = "okay"`，
`rkdev-web` 节点完整保留。

## 注意

- 备份里 `0.uboot.img` 是 Rockchip 通用 FIT；本板用本树重编的 16 MiB 布局。
- 备份的 `5.rootfs.img` 有 15 GB，不入库；分区布局见 `PARTITIONS.md`。
- 远端 recovery 方案（Linux + initramfs + CGI）与本仓 rkweb（U-Boot 内置 HTTP）
  是两套不同实现，`reference/recovery/` 只作资料留存。
