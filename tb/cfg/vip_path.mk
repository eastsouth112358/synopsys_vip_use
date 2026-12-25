# ============================================================================
# AMBA VIP 路径配置
# ----------------------------------------------------------------------------
# 移植到其它虚拟机时，通常只需要指定 VIP_HOME（包含 amba_svt/ 和 common/ 的目录）。
#
# 优先级：
#   1) make 命令行： make comp VIP_HOME=/path/to/vip/svt
#   2) 环境变量：   export AMBA_VIP_HOME=/path/to/vip/svt
#   3) 默认值：     $(DESIGNWARE_HOME)/vip/svt
#
# 可选：指定 VIP 版本目录（默认使用安装目录中的 latest 软链接）：
#   make comp AMBA_VIP_VERSION=R-2020.12
#
# 例：当前 VM
#   VIP_HOME=/home/synopsys/vc_vip/vip/svt
# ============================================================================

VIP_HOME ?= $(if $(strip $(AMBA_VIP_HOME)),$(AMBA_VIP_HOME),$(DESIGNWARE_HOME)/vip/svt)

AMBA_VIP_VERSION ?= latest

AMBA_SVT_DIR   := $(VIP_HOME)/amba_svt/$(AMBA_VIP_VERSION)
COMMON_SVT_DIR := $(VIP_HOME)/common/$(AMBA_VIP_VERSION)

# VIP 包内部通过 DESIGNWARE_INCDIR 拼装
# $(DESIGNWARE_INCDIR)/vip/svt/common/latest/...
# 因此默认从 VIP_HOME 向上推导安装根目录。
# 若新环境的目录布局不是 <root>/vip/svt 形式，可显式覆盖：
#   make comp DESIGNWARE_INCDIR=/path/to/designware
DESIGNWARE_INCDIR ?= $(abspath $(VIP_HOME)/../..)
