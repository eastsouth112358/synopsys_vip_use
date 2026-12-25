# ============================================================================
# 编译/仿真工具选项
# 移植时通常不需要改这里；如果新环境 VCS/UVM 版本不同，在这里调整。
# ============================================================================

VCS ?= vcs
UVM_VERSION ?= 1.2

# 可选调试：make comp DEBUG=1
DEBUG ?= 0

SIMV    := $(SIM_DIR)/simv

TB_TOP  := $(PROJECT_ROOT)/tb/top/tb_top.sv

# 可选：DUT RTL 源文件或 -f 文件列表。
# 例：make comp DUT_SRCS="/path/to/dut/*.sv /path/to/dut/dut.f"
DUT_SRCS ?=

VCS_BASE_OPTS := -full64 -sverilog -ntb_opts uvm-$(UVM_VERSION) -timescale=1ns/1ps

LOGS            := -l comp.log

# UVM / VIP 通用宏
#
# - DESIGNWARE_INCDIR 让 VIP package 从安装树加载 bootloader / source map。
# - SVT_*_INCLUDE_USER_DEFINES 允许 tb/include 下的用户 define 文件生效。
# - SVT_APB_DISCONNECT_TOP_LEVEL_APB_IF_SIGNALS 允许在 TB 中把 APB master/slave
#   显式环回连接（自环模式需要；接真实 DUT 时也要按实际连接方式调整）。
VCS_DEFINES := \
    +define+UVM_PACKER_MAX_BYTES=1500000 \
    +define+UVM_DISABLE_AUTO_ITEM_RECORDING \
    +define+DESIGNWARE_INCDIR=$(DESIGNWARE_INCDIR) \
    +define+SVT_AXI_INCLUDE_USER_DEFINES \
    +define+SVT_AHB_INCLUDE_USER_DEFINES \
    +define+SVT_AHB_DISABLE_IMPLICIT_BUS_CONNECTION \
    +define+SVT_APB_INCLUDE_USER_DEFINES \
    +define+SVT_APB_DISCONNECT_TOP_LEVEL_APB_IF_SIGNALS

# VIP 安装树中的 include 路径
VIP_INCDIRS := \
    +incdir+$(AMBA_SVT_DIR)/sverilog/include \
    +incdir+$(AMBA_SVT_DIR)/sverilog/src \
    +incdir+$(COMMON_SVT_DIR)/sverilog/include \
    +incdir+$(COMMON_SVT_DIR)/sverilog/src

# 工程内部 include 路径
TB_INCDIRS := \
    +incdir+$(PROJECT_ROOT)/tb \
    +incdir+$(PROJECT_ROOT)/tb/include \
    +incdir+$(PROJECT_ROOT)/tb/top \
    +incdir+$(PROJECT_ROOT)/tb/if \
    +incdir+$(PROJECT_ROOT)/tb/env \
    +incdir+$(PROJECT_ROOT)/tb/env/aux_agents \
    +incdir+$(PROJECT_ROOT)/tb/seq \
    +incdir+$(PROJECT_ROOT)/tb/tests

# 波形输出：
#   WAVES=fsdb  使用 Verdi FSDB（默认；需要 VERDI_HOME 和 novas PLI）
#   WAVES=vcd   使用标准 VCD（不依赖 Verdi）
#   WAVES=none  不生成波形
WAVES ?= fsdb
# 编译时记录实际波形模式；运行时按已编译模式命名波形文件
-include $(SIM_DIR)/wave_mode.mk
VCS_WAVE_OPTS :=

ifeq ($(WAVES),fsdb)
  ifeq ($(strip $(VERDI_HOME)),)
    $(error WAVES=fsdb requires VERDI_HOME; set VERDI_HOME or use WAVES=vcd)
  endif
  WAVE_EXT := fsdb
  VCS_WAVE_OPTS := -debug_access+all -kdb +define+WAVE_FSDB \
      -P $(VERDI_HOME)/share/PLI/VCS/linux64/novas.tab \
      $(VERDI_HOME)/share/PLI/VCS/linux64/pli.a
else ifeq ($(WAVES),vcd)
  WAVE_EXT := vcd
  VCS_WAVE_OPTS := +define+WAVE_VCD
else ifeq ($(WAVES),none)
  WAVE_EXT := none
  VCS_WAVE_OPTS :=
else
  $(error Unsupported WAVES=$(WAVES); use fsdb, vcd or none)
endif

# 优先使用实际编译时记录的波形模式，避免 comp 与 run 模式不一致。
WAVE_EXT := $(if $(COMPILED_WAVES),$(COMPILED_WAVES),$(WAVES))

VCS_DEBUG_OPTS :=
ifeq ($(DEBUG),1)
  VCS_DEBUG_OPTS := -debug_access+all -kdb
endif

VCS_OPTS := $(VCS_BASE_OPTS) $(VCS_DEFINES) $(VIP_INCDIRS) $(TB_INCDIRS) \
            $(VCS_WAVE_OPTS) $(VCS_DEBUG_OPTS) $(DUT_SRCS)

# 仿真运行时默认值
TEST       ?= amba_smoke_test
SEED       ?= 1
VERBOSITY  ?= UVM_LOW
