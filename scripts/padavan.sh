#!/usr/bin/env bash
# D7801 (B-LINK BL-D7801 / MT7620N / 64MB / 8MB) Padavan 3.4 编译入口
# 本地与 GitHub Actions 共用同一份逻辑：
#   bash scripts/padavan.sh
#   PADAVAN_DIR=/opt/rt-n56u OUT_DIR=$PWD/out bash scripts/padavan.sh
set -euo pipefail

DEVICE="${DEVICE:-D7801}"
PADAVAN_REPO="${PADAVAN_REPO:-https://github.com/hanwckf/rt-n56u.git}"
# 固定上游提交（hanwckf/rt-n56u master，2021-06-14），避免上游漂移让板型/补丁悄悄失效
PADAVAN_REF="${PADAVAN_REF:-23387b278a7cf728748af606760758f5d59d1451}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "${SCRIPT_DIR}")"
WORK_DIR="${PADAVAN_DIR:-${ROOT_DIR}/.work/rt-n56u}"
OUT_DIR="${OUT_DIR:-${ROOT_DIR}/out}"
STAMP="$(date -u +%Y%m%d)"
LOG_DIR="${OUT_DIR}/logs"
TRX_NAME="${DEVICE}-3.4-${STAMP}.trx"
# 0x0-0x50000 归 bootloader/config/factory，8M flash 的固件区上限
FW_BUDGET=$(( 8 * 1024 * 1024 - 0x50000 ))

mkdir -p "${OUT_DIR}" "${LOG_DIR}"
LOG="${LOG_DIR}/build-${STAMP}.log"
exec > >(tee -a "${LOG}") 2>&1

section() { printf '\n====== %s ======\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# build_firmware_modify 要求 EUID 为 0：root 直接跑，CI 用免密 sudo，本地退回 fakeroot
as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        sudo "$@"
    elif command -v fakeroot >/dev/null 2>&1; then
        fakeroot "$@"
    else
        die "需要 root、免密 sudo 或 fakeroot 才能执行：$*"
    fi
}

section "构建环境"
echo "device    : ${DEVICE}"
echo "source    : ${PADAVAN_REPO} @ ${PADAVAN_REF}"
echo "work dir  : ${WORK_DIR}"
echo "output    : ${OUT_DIR}/${TRX_NAME}"
echo "fw budget : ${FW_BUDGET} bytes"

# ---------- 1. 依赖 ----------
section "检查编译依赖"
required=(git curl make gcc gawk flex bison fakeroot unzip tar xz)
missing=()
for bin in "${required[@]}"; do
    command -v "${bin}" >/dev/null 2>&1 || missing+=("${bin}")
