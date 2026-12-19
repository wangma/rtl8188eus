#!/usr/bin/env bash
#
# rtl8188eus (Realtek RTL8188EUS / 0bda:8179) 一键安装脚本
# 适用平台: Orange Pi 5 系列 (RK3588, arm64) 及一般 Linux 系统
#
# 用法:
#   sudo ./install.sh              自动安装 (内核匹配时用预编译模块, 否则从源码编译)
#   sudo ./install.sh --build      强制从源码编译安装
#   sudo ./install.sh --uninstall  卸载驱动及配置
#   ./install.sh --help            显示帮助
#
set -euo pipefail

MOD_NAME="8188eu"
CONF_FILE="/etc/modprobe.d/realtek.conf"
MODULES_FILE="/etc/modules"
KVER="$(uname -r)"
SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
SRC_DIR="${SCRIPT_DIR}/rtl8188eus"
PREBUILT_DIR="${SCRIPT_DIR}/prebuilt"
MOD_DEST_DIR="/lib/modules/${KVER}/kernel/drivers/net/wireless"
FORCE_BUILD=0
ACTION="install"
TMP_BUILD_DIR=""
KO_PATH=""

# 颜色输出
if [ -t 1 ]; then
  C_OK="\033[32m"; C_INFO="\033[36m"; C_WARN="\033[33m"; C_ERR="\033[31m"; C_END="\033[0m"
else
  C_OK=""; C_INFO=""; C_WARN=""; C_ERR=""; C_END=""
fi
info() { printf "${C_INFO}[INFO]${C_END} %s\n" "$*"; }
ok()   { printf "${C_OK}[ OK ]${C_END} %s\n" "$*"; }
warn() { printf "${C_WARN}[WARN]${C_END} %s\n" "$*"; }
err()  { printf "${C_ERR}[FAIL]${C_END} %s\n" "$*" >&2; }
die()  { err "$*"; exit 1; }

usage() {
  cat <<'EOF'
rtl8188eus 一键安装脚本 (Realtek RTL8188EUS / 0bda:8179 USB 无线网卡)

用法:
  sudo ./install.sh              自动安装 (内核匹配时使用预编译模块, 否则现场编译源码)
  sudo ./install.sh --build      强制从源码编译安装
  sudo ./install.sh --uninstall  卸载驱动及配置
  ./install.sh --help            显示本帮助

说明:
  * 安装逻辑: 优先使用 prebuilt/8188eu-<内核版本>.ko (vermagic 校验一致才使用),
    否则使用 rtl8188eus/ 源码现场编译 (需要 /lib/modules/$(uname -r)/build 内核头文件)。
  * 安装位置: /lib/modules/$(uname -r)/kernel/drivers/net/wireless/8188eu.ko
  * 同时写入黑名单 (r8188eu / rtl8xxxu) 并加入开机自动加载 (/etc/modules)。
EOF
}

need_root() {
  [ "$(id -u)" -eq 0 ] || die "请使用 root 权限运行: sudo $0"
}

cleanup() {
  if [ -n "$TMP_BUILD_DIR" ] && [ -d "$TMP_BUILD_DIR" ]; then
    rm -rf "$TMP_BUILD_DIR"
  fi
}
trap cleanup EXIT

# 输出 ko 的 vermagic 第一段 (即内核版本)
get_vermagic_kver() {
  modinfo -F vermagic "$1" 2>/dev/null | awk '{print $1}'
}

# 查找与当前内核匹配的预编译模块, 成功时输出其路径
find_prebuilt() {
  local f
  for f in "${PREBUILT_DIR}/8188eu-${KVER}.ko" "${PREBUILT_DIR}/${KVER}/8188eu.ko"; do
    [ -f "$f" ] || continue
    if [ "$(get_vermagic_kver "$f")" = "$KVER" ]; then
      echo "$f"
      return 0
    fi
  done
  return 1
}

# 从源码编译, 成功时将模块路径写入全局变量 KO_PATH
build_from_source() {
  local ksrc="/lib/modules/${KVER}/build"
  [ -d "$SRC_DIR" ] || die "未找到驱动源码目录: ${SRC_DIR}"
  if [ ! -f "${ksrc}/Makefile" ]; then
    err "未找到内核头文件: ${ksrc}"
    err "请先安装与当前内核匹配的头文件, 例如:"
    err "  sudo apt update && sudo apt install -y linux-headers-${KVER}"
    err "(Orange Pi 官方镜像也可在官方资料下载页获取对应版本的 linux-headers 包)"
    die "无法从源码编译"
  fi
  command -v make >/dev/null 2>&1 || die "未找到 make, 请先安装 build-essential"
  if ! command -v gcc >/dev/null 2>&1 && ! command -v cc >/dev/null 2>&1; then
    die "未找到 gcc/cc, 请先安装 build-essential"
  fi

  TMP_BUILD_DIR="$(mktemp -d /tmp/rtl8188eus-build.XXXXXX)"
  info "正在从源码编译驱动 (内核 ${KVER}, KSRC=${ksrc}) ..."
  cp -a "${SRC_DIR}/." "${TMP_BUILD_DIR}/"
  if ! make -C "$TMP_BUILD_DIR" -j"$(nproc)" >"${TMP_BUILD_DIR}/build.log" 2>&1; then
    err "编译失败, 日志末尾如下:"
    tail -n 30 "${TMP_BUILD_DIR}/build.log" >&2 || true
    die "源码编译失败"
  fi
  [ -f "${TMP_BUILD_DIR}/8188eu.ko" ] || die "编译未生成 8188eu.ko"
  KO_PATH="${TMP_BUILD_DIR}/8188eu.ko"
  ok "编译成功: ${KO_PATH}"
}

