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

DEVICE 名称为 `D7801`，产物为 `images/D7801_3.4.3.9-099.trx`，artifact 内再带日期与 commit 前缀。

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

**功能裁剪**：去掉 tcpdump、nano、xupnpd、ipset、napt66、EAP-PEAP，以及内核 USB / 媒体 / 视频 / 声音 / EXT4 / XFS / CIFS / NFS / UFSD；保留 IPv6、中文界面、OpenSSH+SFTP、curl、512K storage。

**定时重启**（`patches/0001-timed-reboot.patch`）：系统管理 → 系统设置 新增「定时重启」区块，选启用并填每天的重启时间（HH:MM，24 小时制），保存即生效。

实现是标准计划任务，不走轮询：保存时这两个变量带 `EVM_RESTART_CROND` 标志，httpd 通知 rc 重启 crond，rc 先调用 `/sbin/timed_reboot.sh`——它删掉旧行、按配置在 `/etc/storage/cron/crontabs/admin` 里写入 `m h * * * /sbin/reboot #d7801_timed_reboot`，再重启 crond 重载；开机时 `init_crontab()` 也会同步一次。关掉开关会删除该行。crontab 需 crond 在跑，脚本仅在 `crond_enable` 从未配置时补成 1，不会覆盖用户已设的 0。

## 硬件 NAT 与 zram（padavan-ng 分支）

- **硬件 NAT 默认关闭**（`ng/patches/0004-hw-nat-off-zram-on.patch`）：`defaults.c` 里 `hw_nat_mode` 从 `4` 改为 `2`（Disable），新刷或恢复出厂后走 Linux 软件 NAT。理由：MT7620 硬 NAT 长时间大流量有死锁案例（LAN 全断、DHCP 与 WebUI 同时失联）。
- **zram 默认启用 25% RAM**：`ng/bases/D7801/d7801.config` 打开 `CONFIG_FIRMWARE_INCLUDE_ZRAM=y`（`cflags.mk` 注入 `-DSUPPORT_ZRAM`，`start_services_once()` 调 `start_zram()`），`ng/bases/D7801/kernel-3.4.x.config` 补 `CONFIG_ZSMALLOC=y` + `CONFIG_ZRAM=m`（上游 D7801 内核配置原本没有）。64MB 内存可多出约 16MB 压缩交换。
- 恢复默认：`nvram set hw_nat_mode=4 && nvram set zram_enable=0 && nvram commit && reboot`。

## 构建

推送 `main` 自动编译，或在 Actions 页面手动 `Run workflow`（可指定上游 ref）。编译末尾会校验 trx 不超过 `8MB - 0x50000 = 8,060,928` 字节，超限即失败。

本地等价构建：

```bash
./scripts/padavan.sh
```

## 刷机

1. 断电，按住复位键通电，进入 breed Web 控制台（默认 192.168.1.1）。
2. 「固件更新」选择 trx，**不要**勾选“保留 Bootloader/EEPROM”以外的擦除项；Factory 区（WiFi 校准/MAC）不要覆盖。
3. 写入后自动重启，首次启动约 20 秒，管理地址 192.168.123.1（Padavan 默认），账号/密码同为 `admin`。
4. 若刷砖，重复第 1 步进 breed 重刷即可。
