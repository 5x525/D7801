# D7801 — Padavan（hanwckf/rt-n56u）云编译板型

B-LINK D7801（MT7620N，64MB DDR，8MB SPI Flash，单频 2.4GHz 2T2R 300Mbps，1WAN+4LAN 百兆）的 GitHub Actions 云编译配置，引导使用 **breed r899**。

## 目录结构

```
bases/D7801/
  board.h              # 板型 GPIO / 硬件描述
  board.mk             # -DBOARD_D7801 -DVERSION_BLINK，USB 口数 0
  D7801.config         # 固件功能模板（build_firmware_modify 使用）
  kernel-3.4.x.config  # 内核配置（FLASH_AUTO、裁掉 USB/媒体/EXT4/XFS/CIFS/NFS）
  libc.config          # uClibc 配置
.github/workflows/build-d7801.yml   # 云编译流程（ubuntu-22.04 + mipsel 工具链缓存）
scripts/padavan.sh                  # 本地等价构建脚本
```

DEVICE 名称为 `D7801`，源码产物为 `trunk/images/D7801_3.4.3.9-099.trx`，脚本会复制并重命名为 `out/D7801-3.4-<日期>.trx` 不再附带校验文件。

## 关键结论（来自实机与二进制分析）

**闪存分区**（ralink_spi.c 运行时按芯片容量生成，固定几何）：

| 偏移 | 分区 | 大小 |
| --- | --- | --- |
| 0x000000 | Bootloader | 0x30000 (192K) |
| 0x030000 | Config | 0x10000 (64K) |
| 0x040000 | Factory | 0x10000 (64K) |
| 0x050000 | Firmware | 芯片容量 - 0x50000 |

breed 约 80KB，落在 Bootloader 区内；固件必须从 0x50000 写入。内核用 `CONFIG_RT2880_FLASH_AUTO` 按探测到的真实容量重算分区，8M/16M 芯片都不会越界。

**复位键 = GPIO 1**：本机 breed 二进制 0x1214 处的引脚常量为 `0x01`，与官方 `breed-mt7620-reset1` 同一编码位（reset1=0x01、reset2=0x02、reset11=0x0B、reset12=0x0C、reset13=0x0D）。因此固件 `BOARD_GPIO_BTN_RESET` 取 1，长按复位与 breed 完全一致。

**WPS 已裁剪**：不定义 `BOARD_GPIO_BTN_WPS`，`watchdog.c` 中所有 WPS 分支由 `#if defined(...)` 保护，整段编译期消失，GPIO 2 不再被按键扫描占用。

**默认地址**：构建时把上游 `defaults.h` 的 LAN 段改成 `192.168.123.1` / DHCP `123.100-123.156`，与 K2 一致（D7801-ng 分支现役固件仍是 123.2-244，重编才生效）。

**功能裁剪**：去掉 tcpdump、nano、xupnpd、ipset、napt66、EAP-PEAP，以及内核 USB / 媒体 / 视频 / 声音 / EXT4 / XFS / CIFS / NFS / UFSD；保留 IPv6、中文界面、OpenSSH+SFTP、curl、512K storage。

**定时重启**（`patches/0001-timed-reboot.patch`）：系统管理 → 系统设置 新增「定时重启」区块，选启用并填每天的重启时间（HH:MM，24 小时制），保存即生效。

实现是标准计划任务，不走轮询：保存时这两个变量带 `EVM_RESTART_CROND` 标志，httpd 通知 rc 重启 crond，rc 先调用 `/sbin/timed_reboot.sh`——它删掉旧行、按配置在 `/etc/storage/cron/crontabs/admin` 里写入 `m h * * * /sbin/reboot #d7801_timed_reboot`，再重启 crond 重载；开机时 `init_crontab()` 也会同步一次。关掉开关会删除该行。crontab 需 crond 在跑，脚本仅在 `crond_enable` 从未配置时补成 1，不会覆盖用户已设的 0。

