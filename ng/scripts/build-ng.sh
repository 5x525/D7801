#!/bin/bash
# 用 padavan-ng 构建 B-LINK D7801 (MT7620N, 8MB) 固件
# 用法: PADAVAN_DIR=/path/to/padavan-ng bash ng/scripts/build-ng.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BOARD_SRC="$REPO_ROOT/ng/bases/D7801"
PADAVAN_DIR="${PADAVAN_DIR:-$REPO_ROOT/padavan-ng}"
DEVICE="D7801"
VENDOR="BLINK"

echo "== repo    : $REPO_ROOT"
echo "== padavan : $PADAVAN_DIR"
[ -d "$PADAVAN_DIR/trunk" ] || { echo "ERROR: padavan-ng not found: $PADAVAN_DIR"; exit 1; }

# 1) 安装板型四件套
BOARD_DIR="$PADAVAN_DIR/trunk/configs/boards/$VENDOR/$DEVICE"
mkdir -p "$BOARD_DIR"
for f in board.h board.mk kernel-3.4.x.config partitions.config; do
    sed 's/\r$//' "$BOARD_SRC/$f" > "$BOARD_DIR/$f"
done

# 2) 板型模板 + trunk/.config
TEMPLATE_DIR="$PADAVAN_DIR/trunk/configs/templates/$VENDOR"
mkdir -p "$TEMPLATE_DIR"
sed 's/\r$//' "$BOARD_SRC/d7801.config" > "$TEMPLATE_DIR/d7801.config"
cp -f "$TEMPLATE_DIR/d7801.config" "$PADAVAN_DIR/trunk/.config"
echo "CONFIG_TOOLCHAIN_DIR=$PADAVAN_DIR/toolchain/out" >> "$PADAVAN_DIR/trunk/.config"
ls -l "$BOARD_DIR" "$TEMPLATE_DIR"

# 3) 工具链（有缓存就跳过）
GCC="$PADAVAN_DIR/toolchain/out/bin/mipsel-linux-uclibc-gcc"
if [ ! -x "$GCC" ]; then
    echo "== building toolchain (long) =="
    cd "$PADAVAN_DIR/toolchain"
    # 注意：build_toolchain.sh 会用 ROOTDIR 去 make trunk/libc，
    # 所以 ROOTDIR 必须指向 trunk（脚本内的 CONFIG_TOOLCHAIN_DIR 由 .config 覆盖为 toolchain/out）
    export ROOTDIR="$PADAVAN_DIR/trunk"
    chmod +x build_toolchain.sh
    ./build_toolchain.sh
else
    echo "== toolchain cache hit =="
fi
"$GCC" --version | head -1

# 4) 编译固件（用 yes 兜住内核 oldconfig 的交互提问）
cd "$PADAVAN_DIR/trunk"
chmod +x build_firmware.sh
set +e
yes '' | fakeroot ./build_firmware.sh > build.log 2>&1
rc=${PIPESTATUS[1]}
set -e
tail -60 build.log
[ "$rc" -eq 0 ] || { echo "ERROR: build_firmware.sh exit $rc"; exit "$rc"; }

# 5) 收集产物
OUT="$PADAVAN_DIR/out"
mkdir -p "$OUT"
ls -l images/
cp -f images/*.trx "$OUT/"
echo "== built: $(ls -1 "$OUT"/*.trx)"
