# LicheePi Zero 固件编译指南

本仓库为 Buildroot 2026.11-rc3，板级配置 `configs/sipeed_licheepi_zero_defconfig`。

当前配置：

- Linux：跟随本树最新版本（当前 7.3.7）
- U-Boot：跟随本树最新版本（当前 2026.10）
- 工具链：Buildroot 内部 glibc 工具链（不依赖 x86_64 预编译工具链，可在 arm64 宿主上构建）
- 功能：USB OTG 模拟 CDC ACM 串口（ttyGS0）、Dropbear SSH、eth0 DHCP

> Buildroot 只能在 Linux 上运行。macOS 宿主请使用 Docker（见下文方式 B）。

## 方式 A：Linux 主机直接编译

以 Debian/Ubuntu 为例安装依赖：

```bash
sudo apt-get update
sudo apt-get install -y \
    build-essential binutils git make patch diffutils findutils \
    sed perl python3 bc gawk \
    bison flex libncurses-dev libssl-dev libelf-dev \
    wget ca-certificates xz-utils bzip2 gzip tar cpio \
    unzip rsync file
```

配置并编译：

```bash
make sipeed_licheepi_zero_defconfig
make -j"$(nproc)"
```

产物在 `output/images/`。

如需把构建目录放到源码树之外（推荐）：

```bash
make O=../build-licheepi-zero sipeed_licheepi_zero_defconfig
make O=../build-licheepi-zero -j"$(nproc)"
# 产物：../build-licheepi-zero/images/
```

注意：不要用 root 直接编译；构建过程需要约 5–8 GB 磁盘空间。

## 方式 B：macOS / 其他宿主用 Docker 编译

在仓库根目录执行。源码以只读方式挂载，构建输出 `O=/out` 留在容器内，编译完成后用 `docker cp` 取出，避免 macOS 文件系统大小写和权限问题。

```bash
# 1. 启动构建容器
docker create --name licheepi-build \
    -v "$PWD:/src:ro" \
    debian:bookworm-slim sleep infinity
docker start licheepi-build

# 2. 安装依赖
docker exec licheepi-build bash -c '
    apt-get update &&
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates wget curl git xz-utils bzip2 gzip tar cpio \
        unzip rsync file bc build-essential binutils make patch \
        diffutils findutils sed perl python3 bison flex \
        libncurses-dev libssl-dev libelf-dev gawk'

# 3. 配置并编译（容器内为 root，需 FORCE_UNSAFE_CONFIGURE=1）
docker exec -it licheepi-build bash -c '
    cd /src &&
    make O=/out sipeed_licheepi_zero_defconfig &&
    FORCE_UNSAFE_CONFIGURE=1 make O=/out -j"$(nproc)"'

# 4. 取出镜像
mkdir -p output-licheepi
docker cp licheepi-build:/out/images output-licheepi/images
```

说明：源码以只读方式挂载时，Buildroot 默认的 `DL_DIR`（`/src/dl`）不可写，日志中会出现
`mkdir: cannot create directory '/src/dl': Read-only file system` 警告，下载缓存会落到容器
根目录（如 `/linux`、`/gcc`）。不影响构建；若想固定缓存位置，给 make 追加
`BR2_DL_DIR=/out/dl`。

后续增量重编（保留容器即可）：

```bash
docker start licheepi-build
docker exec -it licheepi-build bash -c '
    cd /src && FORCE_UNSAFE_CONFIGURE=1 make O=/out -j"$(nproc)"'
docker cp licheepi-build:/out/images output-licheepi/images
```

完全清理重建：

```bash
docker exec -it licheepi-build bash -c '
    cd /src && make O=/out clean && \
    FORCE_UNSAFE_CONFIGURE=1 make O=/out -j"$(nproc)"'
```

不要在容器运行时启动第二个 `make`（同一个 `O=` 目录会冲突）。

## 构建产物

`output/images/`（或 `output-licheepi/images/`）主要文件：

