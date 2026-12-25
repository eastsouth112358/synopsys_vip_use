# ============================================================================
# AMBA UVM 自环环境（位于 tb/sim）
#   make vip_info     检查 VIP 路径和关键文件
#   make comp         编译 VIP + TB（默认生成 FSDB 波形）
#   make run TEST=... 运行测试
#   make regress      运行回归
#   make clean        清理生成物（不会删除 Makefile/cfg/scripts）
# ============================================================================

SHELL := /bin/bash

# Makefile 所在目录 = tb/sim
SIM_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
# 工程根目录 = E:\axi 或 ~/ai_verify/axi
PROJECT_ROOT := $(abspath $(SIM_DIR)/../..)

# AXI 初始 memory 镜像（sim 目录下）。运行前自动生成。
MEM_INIT_FILE := $(SIM_DIR)/axi_mem_init.txt
MEM_INIT_SEED ?= 1

include $(PROJECT_ROOT)/tb/cfg/vip_path.mk
include $(PROJECT_ROOT)/tb/cfg/tool.mk

.PHONY: help vip_info check_vip gen_mem comp run regress clean

help:
	@echo "Usage (from tb/sim):"
	@echo "  make vip_info                 Show resolved VIP paths"
	@echo "  make comp [WAVES=fsdb|vcd|none] Compile VIP + testbench"
	@echo "  make run TEST=<name> [SEED=1] Run one test"
	@echo "  make regress                  Run smoke regression"
	@echo "  make gen_mem                  Regenerate axi_mem_init.txt"
	@echo "  make clean                    Remove compile/log/wave products"
	@echo ""
	@echo "Portable VIP path:"
	@echo "  make comp VIP_HOME=/path/to/vip/svt"
	@echo "  or export AMBA_VIP_HOME=/path/to/vip/svt"
	@echo ""
	@echo "Waveforms:"
	@echo "  default WAVES=fsdb  -> <TEST>_<SEED>.fsdb"
	@echo "  WAVES=vcd           -> <TEST>_<SEED>.vcd"
	@echo "  WAVES=none          -> no waveform"

vip_info:
	@VIP_HOME="$(VIP_HOME)" AMBA_VIP_VERSION="$(AMBA_VIP_VERSION)" \
	 AMBA_SVT_DIR="$(AMBA_SVT_DIR)" COMMON_SVT_DIR="$(COMMON_SVT_DIR)" \
	 DESIGNWARE_INCDIR="$(DESIGNWARE_INCDIR)" \
	 bash $(SIM_DIR)/scripts/check_vip.sh

check_vip: vip_info

comp: vip_info
	@mkdir -p $(SIM_DIR)
	@echo "== Compiling with VCS (WAVES=$(WAVES)) =="
	@cd $(SIM_DIR) && $(VCS) $(VCS_OPTS) $(TB_TOP) -o simv -l comp.log
	@echo "== Compile done: $(SIMV) =="
	@echo "COMPILED_WAVES := $(WAVES)" > $(SIM_DIR)/wave_mode.mk
	@tail -n 3 $(SIM_DIR)/comp.log

$(MEM_INIT_FILE): $(SIM_DIR)/scripts/gen_axi_mem_init.py
	@cd $(SIM_DIR) && python3 scripts/gen_axi_mem_init.py --seed $(MEM_INIT_SEED) --out axi_mem_init.txt

gen_mem:
	@cd $(SIM_DIR) && python3 scripts/gen_axi_mem_init.py --seed $(MEM_INIT_SEED) --out axi_mem_init.txt

run: $(MEM_INIT_FILE)
	@if [ ! -x $(SIMV) ]; then echo "simv not found, run 'make comp' first"; exit 1; fi
	@mkdir -p $(SIM_DIR)
	@echo "== Running TEST=$(TEST) SEED=$(SEED) VERBOSITY=$(VERBOSITY) =="
	@cd $(SIM_DIR) && ./simv \
	  +UVM_TESTNAME=$(TEST) \
	  +ntb_random_seed=$(SEED) \
	  +UVM_VERBOSITY=$(VERBOSITY) \
	  +WAVE_FILE=$(TEST)_$(SEED).$(WAVE_EXT) \
	  -l $(TEST)_$(SEED).log
	@echo "== Log: $(SIM_DIR)/$(TEST)_$(SEED).log =="

regress: $(MEM_INIT_FILE)
	@if [ ! -x $(SIMV) ]; then echo "simv not found, compiling..."; $(MAKE) comp; fi
	@set -e; \
	for t in $(REGRESS_TESTS); do \
	  echo "=== $$t ==="; \
	  ( cd $(SIM_DIR) && ./simv +UVM_TESTNAME=$$t +ntb_random_seed=$(SEED) +UVM_VERBOSITY=UVM_LOW +WAVE_FILE=$$t.$(WAVE_EXT) -l $$t.log > /dev/null ); \
	  if grep -q "TEST PASSED" $(SIM_DIR)/$$t.log; then \
	    echo "PASS $$t"; \
	  else \
	    echo "FAIL $$t"; exit 1; \
	  fi; \
	done
	@echo "ALL TESTS PASSED"

REGRESS_TESTS ?= axi_smoke_test ahb_smoke_test apb_smoke_test amba_smoke_test \
                 axi_multi_master_test ahb_multi_master_test apb_multi_slave_test \
                 axi_rand_single_test axi_rand_scoreboard_test \
                 axi_rand_error_resp_test aux_smoke_test

clean:
	rm -rf $(SIM_DIR)/csrc $(SIM_DIR)/simv $(SIM_DIR)/simv.daidir \
	       $(SIM_DIR)/ucli.key $(SIM_DIR)/vc_hdrs.h $(SIM_DIR)/tr_db.log \
	       $(SIM_DIR)/*.log $(SIM_DIR)/*.fsdb $(SIM_DIR)/*.vcd \
	       $(SIM_DIR)/env.*summary_report $(SIM_DIR)/wave_mode.mk
