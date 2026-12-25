`ifndef GUARD_AMBA_TB_PKG_SV
`define GUARD_AMBA_TB_PKG_SV

package amba_tb_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import svt_uvm_pkg::*;
  import svt_amba_common_uvm_pkg::*;
  import svt_axi_uvm_pkg::*;
  import svt_ahb_uvm_pkg::*;
  import svt_apb_uvm_pkg::*;

  // ---- 配置 / AXI scoreboard ----
  `include "env/amba_axi_scoreboard.sv"
  `include "env/amba_env_cfg.sv"

  // ---- 额外 DUT 接口 agent（扩展点）----
  `include "env/aux_agents/dut_aux_agent_base.sv"
  `include "env/aux_agents/sideband_agent.sv"
  `include "env/aux_agents/dut_aux_env.sv"

  // ---- AMBA 协议包装环境 ----
  `include "env/amba_axi_env.sv"
  `include "env/amba_ahb_env.sv"
  `include "env/amba_apb_env.sv"
  `include "env/amba_vsequencer.sv"
  `include "env/amba_env.sv"

  // ---- 序列 ----
  `include "seq/amba_axi_seq_base.sv"
  `include "seq/amba_axi_seq.sv"
  `include "seq/amba_axi_rand_seq.sv"
  `include "seq/amba_ahb_seq.sv"
  `include "seq/amba_apb_seq.sv"
  `include "seq/amba_aux_seq.sv"
  `include "seq/amba_ahb_slave_seq.sv"
  `include "seq/amba_axi_slave_err_seq.sv"

  // ---- 测试 ----
  `include "tests/amba_base_test.sv"
  `include "tests/amba_smoke_tests.sv"
  `include "tests/amba_axi_scb_tests.sv"

endpackage

`endif // GUARD_AMBA_TB_PKG_SV