| 文件 | 说明 |
|---|---|
| `sdcard.img` | 完整 SD 卡镜像，直接烧录 |
| `u-boot-sunxi-with-spl.bin` | U-Boot + SPL（eGON 头） |
| `zImage` | 内核 |
| `sun8i-v3s-licheepi-zero{,-dock,-dock-leds}.dtb` | 设备树 |
| `boot.vfat` / `rootfs.ext4` | boot 分区与根文件系统 |
| `boot.scr` | U-Boot 启动脚本（加载 dock-leds DTB） |

## 烧录

```bash
# Linux，确认 /dev/sdX 是 SD 卡设备
sudo dd if=output-licheepi/images/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress

# macOS
diskutil unmountDisk /dev/diskN
sudo dd if=output-licheepi/images/sdcard.img of=/dev/rdiskN bs=4m
```

也可使用 balenaEtcher 等工具。

## 首次启动与登录

### 板载 RGB 状态灯

启动使用 `sun8i-v3s-licheepi-zero-dock-leds.dtb`，重新启用板载 PG0/PG1/PG2 RGB。Dock 的 MMC1 使用同一组 PG0~PG5，因此 **MMC1 被禁用**，`/dev/mmcblk1` 不再出现。

- 绿色 PG0：`heartbeat`，系统存活，闪烁频率随负载变化
- 蓝色 PG1：`disk-activity`，SD 卡/根文件系统 I/O
- 红色 PG2：`panic`，内核 panic 时点亮

对应 `/sys/class/leds/licheepi:{green,blue,red}:usr`；可用 trigger 可查看 `cat /sys/class/leds/licheepi:green:usr/trigger`，重启后仍按 DTS 默认值启动。

### USB 复合设备（串口 + 网卡 + SMB 文件访问）

用 Micro-USB **数据线** 将板子的 OTG 口接到主机（该口同时供电）。`S11usbgadget` 通过 configfs 创建 CDC NCM + CDC ACM 复合 gadget：

- CDC ACM 串口：
  - Linux：`/dev/ttyACM0`，`picocom -b 115200 /dev/ttyACM0`
  - macOS：`/dev/cu.usbmodem*`，`screen /dev/cu.usbmodem* 115200`
  - Windows：设备管理器中的 COM 口
- CDC NCM 网卡（`usb0`）：板子固定 `192.168.7.2/24`，`dnsmasq` 给主机分配 `192.168.7.100-199`；不提供网关/DNS，主机保留原来的互联网连接
- `ksmbd` 在 `usb0` 上把根文件系统共享为 `rootfs`，可读写

主机访问（用户名 `root`，密码 `licheepi`）：

- macOS：Finder → 前往 → 连接服务器 → `smb://192.168.7.2/rootfs`
- Windows 11：资源管理器 → `\\192.168.7.2\rootfs`（Windows 11 自带 CDC NCM 驱动；Windows 10 无内置 NCM，需安装 Microsoft NCM 驱动，或改用板子的以太网口）
- Linux：文件管理器打开 `smb://192.168.7.2/rootfs`，或 `smbclient //192.168.7.2/rootfs -U root`

SMB 密码与系统 root 密码独立（当前都设为 `licheepi`，可在板子上用 `ksmbd.adduser -u -p <新密码> root` 修改）。共享以 root 读写，能直接修改根文件系统，仅建议在受控的 USB 直连环境使用。若要通过以太网访问 SMB，把 `/etc/ksmbd/ksmbd.conf` 的 `interfaces` 改为 `usb0 eth0` 并重启 `ksmbd`。

端点预算：NCM 2 IN + 1 OUT，ACM 2 IN + 1 OUT，合计 4 IN + 2 OUT，正好在 V3s 的 4 IN + 4 OUT 内。

登录用户 `root`，密码 `licheepi`。USB gadget 不是内核 console，U-Boot/内核启动日志仍走 UART（`ttyS0`，115200 8N1），登录后可用 `dmesg` 查看。

### 以太网 SSH

板子启动时对 `eth0` 发起 DHCP 请求。从路由器租约列表获取 IP，或在串口控制台执行：

```bash
ip addr show eth0
```

然后：

```bash
ssh root@<IP>
```

密码同样是 `licheepi`。**登录后请立即执行 `passwd` 修改**。

