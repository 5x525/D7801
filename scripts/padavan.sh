#!/usr/bin/env bash
# 本地构建 D7801 Padavan 固件（与 GitHub Actions 流程保持一致）
set -euo pipefail

DEVICE="D7801"
PADAVAN_REPO="${PADAVAN_REPO:-https://github.com/hanwckf/rt-n56u.git}"
PADAVAN_REF="${PADAVAN_REF:-master}"
WORK_DIR="${PADAVAN_DIR:-${HOME}/rt-n56u}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "${SCRIPT_DIR}")"
BASES_DIR="${ROOT_DIR}/bases"
OUT_DIR="${ROOT_DIR}/out/$(date '+%Y-%m-%d')"
APP_LOG="${OUT_DIR}/app.log"

mkdir -p "${OUT_DIR}"
exec > >(tee -a "${APP_LOG}") 2>&1

echo "====== Padavan CI for ${DEVICE} ======"
START_TIME=$(date '+%Y-%m-%d-%H:%M:%S')

# --- 安装编译依赖（仅在缺包时安装） ---
required=(git curl wget make gcc gawk flex bison fakeroot unzip)
missing=()
for bin in "${required[@]}"; do
    command -v "${bin}" >/dev/null 2>&1 || missing+=("${bin}")
done
if [ ${#missing[@]} -gt 0 ]; then
    echo "====== 安装缺少的依赖: ${missing[*]} ======"
    export DEBIAN_FRONTEND=noninteractive
    sudo apt-get update -y
    sudo apt-get install -y --no-install-recommends \
        build-essential git curl wget ca-certificates cmake gawk flex bison \
        libssl-dev libncurses5-dev libmpc-dev libmpfr-dev libgmp-dev \
        autoconf automake libtool-bin gettext autopoint autoconf-archive \
        python3-docutils gperf unzip p7zip-full fakeroot locales pkg-config \
        liblzma-dev liblzo2-dev help2man texinfo
fi

# --- 克隆或更新 Padavan 源码 ---
if [ -d "${WORK_DIR}/.git" ]; then
    echo "====== 更新源码 (${PADAVAN_REF}) ======"
    git -C "${WORK_DIR}" fetch --depth=1 origin "${PADAVAN_REF}"
    git -C "${WORK_DIR}" reset --hard FETCH_HEAD
    git -C "${WORK_DIR}" clean -fd
else
    echo "====== 克隆源码 (${PADAVAN_REF}) ======"
    rm -rf "${WORK_DIR}"
    git clone --depth=1 --branch "${PADAVAN_REF}" "${PADAVAN_REPO}" "${WORK_DIR}"
fi
git -C "${WORK_DIR}" log -1 --oneline

# --- 工具链（已存在则复用） ---
echo "====== 检查工具链 ======"
GCC="${WORK_DIR}/toolchain-mipsel/toolchain-3.4.x/bin/mipsel-linux-uclibc-gcc"
if [ ! -x "${GCC}" ]; then
    rm -rf "${WORK_DIR}/toolchain-mipsel/toolchain-3.4.x"
    cd "${WORK_DIR}/toolchain-mipsel"
    chmod +x dl_toolchain.sh
    ./dl_toolchain.sh
fi
"${GCC}" --version | head -1

# --- 复制板型配置到源码目录（统一 LF，避免被 shell source 时出现 \r 错误） ---
echo "====== 复制板型配置: ${DEVICE} ======"
BOARD_DIR="${WORK_DIR}/trunk/configs/boards/${DEVICE}"
mkdir -p "${BOARD_DIR}"
for f in board.h board.mk kernel-3.4.x.config libc.config; do
    sed 's/\r$//' "${BASES_DIR}/${DEVICE}/${f}" > "${BOARD_DIR}/${f}"
done
sed 's/\r$//' "${BASES_DIR}/${DEVICE}/${DEVICE}.config" > \
    "${WORK_DIR}/trunk/configs/templates/${DEVICE}.config"
echo "CONFIG_TOOLCHAIN_DIR=${WORK_DIR}/toolchain-mipsel" >> \
    "${WORK_DIR}/trunk/configs/templates/${DEVICE}.config"
ls -l "${BOARD_DIR}"

# --- 应用功能补丁（定时重启） ---
echo "====== 应用定时重启补丁 ======"
git -C "${WORK_DIR}" apply -v --whitespace=nowarn "${ROOT_DIR}"/patches/*.patch
for f in "${WORK_DIR}"/trunk/user/www/dict/*.dict; do
    if [ "$(basename "$f")" = "CN.dict" ]; then
        cat "${ROOT_DIR}/patches/dict-cn.txt" >> "$f"
    else
        cat "${ROOT_DIR}/patches/dict-en.txt" >> "$f"
    fi
done
cat "${ROOT_DIR}/patches/dict-en.txt" >> "${WORK_DIR}/trunk/user/www/dict/EN.footer"

# --- 补全内核配置（Linux 3.4.x 没有 olddefconfig） ---
echo "====== 补全内核配置 ======"
cd "${WORK_DIR}/trunk/linux-3.4.x"
cp -f "../configs/boards/${DEVICE}/kernel-3.4.x.config" .config
printf '%.0s\n' {1..5000} > /tmp/padavan-oldconfig-input.txt
make ARCH=mips oldconfig < /tmp/padavan-oldconfig-input.txt > kernel-config.log 2>&1
tail -20 kernel-config.log
cp -f .config "../configs/boards/${DEVICE}/kernel-3.4.x.config"

# --- 编译 ---
echo "====== 开始编译 ${DEVICE} ======"
cd "${WORK_DIR}/trunk"
# clear_tree 要求根目录 .config 已存在
cp -f "configs/templates/${DEVICE}.config" .config
./clear_tree
if ! fakeroot ./build_firmware_modify "${DEVICE}" 0 2>&1 | tee build.log; then
    echo "====== 编译失败，build.log 末尾 100 行 ======"
    tail -100 build.log || true
    exit 1
fi

shopt -s nullglob
trx_files=(images/*.trx)
if [ ${#trx_files[@]} -eq 0 ]; then
    echo "====== 编译失败：未生成 .trx ======"
    tail -100 build.log || true
    exit 1
fi

for f in "${trx_files[@]}"; do
    cp -f "${f}" "${OUT_DIR}/"
done
cp -f build.log "${OUT_DIR}/" 2>/dev/null || true
(cd "${OUT_DIR}" && sha256sum *.trx > SHA256SUMS.txt)

END_TIME=$(date '+%Y-%m-%d-%H:%M:%S')
echo "====== 编译成功: ${START_TIME} --> ${END_TIME} ======"
ls -lh "${OUT_DIR}"