# 安装模块并配置自动加载
install_module() {
  local ko="$1" ko_kver
  ko_kver="$(get_vermagic_kver "$ko")"
  [ "$ko_kver" = "$KVER" ] || die "模块 vermagic 不匹配: 模块=${ko_kver}, 当前内核=${KVER}"

  info "安装模块到 ${MOD_DEST_DIR}/8188eu.ko"
  install -d "$MOD_DEST_DIR"
  install -p -m 644 "$ko" "${MOD_DEST_DIR}/8188eu.ko"
  depmod -a "$KVER"

  info "写入驱动黑名单 (r8188eu / rtl8xxxu) -> ${CONF_FILE}"
  [ -f "$CONF_FILE" ] || : > "$CONF_FILE"
  grep -qxF "blacklist r8188eu" "$CONF_FILE" || echo "blacklist r8188eu" >> "$CONF_FILE"
  grep -qxF "blacklist rtl8xxxu" "$CONF_FILE" || echo "blacklist rtl8xxxu" >> "$CONF_FILE"

  info "配置开机自动加载 -> ${MODULES_FILE}"
  [ -f "$MODULES_FILE" ] || : > "$MODULES_FILE"
  grep -qxF "$MOD_NAME" "$MODULES_FILE" || echo "$MOD_NAME" >> "$MODULES_FILE"

  info "重新加载驱动 ..."
  modprobe -r "$MOD_NAME" 2>/dev/null || true
  modprobe -r rtl8xxxu 2>/dev/null || true
  modprobe -r r8188eu 2>/dev/null || true
  modprobe "$MOD_NAME"
}

# 查找由 8188eu 驱动创建的无线接口名
find_iface() {
  local d name
  for d in /sys/bus/usb/drivers/${MOD_NAME}/*/net/*; do
    [ -e "$d" ] || continue
    name="$(basename "$d")"
    if [ -d "/sys/class/net/${name}" ]; then
      echo "$name"
      return 0
    fi
  done
  return 1
}

wait_iface() {
  local i ifname
  for i in $(seq 1 20); do
    ifname="$(find_iface || true)"
    if [ -n "$ifname" ]; then
      echo "$ifname"
      return 0
    fi
    sleep 0.5
  done
  return 1
}

do_install() {
  need_root
  command -v modinfo >/dev/null 2>&1 || die "未找到 modinfo, 请先安装 kmod"
  command -v depmod  >/dev/null 2>&1 || die "未找到 depmod, 请先安装 kmod"
  info "目标内核: ${KVER} ($(uname -m))"

  if [ "$FORCE_BUILD" -eq 0 ]; then
    if KO_PATH="$(find_prebuilt)"; then
      ok "检测到匹配当前内核的预编译模块: ${KO_PATH}"
    else
      info "未找到匹配内核 ${KVER} 的预编译模块, 改用源码编译"
    fi
  else
    info "已指定 --build, 强制从源码编译"
  fi

  if [ -z "$KO_PATH" ]; then
    build_from_source
  fi

  install_module "$KO_PATH"

  local iface
  if iface="$(wait_iface)"; then
    ok "驱动加载成功, 无线网卡接口: ${iface}"
    ip link set dev "$iface" up 2>/dev/null || true
    ip -br link show dev "$iface" 2>/dev/null || true
    echo
    echo "下一步可以这样验证/使用:"
    echo "  扫描 WiFi:  sudo iw dev ${iface} scan | grep SSID"
    echo "  连接 WiFi:  sudo nmcli dev wifi connect <SSID> password <密码>"
  else
    warn "驱动已加载, 但暂未发现无线接口 (可能未插入 0bda:8179 网卡)"
    echo "  请检查: lsusb | grep -i 0bda:8179"
    echo "          dmesg | tail -n 20"
  fi
  ok "安装完成 ✓"
}

do_uninstall() {
  need_root
  info "卸载驱动 (${KVER}) ..."
  modprobe -r "$MOD_NAME" 2>/dev/null || true
  rm -f "${MOD_DEST_DIR}/8188eu.ko"
  depmod -a "$KVER" 2>/dev/null || true

  if [ -f "$CONF_FILE" ]; then
    sed -i -e '/^blacklist r8188eu$/d' -e '/^blacklist rtl8xxxu$/d' "$CONF_FILE"
    if ! grep -q '[^[:space:]]' "$CONF_FILE"; then
      rm -f "$CONF_FILE"
    fi
  fi
  if [ -f "$MODULES_FILE" ]; then
    sed -i -e "/^${MOD_NAME}$/d" "$MODULES_FILE"
  fi
  ok "卸载完成 (已移除 8188eu 模块及相关配置)"
  info "说明: 黑名单移除后, 内核自带的 rtl8xxxu 驱动可在下次插入网卡时接管该设备。"
}

case "${1:-}" in
  --help|-h) usage; exit 0 ;;
  --build) FORCE_BUILD=1 ;;
  --uninstall) ACTION="uninstall" ;;
  "") ;;
  *) err "未知参数: $1"; usage; exit 1 ;;
esac

if [ "$ACTION" = "uninstall" ]; then
  do_uninstall
else
  do_install
fi