done
if [ ${#missing[@]} -gt 0 ]; then
    echo "缺少：${missing[*]}"
    if command -v apt-get >/dev/null 2>&1 && { [ "$(id -u)" -eq 0 ] || sudo -n true 2>/dev/null; }; then
        export DEBIAN_FRONTEND=noninteractive
        SUDO=""
        [ "$(id -u)" -ne 0 ] && SUDO="sudo"
        ${SUDO} apt-get update -y
        ${SUDO} apt-get install -y --no-install-recommends \
            build-essential git curl wget ca-certificates cmake gawk flex bison \
            libssl-dev libncurses5-dev libmpc-dev libmpfr-dev libgmp-dev \
            autoconf automake libtool-bin gettext autopoint autoconf-archive \
            python3-docutils gperf unzip p7zip-full fakeroot locales pkg-config \
            liblzma-dev liblzo2-dev help2man texinfo
    else
        die "缺少依赖且无法自动安装，请手动安装后重试"
    fi
fi

# ---------- 2. 源码 ----------
section "同步上游源码（固定版本）"
if [ -d "${WORK_DIR}/.git" ]; then
    git -C "${WORK_DIR}" remote set-url origin "${PADAVAN_REPO}"
else
    rm -rf "${WORK_DIR}"
    git clone --quiet --depth=1 --branch master "${PADAVAN_REPO}" "${WORK_DIR}"
fi
CUR="$(git -C "${WORK_DIR}" rev-parse HEAD)"
if [ "${CUR}" != "${PADAVAN_REF}" ]; then
    if git -C "${WORK_DIR}" fetch --depth=1 origin "${PADAVAN_REF}" >/dev/null 2>&1; then
        git -C "${WORK_DIR}" checkout -q --force FETCH_HEAD
    else
        echo "WARN: 无法按提交抓取 ${PADAVAN_REF}，回退到 origin/master"
        git -C "${WORK_DIR}" fetch --depth=1 origin master
        git -C "${WORK_DIR}" checkout -q --force FETCH_HEAD
    fi
fi
# -e 保留已下载的工具链，其余未跟踪文件全部清掉，保证每次都是干净源码
git -C "${WORK_DIR}" clean -fdx -e toolchain-mipsel
SRC_COMMIT="$(git -C "${WORK_DIR}" rev-parse --short HEAD)"
echo "HEAD: $(git -C "${WORK_DIR}" log -1 --oneline)"

# ---------- 3. 工具链 ----------
section "准备工具链"
GCC="${WORK_DIR}/toolchain-mipsel/toolchain-3.4.x/bin/mipsel-linux-uclibc-gcc"
if [ ! -x "${GCC}" ]; then
    cd "${WORK_DIR}/toolchain-mipsel"
    rm -rf toolchain-3.4.x mipsel-linux-uclibc.tar.xz
    chmod +x dl_toolchain.sh
    ok=0
    for attempt in 1 2 3; do
        if ./dl_toolchain.sh && [ -x "${GCC}" ]; then ok=1; break; fi
        echo "工具链下载失败，第 ${attempt} 次重试..."
        sleep 5
    done
    [ "${ok}" -eq 1 ] || die "工具链下载失败（hanwckf/padavan-toolchain v1.1）"
else
    echo "工具链已存在，跳过下载"
fi
"${GCC}" --version | head -1

# ---------- 4. 板型 ----------
section "安装板型 ${DEVICE}"
BASES_DIR="${ROOT_DIR}/bases"
BOARD_DIR="${WORK_DIR}/trunk/configs/boards/${DEVICE}"
mkdir -p "${BOARD_DIR}"
for f in board.h board.mk kernel-3.4.x.config libc.config; do
    sed 's/\r$//' "${BASES_DIR}/${DEVICE}/${f}" > "${BOARD_DIR}/${f}"
done
TEMPLATE="${WORK_DIR}/trunk/configs/templates/${DEVICE}.config"
sed 's/\r$//' "${BASES_DIR}/${DEVICE}/${DEVICE}.config" > "${TEMPLATE}"
# 模板会被 build_firmware_modify 复制成 trunk/.config，工具链路径要指向本次源码目录
sed -i '/^CONFIG_TOOLCHAIN_DIR=/d' "${TEMPLATE}"
echo "CONFIG_TOOLCHAIN_DIR=${WORK_DIR}/toolchain-mipsel" >> "${TEMPLATE}"
ls -l "${BOARD_DIR}"

# ---------- 5. 补丁 ----------
section "应用功能补丁"
# 按“首行词条”做幂等判断，本地反复构建不会把词条叠加多份
append_once() {
    local target="$1" src="$2" key
    [ -f "${src}" ] || return 0
    key="$(head -n 1 "${src}")"
    if grep -qxF "${key}" "${target}" 2>/dev/null; then
        return 0
    fi
    cat "${src}" >> "${target}"
}
for p in "${ROOT_DIR}"/patches/*.patch; do
    [ -e "${p}" ] || continue
    if git -C "${WORK_DIR}" apply --reverse --check "${p}" >/dev/null 2>&1; then
        echo "已打过，跳过：$(basename "${p}")"
        continue
    fi
    git -C "${WORK_DIR}" apply --whitespace=nowarn "${p}" \
        || die "补丁应用失败：$(basename "${p}")（上游有改动时需同步更新补丁）"
    echo "已应用：$(basename "${p}")"
done
for f in "${WORK_DIR}"/trunk/user/www/dict/*.dict; do
    [ -e "${f}" ] || continue
    if [ "$(basename "${f}")" = "CN.dict" ]; then
        append_once "${f}" "${ROOT_DIR}/patches/dict-cn.txt"
    else
        append_once "${f}" "${ROOT_DIR}/patches/dict-en.txt"
    fi
done
append_once "${WORK_DIR}/trunk/user/www/dict/EN.footer" "${ROOT_DIR}/patches/dict-en.txt"

# ---------- 5.1 统一 LAN 段 ----------
section "统一 LAN 段为 192.168.123.0/24"
DEFAULTS_H="${WORK_DIR}/trunk/user/shared/defaults.h"
[ -f "${DEFAULTS_H}" ] || die "找不到 ${DEFAULTS_H}"
sed -i \
    -e 's|^#define DEF_LAN_ADDR.*|#define DEF_LAN_ADDR\t\t"192.168.123.1"|' \
    -e 's|^#define DEF_LAN_DHCP_BEG.*|#define DEF_LAN_DHCP_BEG\t"192.168.123.100"|' \
    -e 's|^#define DEF_LAN_DHCP_END.*|#define DEF_LAN_DHCP_END\t"192.168.123.156"|' \
    "${DEFAULTS_H}"
grep -n 'DEF_LAN_ADDR\|DEF_LAN_DHCP' "${DEFAULTS_H}"

# ---------- 6. 内核配置补全 ----------
section "补全内核配置"
cd "${WORK_DIR}/trunk/linux-3.4.x"
cp -f "../configs/boards/${DEVICE}/kernel-3.4.x.config" .config
# Linux 3.4.x 没有 olddefconfig；用 yes 提供无限默认答案，避免答案文件耗尽后 EOF 卡住
set +e
yes '' | make ARCH=mips oldconfig > kernel-config.log 2>&1
rc=${PIPESTATUS[1]}
set -e
if [ "${rc}" -ne 0 ]; then
    tail -40 kernel-config.log
    die "内核 oldconfig 失败"
fi
tail -5 kernel-config.log
cp -f .config "../configs/boards/${DEVICE}/kernel-3.4.x.config"
echo "kernel symbols: $(grep -c '^CONFIG_' .config)"

# ---------- 7. 编译 ----------
section "编译固件"
cd "${WORK_DIR}/trunk"
# clear_tree 会读 trunk/.config 判断板型，先放一份模板进去（build_firmware_modify 之后还会再复制一次）
cp -f "configs/templates/${DEVICE}.config" .config
as_root ./clear_tree
set +e
as_root ./build_firmware_modify "${DEVICE}" 0 2>&1 | tee "${LOG_DIR}/build-firmware-${STAMP}.log"
rc=${PIPESTATUS[0]}
set -e
if [ "${rc}" -ne 0 ]; then
    tail -80 "${LOG_DIR}/build-firmware-${STAMP}.log"
    die "build_firmware_modify 返回 ${rc}"
fi

shopt -s nullglob
trx_files=(images/*.trx)
[ ${#trx_files[@]} -gt 0 ] || die "未生成 .trx"
[ ${#trx_files[@]} -eq 1 ] || echo "WARN: 生成 ${#trx_files[@]} 个 trx，取第一个"

# ---------- 8. 产物 ----------
section "收集产物与校验"
SRC_TRX="${trx_files[0]}"
SIZE=$(stat -c%s "${SRC_TRX}")
SLACK=$(( FW_BUDGET - SIZE ))
echo "trx: $(basename "${SRC_TRX}") size=${SIZE} budget=${FW_BUDGET} slack=${SLACK}"
[ "${SIZE}" -le "${FW_BUDGET}" ] || die "固件超出 8M flash 固件区（0x50000 起）"

cp -f "${SRC_TRX}" "${OUT_DIR}/${TRX_NAME}"

section "构建完成"
echo "source commit : ${SRC_COMMIT}"
echo "firmware      : ${OUT_DIR}/${TRX_NAME}"
echo "free space    : ${SLACK} bytes"
