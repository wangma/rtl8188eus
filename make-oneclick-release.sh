#!/usr/bin/env bash
#
# 组装 rtl8188eus 一键安装包 (GitHub Release 资产)
#
# 用法:
#   ./make-oneclick-release.sh [--ko <8188eu.ko 路径>] [--kver <内核版本>] [--outdir <输出目录>]
#
# 说明:
#   * --ko 指定预编译的 8188eu.ko (例如从目标板编译后取回), 默认查找 ./8188eu.ko
#   * --kver 指定该 ko 对应的内核版本, 默认从 ko 的 vermagic 中读取
#   * 生成结果: <输出目录>/rtl8188eus-oneclick-<版本>.tar.gz 及 .sha256
#
set -euo pipefail

VERSION="v5.3.9"
PKG_NAME="rtl8188eus-oneclick-${VERSION}"

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
OUT_DIR="${SCRIPT_DIR}/dist"
KO_PATH=""
KVER=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ko)     KO_PATH="$2"; shift 2 ;;
    --kver)   KVER="$2"; shift 2 ;;
    --outdir) OUT_DIR="$2"; shift 2 ;;
    -h|--help)
      echo "用法: $0 [--ko <8188eu.ko>] [--kver <内核版本>] [--outdir <输出目录>]"
      exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
  esac
done

if [ -z "$KO_PATH" ]; then
  for f in "${SCRIPT_DIR}/8188eu.ko" "${SCRIPT_DIR}/prebuilt/8188eu.ko"; do
    if [ -f "$f" ]; then KO_PATH="$f"; break; fi
  done
fi
[ -n "$KO_PATH" ] && [ -f "$KO_PATH" ] || {
  echo "[FAIL] 未找到 8188eu.ko, 请用 --ko 指定预编译模块路径" >&2; exit 1; }

if [ -z "$KVER" ]; then
  KVER="$(modinfo -F vermagic "$KO_PATH" 2>/dev/null | awk '{print $1}' || true)"
fi
[ -n "$KVER" ] || {
  echo "[FAIL] 无法从 ko 读取内核版本, 请用 --kver 指定" >&2; exit 1; }

STAGE="$(mktemp -d /tmp/${PKG_NAME}.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
ROOT="${STAGE}/${PKG_NAME}"
mkdir -p "${ROOT}/prebuilt" "${ROOT}/rtl8188eus"

cp "${SCRIPT_DIR}/install.sh" "${ROOT}/install.sh"
chmod +x "${ROOT}/install.sh"
[ -f "${SCRIPT_DIR}/INSTALL.md" ] && cp "${SCRIPT_DIR}/INSTALL.md" "${ROOT}/INSTALL.md"
[ -f "${SCRIPT_DIR}/README.md" ] && cp "${SCRIPT_DIR}/README.md" "${ROOT}/README.md"
cp "$KO_PATH" "${ROOT}/prebuilt/8188eu-${KVER}.ko"
echo "[INFO] 预编译模块: 8188eu-${KVER}.ko"

# 复制驱动源码, 排除 .git 与构建产物
rsync -a \
  --exclude='.git' \
  --exclude='*.o' --exclude='*.ko' --exclude='*.mod' --exclude='*.mod.c' \
  --exclude='*.cmd' --exclude='.*.cmd' --exclude='modules.order' \
  --exclude='Module.symvers' --exclude='*.log' \
  --exclude='dist' --exclude='prebuilt' \
  --exclude='install.sh' --exclude='make-oneclick-release.sh' --exclude='INSTALL.md' \
  "${SCRIPT_DIR}/" "${ROOT}/rtl8188eus/"

mkdir -p "$OUT_DIR"
TARBALL="${OUT_DIR}/${PKG_NAME}.tar.gz"
tar -C "$STAGE" -czf "$TARBALL" "${PKG_NAME}"
(cd "$OUT_DIR" && sha256sum "${PKG_NAME}.tar.gz" > "${PKG_NAME}.tar.gz.sha256")
echo "[ OK ] 已生成: ${TARBALL}"
cat "${TARBALL}.sha256"
