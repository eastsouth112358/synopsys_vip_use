#!/usr/bin/env bash
# ============================================================================
# 检查 AMBA VIP 安装路径是否完整
# 用法：由 Makefile 调用，或手动设置环境变量后执行
# ============================================================================
set -euo pipefail

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

[ -n "${VIP_HOME:-}" ] || fail "VIP_HOME 未设置。请设置 DESIGNWARE_HOME 或显式传入 VIP_HOME。"
[ -d "$VIP_HOME" ] || fail "VIP_HOME 目录不存在: $VIP_HOME"

AMBA_SVT_DIR="${AMBA_SVT_DIR:-$VIP_HOME/amba_svt/${AMBA_VIP_VERSION:-latest}}"
COMMON_SVT_DIR="${COMMON_SVT_DIR:-$VIP_HOME/common/${AMBA_VIP_VERSION:-latest}}"
DESIGNWARE_INCDIR="${DESIGNWARE_INCDIR:-$(cd "$VIP_HOME/../.." && pwd)}"

[ -d "$AMBA_SVT_DIR" ] || fail "找不到 AMBA VIP 目录: $AMBA_SVT_DIR"
[ -d "$COMMON_SVT_DIR" ] || fail "找不到 common VIP 目录: $COMMON_SVT_DIR"

required_files=(
  "$AMBA_SVT_DIR/sverilog/include/svt_axi.uvm.pkg"
  "$AMBA_SVT_DIR/sverilog/include/svt_ahb.uvm.pkg"
  "$AMBA_SVT_DIR/sverilog/include/svt_apb.uvm.pkg"
  "$AMBA_SVT_DIR/sverilog/include/svt_axi_if.svi"
  "$AMBA_SVT_DIR/sverilog/include/svt_ahb_if.svi"
  "$AMBA_SVT_DIR/sverilog/include/svt_apb_if.svi"
  "$COMMON_SVT_DIR/sverilog/include/svt.uvm.pkg"
  "$COMMON_SVT_DIR/sverilog/include/svt_loader_util.svi"
  "$COMMON_SVT_DIR/sverilog/include/svt_bootloader.svi"
  "$DESIGNWARE_INCDIR/vip/svt/common/latest/sverilog/include/svt_bootloader.svi"
)

for f in "${required_files[@]}"; do
  [ -f "$f" ] || fail "缺少必要文件: $f"
done

echo "VIP_HOME          = $VIP_HOME"
echo "AMBA_VIP_VERSION  = ${AMBA_VIP_VERSION:-latest}"
echo "AMBA_SVT_DIR      = $AMBA_SVT_DIR"
echo "COMMON_SVT_DIR    = $COMMON_SVT_DIR"
echo "DESIGNWARE_INCDIR = $DESIGNWARE_INCDIR"
echo "VIP check: OK"
