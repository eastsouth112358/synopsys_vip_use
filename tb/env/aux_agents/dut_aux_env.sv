`ifndef GUARD_DUT_AUX_ENV_SV
`define GUARD_DUT_AUX_ENV_SV

// ============================================================================
// 额外的 DUT 接口 agent 容器。
//
// 它本身不含任何具体协议，而是根据 amba_env_cfg 中的配置，用 UVM factory
// 按类型名动态创建其它接口的 agent。这样 AXI/AHB/APB 之外的 SPI/I2C/UART/GPIO
// 等 agent 可以独立扩展，不必修改 amba_env。
// ============================================================================
class dut_aux_env extends uvm_env;

  `uvm_component_utils(dut_aux_env)

  amba_env_cfg         cfg;
  dut_aux_agent_base   agents[string];

  function new(string name = "dut_aux_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(amba_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("AUX_ENV", "amba_env_cfg not found in config_db")

    foreach (cfg.aux_agent_type[name]) begin
      uvm_component tmp;
      if (!cfg.aux_agent_enable.exists(name) || !cfg.aux_agent_enable[name])
        continue;

      tmp = uvm_factory::get().create_component_by_name(
                cfg.aux_agent_type[name], get_full_name(), name, this);
      if (tmp == null)
        `uvm_fatal("AUX_ENV", $sformatf(
            "cannot create aux agent '%s' of type '%s'", name, cfg.aux_agent_type[name]))

      if (!$cast(agents[name], tmp))
        `uvm_fatal("AUX_ENV", $sformatf(
            "aux agent '%s' (%s) must extend dut_aux_agent_base",
            name, cfg.aux_agent_type[name]))

      `uvm_info("AUX_ENV", $sformatf("created aux agent '%s' (%s)",
                name, cfg.aux_agent_type[name]), UVM_LOW)
    end
  endfunction

  virtual function uvm_sequencer_base get_sequencer(string name);
    if (!agents.exists(name) || agents[name] == null)
      return null;
    return agents[name].get_sequencer();
  endfunction

endclass

`endif // GUARD_DUT_AUX_ENV_SV