以太网口位于 LicheePi Zero Dock（RJ45）；`boot.cmd` 固定加载 `sun8i-v3s-licheepi-zero-dock-leds.dtb`，其中 EMAC 与 RGB 状态灯已启用、MMC1 已禁用。基础板没有 RJ45，需要 Dock 或自行引出 PHY。

## 预装工具

- `i2c-tools`：`i2cdetect`、`i2cget`、`i2cset`、`i2cdump`、`i2ctransfer`（内核已内建 `I2C_MV64XXX` 与 `I2C_CHARDEV`）
- `libgpiod` 及命令行工具：`gpiodetect`、`gpioinfo`、`gpioget`、`gpioset`、`gpiomon`
- `ntp`：`ntpd` 与 `/etc/init.d/S49ntp`，默认使用 `pool.ntp.org` 服务器
- `vim`（含 runtime）与 `nano`

## 首次启动自动扩容 rootfs

镜像按 60 MiB 制作。首次启动时 `/etc/init.d/S10growroot` 会把根分区和文件系统扩展到整张 SD 卡：

1. `sfdisk --no-reread -N 2 /dev/mmcblk0` 把分区 2 扩到卡尾（只改分区表）；
2. `partx -u /dev/mmcblk0` 通过 BLKPG 通知内核新大小（内核支持对已挂载分区执行 resize）；
3. `resize2fs /dev/mmcblk0p2` 在线扩容 ext4；
4. 成功后写入 `/etc/.rootfs-grown`，后续启动直接跳过。

脚本位于 `board/sipeed/licheepi_zero/rootfs-overlay/etc/init.d/S10growroot`，通过 `BR2_ROOTFS_OVERLAY` 注入。只处理 SD 卡上的根分区（`/dev/mmcblk*pN`），其他根设备会跳过；重新烧录镜像后会再次执行。

依赖：内核 `CONFIG_EXT4_FS` 与 `BLKPG_RESIZE_PARTITION`（Linux 3.6+），用户态 `sfdisk`、`partx`、`resize2fs`（已启用）。

## 配置说明

- `configs/sipeed_licheepi_zero_defconfig`：板级配置，包含内部工具链、latest 内核/U-Boot、USB gadget、Dropbear、SMB/DHCP 服务、root 密码（明文，仅开发板使用）。
- `board/sipeed/licheepi_zero/linux-gadget.config`：内核 fragment，启用 USB configfs composite（CDC NCM + CDC ACM）与 ksmbd SMB3 server。
- `board/sipeed/licheepi_zero/linux-led.config`：内核 fragment，启用 GPIO LED、heartbeat/disk-activity/panic trigger。
- `board/sipeed/licheepi_zero/linux-dts/allwinner/sun8i-v3s-licheepi-zero-dock-leds.dts`：在 Dock DTS 上启用 RGB 状态灯并禁用 MMC1。
- `board/sipeed/licheepi_zero/post-build.sh`：向 `/etc/inittab` 追加 `ttyGS0` getty，并给 `usb0` 配置静态地址。
- `board/sipeed/licheepi_zero/rootfs-overlay/`：首次启动扩容、USB gadget、ksmbd 配置/启动脚本与 `usb0` DHCP 配置。
- 无 board patch 目录；内核/U-Boot 哈希来自 `linux/<版本>/`、`package/linux-headers/<版本>/` 与 `boot/uboot/uboot.hash`，`BR2_DOWNLOAD_FORCE_CHECK_HASHES=y` 仍然生效。

## 常见问题

- **修改了工具链或内核头文件版本后编译异常**：`make clean` 后全量重编（`O=` 目录同样适用），不要只做增量。
- **改了 `BR2_SYSTEM_DHCP` 但 `/etc/network/interfaces` 没变**：`make ifupdown-scripts-dirclean` 后重新 `make`。
- **升级 Buildroot 后内核/U-Boot 版本变化**：配置使用 latest 选项，版本随源码树变化；若内核头文件系列随之变化，请 `make clean`。
- **SSH 登录慢**：已启用 `BR2_PACKAGE_DROPBEAR_DISABLE_REVERSEDNS`；若仍慢，检查板子 DNS/网关配置。
- **USB 串口没有设备**：确认使用数据线而非纯充电线；OTG 口需处于从设备模式（标准 Micro-B 线，ID 悬空）。
