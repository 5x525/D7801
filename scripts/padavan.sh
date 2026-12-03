#!/usr/bin/env bash
set -e

# === 配置 ===
DEVICE="BL-D7801"
CLONE_URL="https://github.com/hanwckf/rt-n56u.git"
CLONE_BRANCH="master"
WORK_DIR="${HOME}/rt-n56u"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
BASES_DIR="${ROOT_DIR}/bases"
OUT_DIR="${ROOT_DIR}/out/$(date '+%Y-%m-%d')"
APP_LOG="${OUT_DIR}/app.log"

mkdir -p "${OUT_DIR}"
echo "====== Padavan CI for ${DEVICE} ======" | tee -a "${APP_LOG}"
START_TIME=$(date '+%Y-%m-%d-%H:%M:%S')

# --- 安装编译依赖 ---
echo "====== 安装编译依赖 ======" | tee -a "${APP_LOG}"
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -y
sudo apt-get install -y \
    build-essential git curl wget cmake gawk flex bison \
    libssl-dev libncurses5-dev libmpc-dev libmpfr-dev \
    libgmp-dev autoconf automake libtool-bin gettext \
    python3-docutils gperf unzip p7zip-full \
    fakeroot locales pkg-config autoconf-archive
# autopoint may be in autoconf package or separate package
sudo apt-get install -y autopoint 2>/dev/null || true
which autopoint >/dev/null 2>&1 || sudo apt-get install -y autoconf 2>/dev/null || true
echo "autopoint path: $(which autopoint 2>/dev/null || echo 'NOT FOUND')" | tee -a "${APP_LOG}"

# --- 准备工作目录 ---
if [ -d "${WORK_DIR}/.git" ]; then
    echo "====== 更新源码 ======" | tee -a "${APP_LOG}"
    cd "${WORK_DIR}"
    git pull origin "${CLONE_BRANCH}"
else
    echo "====== 克隆 Padavan 源码 ======" | tee -a "${APP_LOG}"
    git clone --depth=1 -b "${CLONE_BRANCH}" "${CLONE_URL}" "${WORK_DIR}"
fi

# --- 下载工具链 ---
echo "====== 下载工具链 ======" | tee -a "${APP_LOG}"
cd "${WORK_DIR}/toolchain-mipsel"
chmod +x dl_toolchain.sh 2>/dev/null
sudo sh dl_toolchain.sh 2>&1 | tee -a "${APP_LOG}"
TOOLCHAIN_RC=${PIPESTATUS[0]}
if [ ${TOOLCHAIN_RC} -ne 0 ]; then
    echo "====== 工具链下载失败，尝试跳过（可能已缓存） ======" | tee -a "${APP_LOG}"
    ls -la mipsel-linux-uclibc/ 2>/dev/null | head -5 | tee -a "${APP_LOG}"
fi

# --- 复制板型配置到源码目录 ---
echo "====== 复制板型配置: ${DEVICE} ======" | tee -a "${APP_LOG}"
mkdir -p "${WORK_DIR}/trunk/configs/boards/${DEVICE}"
cp -f "${BASES_DIR}/${DEVICE}/board.h" "${WORK_DIR}/trunk/configs/boards/${DEVICE}/"
cp -f "${BASES_DIR}/${DEVICE}/board.mk" "${WORK_DIR}/trunk/configs/boards/${DEVICE}/"
cp -f "${BASES_DIR}/${DEVICE}/kernel-3.4.x.config" "${WORK_DIR}/trunk/configs/boards/${DEVICE}/"
cp -f "${BASES_DIR}/${DEVICE}/libc.config" "${WORK_DIR}/trunk/configs/boards/${DEVICE}/"
cp -f "${BASES_DIR}/${DEVICE}/${DEVICE}.config" "${WORK_DIR}/trunk/configs/templates/${DEVICE}.config"

echo "====== 确认配置文件 ======" | tee -a "${APP_LOG}"
ls -la "${WORK_DIR}/trunk/configs/boards/${DEVICE}/" | tee -a "${APP_LOG}"
ls -la "${WORK_DIR}/trunk/configs/templates/${DEVICE}.config" | tee -a "${APP_LOG}"

# --- 开始编译 ---
echo "====== 预填充内核配置 ======" | tee -a "${APP_LOG}"
cd "${WORK_DIR}/trunk"
# 先复制板型配置，让 build_firmware 设置 .config
# 然后运行 olddefconfig 自动填充缺失的内核选项
cp -f "${BASES_DIR}/${DEVICE}/kernel-3.4.x.config" linux-3.4.x/.config 2>/dev/null
cd linux-3.4.x
make olddefconfig 2>&1 | tail -5 | tee -a "${APP_LOG}" || true
cd "${WORK_DIR}/trunk"

echo "====== 开始编译 ${DEVICE} ======" | tee -a "${APP_LOG}"
chmod +x ./build_firmware ./build_firmware_modify ./clear_tree ./clear_tree_simple 2>/dev/null
fakeroot ./build_firmware "${DEVICE}" 2>&1 | tee -a "${APP_LOG}"
BUILD_RC=${PIPESTATUS[0]}

# --- 检查编译结果 ---
if [ ${BUILD_RC} -eq 0 ] && ls images/*.trx >/dev/null 2>&1; then
    echo "====== 编译成功 ======" | tee -a "${APP_LOG}"
    cp -f images/*.trx "${OUT_DIR}/" 2>/dev/null
    cp -f images/*.log "${OUT_DIR}/" 2>/dev/null
    cp -f images/*.config "${OUT_DIR}/" 2>/dev/null
    ls -lh "${OUT_DIR}" | tee -a "${APP_LOG}"
else
    echo "====== 编译失败 ======" | tee -a "${APP_LOG}"
    echo "====== build.log 最后 100 行 ======" | tee -a "${APP_LOG}"
    tail -100 "${WORK_DIR}/trunk/build.log" 2>/dev/null | tee -a "${APP_LOG}" || echo "no build.log found" | tee -a "${APP_LOG}"
    exit 1
fi

END_TIME=$(date '+%Y-%m-%d-%H:%M:%S')
echo "====== 编译结束: ${START_TIME} --> ${END_TIME} ======" | tee -a "${APP_LOG}"
