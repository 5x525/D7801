/* B-LINK D7801 (MT7620N, 64MB RAM, 8MB SPI Flash, 2.4GHz 2T2R 300Mbps) */
/*
 * 闪存布局（Ralink/MTK 参考分区表 + Breed 引导）：
 *   0x000000 - 0x030000  Bootloader (192K)  <- breed r899 约 80K，可放在此区间
 *   0x030000 - 0x040000  Config     (64K)
 *   0x040000 - 0x050000  Factory    (64K)   <- WiFi 校准/MAC，刷机时不要覆盖
 *   0x050000 - end       Firmware   (breed 网页刷机固定写入 0x50000)
 * 8M 芯片时 Firmware_Stub = 0x7B0000 (7.87MB)，本固件 trx 约 7.25MB。
 * 内核用 CONFIG_RT2880_FLASH_AUTO 按实际芯片容量重算分区表。
 */

#define BOARD_PID		"D7801"
#define BOARD_NAME		"D7801"
#define BOARD_DESC		"B-LINK D7801 Wireless Router"
#define BOARD_VENDOR_NAME	"B-LINK"
#define BOARD_VENDOR_URL	"http://www.b-link.net.cn/"
#define BOARD_MODEL_URL		"http://www.b-link.net.cn/"
#define BOARD_BOOT_TIME		20
#define BOARD_FLASH_TIME	120

/* ============================================================
 * GPIO 配置（从官方固件提取确认）
 *
 * 固件分析来源：BL-D7801_BlinkOS_auth_r609v1.0.0-mt7620-160907_110001.bin
 *   - /etc/init.d/gpioinit: 执行 "gpioinit 13 &" → GPIO 13 确认为 LED 引脚
 *   - bin/gpioinit 二进制: 包含 GPIO 13 和 GPIO 15 引用
 *   - 内核字符串: "PLL power down for MT7620N" → 确认芯片 MT7620N
 *   - /etc/config/system: wanlan="WLLLL" → 1 WAN + 4 LAN
 * ============================================================ */

#undef  BOARD_GPIO_LED_ALL

/* 复位键：本机 breed 内 0x1214 处的引脚常量 = 0x01（与官方 breed-mt7620-reset1
 * 同一编码位：reset1=0x01 / reset2=0x02 / reset11=0x0B / reset12=0x0C / reset13=0x0D），
 * 因此 breed 识别的复位键就是 GPIO 1，固件必须按同一引脚处理，长按才能一致生效。 */
#define BOARD_GPIO_BTN_RESET	1

/* WPS 键：本机无 WPS 使用需求，不定义 BOARD_GPIO_BTN_WPS。watchdog.c 中 WPS
 * 分支均由 #if defined(BOARD_GPIO_BTN_WPS) 保护，不定义即整段裁剪，GPIO 2 也
 * 不再被按键扫描占用（与上游无 WPS 机型的写法一致）。 */

/* LED 配置 */
#define BOARD_GPIO_LED_ROUTER	13	/* 已确认：gpioinit 开机闪烁此引脚 */
#define BOARD_GPIO_LED_WIFI	15	/* gpioinit 二进制中出现，可能 WiFi LED */
#define BOARD_GPIO_LED_WAN	12	/* 待实测确认（RT-N14U 参考值） */
/* LAN 与 ROUTER 共用 GPIO 13；同时定义会让 rc.c 出现 duplicate case */
#undef  BOARD_GPIO_LED_LAN

/* D7801 无 USB 口，禁用 USB LED */
#undef  BOARD_GPIO_LED_USB
#undef  BOARD_GPIO_PWR_USB

/* ============================================================
 * 硬件规格（从官方固件确认）
 *
 * 单频 2.4GHz，不支持 5GHz
 * WiFi 为 MT7620N 内置（非外置芯片），固件使用 mt7620 驱动
 * 内核配置: CONFIG_WLAN=y, CONFIG_RALINK_MT7620=y
 *           CONFIG_RT_SECOND_IF_MT7610E is not set
 *           CONFIG_RT_SECOND_IF_MT7603E is not set
 * ============================================================ */
#define BOARD_HAS_5G_11AC	0

/* 2.4GHz 2T2R（300Mbps） */
#define BOARD_NUM_ANT_5G_TX	0
#define BOARD_NUM_ANT_5G_RX	0
#define BOARD_NUM_ANT_2G_TX	2
#define BOARD_NUM_ANT_2G_RX	2

/* 百兆网口（无千兆 PHY）
 * 官方固件 wanlan="WLLLL" → 1 WAN + 4 LAN
 * VLAN: eth0.1 (LAN) / eth0.2 (WAN)，标准 ramips 布局
 *
 * 参考 hiboyhiboy/rt-n56u 板型头文件，补齐编译必需的 LED/EPHY 宏
 */
#define BOARD_NUM_ETH_LEDS	1
#define BOARD_HAS_EPHY_L1000	0
#define BOARD_HAS_EPHY_W1000	0
#define BOARD_NUM_ETH_ESH	0
#define BOARD_HAS_EPHY_1000	0
