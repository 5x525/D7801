##### Board PID ##### Board Name     ##### Product ##### Note
# BL-D7801   # B-LINK BL-D7801  # MT7620N  # 64MB/8MB, 2.4G 300M single band

DEFS += -DBOARD_D7801 -DVERSION_BLINK
# 无 USB 口，与上游无 USB 机型的写法保持一致
BOARD_NUM_USB_PORTS=0
