`ifndef GUARD_DUT_AUX_AGENT_BASE_SV
`define GUARD_DUT_AUX_AGENT_BASE_SV

// ============================================================================
// DUT 其他接口 agent 的基类。
//
// 新增一个 DUT 接口（SPI/I2C/UART/GPIO/中断等）时：
//   1. 定义 interface；
//   2. 写一个继承本类的 agent；
//   3. 用 `uvm_component_utils 注册；
//   4. 在 test 里 cfg.set_aux_agent("spi", "my_spi_agent", 1) 启用。
//
// amba_env 里的 dut_aux_env 会按名字通过 UVM factory 创建它，
// 并把它的 sequencer 挂到 amba_vsequencer.aux_seqr[name] 上。
// ============================================================================
virtual class dut_aux_agent_base extends uvm_agent;

  // 该 agent 的主 sequencer；passive agent 可以为 null。
  uvm_sequencer_base seqr;

  function new(string name = "dut_aux_agent_base", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function uvm_sequencer_base get_sequencer();
    return seqr;
  endfunction

endclass

`endif // GUARD_DUT_AUX_AGENT_BASE_SV