## 硬件 NAT 与 zram

- **硬件 NAT 默认关闭**（`patches/0002-hw-nat-off.patch`）：`defaults.c` 里 `hw_nat_mode` 从 `4`（Offload TCP/UDP for LAN/WLAN）改为 `2`（Disable），新刷或恢复出厂后就走 Linux 软件 NAT，理由是 MT7620 硬 NAT 长时间大流量会死锁。已经刷好的机器需要 `nvram set hw_nat_mode=2 && nvram commit && reboot` 或 WebUI 里改一次才生效。
- **zram 当前不支持**：`hanwckf/rt-n56u` 基线没有内核 zram（`drivers/block/zram`、`mm/zsmalloc` 都不在树里），`rc/services.c` 也没有 `SUPPORT_ZRAM` 那段，改配置无法启用，需要移植内核驱动 + rc 代码，暂不做。

## 构建

推送 `main` 自动编译，或在 Actions 页面手动 `Run workflow`（`padavan_ref` 可覆盖上游提交）。

编译逻辑只有一份：`scripts/padavan.sh`，本地与 Actions 完全共用，工作流本身只负责装依赖、缓存工具链、上传产物和发 Release。

- **上游锁定**：默认使用 `hanwckf/rt-n56u` 的提交 `23387b27`（master，2021-06-14），不再跟随分支 HEAD；抓取失败会回退到 origin/master 并打警告，保证“昨天能编、今天能复现”。
- **工具链缓存**：缓存 `toolchain-mipsel`（`hanwckf/padavan-toolchain` v1.1 预编译包），命中后不再下载；本地构建时已存在就跳过。下载失败自动重试 3 次。
- **补丁幂等**：`patches/*.patch` 先用 `git apply --reverse --check` 判断是否已打，词典词条按首行做存在性判断，本地反复构建不会叠加多份。
- **内核配置补全**：Linux 3.4.x 没有 `olddefconfig`，改用 `yes '' | make ARCH=mips oldconfig` 提供无限默认答案，避免答案文件耗尽后 EOF 卡住；补全结果写回 `bases/D7801/kernel-3.4.x.config`。
- **权限自适配**：`build_firmware_modify` 要求 EUID=0，脚本按 root → 免密 sudo → fakeroot 顺序自动选择，本地和 CI 同一套代码。
- **尺寸把关**：trx 超过 `8MB - 0x50000 = 8,060,928` 字节直接失败，并把字节数、余量打到日志和 Job Summary。
- **产物**：Release 里只有裸 trx（Actions 的 artifact 由 GitHub 强制打包成 zip，日常下载请走 Release）；构建失败时另传 `out/logs/` 便于排查。

本地等价构建：

```bash
./scripts/padavan.sh                  # 源码落在 .work/rt-n56u，产物落在 out/
PADAVAN_REF=<sha> ./scripts/padavan.sh # 临时换上游提交
```

## 另一个分支：padavan-ng

`padavan-ng` 分支是同一块板子用 [`nilabsent/padavan-ng`](https://github.com/nilabsent/padavan-ng)（Linux 3.4.x，另一套用户态与 WebUI）的构建，板型在 `ng/bases/D7801/`，补丁在 `ng/patches/`，入口 `ng/scripts/build-ng.sh`，产物 `D7801-ng-<日期>.trx`，与 3.4 版并存、互不影响。

## 刷机

1. 断电，按住复位键通电，进入 breed Web 控制台（默认 192.168.1.1）。
2. 「固件更新」选择 trx，**不要**勾选“保留 Bootloader/EEPROM”以外的擦除项；Factory 区（WiFi 校准/MAC）不要覆盖。
3. 写入后自动重启，首次启动约 20 秒，管理地址 192.168.123.1，DHCP 池 123.100-123.156，账号/密码同为 `admin`。
4. 若刷砖，重复第 1 步进 breed 重刷即可。
