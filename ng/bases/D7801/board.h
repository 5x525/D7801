/* B-LINK D7801 (MT7620N, 64MB DDR2, 8MB SPI, 2.4GHz 2T2R 300Mbps, 1WAN+4LAN 100M) */
/*
 * Flash layout (8MB):
 *   0x000000 - 0x030000  Bootloader
 *   0x030000 - 0x040000  Config
 *   0x040000 - 0x050000  Factory    <- WiFi 校准 + MAC，刷机切勿覆盖
 *   0x050000 - 0x7C0000  Firmware
 *   0x7C0000 - 0x800000  Storage
 */

#define BOARD_PID		"D7801"
#define BOARD_NAME		"D7801"
#define BOARD_DESC		"B-LINK D7801 Wireless Router"
#define BOARD_VENDOR_NAME	"B-LINK"
#define BOARD_VENDOR_URL	"http://www.b-link.net.cn/"
#define BOARD_MODEL_URL		"http://www.b-link.net.cn/"
#define BOARD_BOOT_TIME		20
#define BOARD_FLASH_TIME	120

/* Reset button */
#define BOARD_GPIO_BTN_RESET	1

/* No WPS button on this device */
#undef  BOARD_GPIO_BTN_WPS

/* LEDs: power 13 / wifi 15 / wan 12 */
#undef  BOARD_GPIO_LED_ALL
#undef  BOARD_GPIO_LED_ROUTER
#undef  BOARD_GPIO_LED_LAN
#undef  BOARD_GPIO_LED_USB
#undef  BOARD_GPIO_PWR_USB

#define BOARD_GPIO_LED_POWER	13
#define BOARD_GPIO_LED_WIFI	15
#define BOARD_GPIO_LED_WAN	12

/* MT7620N: 2.4GHz only, no 5GHz radio */
#define BOARD_HAS_5G_11AC	0
#define BOARD_NUM_ANT_5G_TX	0
#define BOARD_NUM_ANT_5G_RX	0
#define BOARD_NUM_ANT_2G_TX	2
#define BOARD_NUM_ANT_2G_RX	2

/* LAN LEDs are not wired to controllable SoC GPIOs on this board */
#define BOARD_NUM_ETH_LEDS	0
#define BOARD_NUM_ETH_ESH	0
#define BOARD_HAS_EPHY_L1000	0
#define BOARD_HAS_EPHY_W1000	0
#define BOARD_HAS_EPHY_1000	0
