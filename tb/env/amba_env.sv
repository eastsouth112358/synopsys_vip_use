`ifndef GUARD_AMBA_ENV_SV
`define GUARD_AMBA_ENV_SV

// ============================================================================
// AMBA 顶层 UVM 环境
//
//   amba_env
//     ├─ amba_axi_env  -> svt_axi_system_env
//     ├─ amba_ahb_env  -> svt_ahb_system_env
//     ├─ amba_apb_env  -> svt_apb_system_env
//     ├─ dut_aux_env   -> 其它 DUT 接口 agent（SPI/I2C/UART/GPIO/sideband...）
//     └─ amba_vsequencer
//
// 根据 cfg.enable_axi/ahb/apb 决定是否创建对应协议环境。
// ============================================================================
class amba_env extends uvm_env;

  `uvm_component_utils(amba_env)

  amba_env_cfg      cfg;
  amba_axi_env      axi_env;
  amba_ahb_env      ahb_env;
  amba_apb_env      apb_env;
  dut_aux_env       aux_env;
  amba_vsequencer   vseqr;

  svt_axi_vif axi_vif;
  svt_ahb_vif ahb_vif;
  svt_apb_vif apb_vif;

  function new(string name = "amba_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(amba_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("AMBA_ENV", "amba_env_cfg not found")

    // ---- AXI ----
    if (cfg.enable_axi) begin
      if (!uvm_config_db#(svt_axi_vif)::get(this, "", "axi_vif", axi_vif))
        `uvm_fatal("AMBA_ENV", "axi_vif not found")
      uvm_config_db#(svt_axi_system_configuration)::set(this, "axi_env", "cfg", cfg.axi_cfg);
      uvm_config_db#(svt_axi_vif)::set(this, "axi_env", "vif", axi_vif);
      uvm_config_db#(amba_axi_scb_cfg)::set(this, "axi_env", "scb_cfg", cfg.axi_scb_cfg);
      axi_env = amba_axi_env::type_id::create("axi_env", this);
    end

    // ---- AHB ----
    if (cfg.enable_ahb) begin
      if (!uvm_config_db#(svt_ahb_vif)::get(this, "", "ahb_vif", ahb_vif))
        `uvm_fatal("AMBA_ENV", "ahb_vif not found")
      uvm_config_db#(svt_ahb_system_configuration)::set(this, "ahb_env", "cfg", cfg.ahb_cfg);
      uvm_config_db#(svt_ahb_vif)::set(this, "ahb_env", "vif", ahb_vif);
      ahb_env = amba_ahb_env::type_id::create("ahb_env", this);
    end

    // ---- APB ----
    if (cfg.enable_apb) begin
      if (!uvm_config_db#(svt_apb_vif)::get(this, "", "apb_vif", apb_vif))
        `uvm_fatal("AMBA_ENV", "apb_vif not found")
      uvm_config_db#(svt_apb_system_configuration)::set(this, "apb_env", "cfg", cfg.apb_cfg);
      uvm_config_db#(svt_apb_vif)::set(this, "apb_env", "vif", apb_vif);
      apb_env = amba_apb_env::type_id::create("apb_env", this);
    end

    // ---- 其它 DUT 接口 agent 容器 ----
    uvm_config_db#(amba_env_cfg)::set(this, "aux_env", "cfg", cfg);
    aux_env = dut_aux_env::type_id::create("aux_env", this);

    vseqr = amba_vsequencer::type_id::create("vseqr", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    if (cfg.enable_axi) begin
      for (int i = 0; i < cfg.axi_cfg.num_masters; i++)
        vseqr.axi_master_seqr.push_back(axi_env.axi_system_env.master[i].sequencer);
      for (int i = 0; i < cfg.axi_cfg.num_slaves; i++)
        vseqr.axi_slave_seqr.push_back(axi_env.axi_system_env.slave[i].sequencer);
    end

    if (cfg.enable_ahb) begin
      for (int i = 0; i < cfg.ahb_cfg.num_masters; i++)
        vseqr.ahb_master_seqr.push_back(ahb_env.ahb_system_env.master[i].sequencer);
      for (int i = 0; i < cfg.ahb_cfg.num_slaves; i++)
        vseqr.ahb_slave_seqr.push_back(ahb_env.ahb_system_env.slave[i].sequencer);
    end

    if (cfg.enable_apb) begin
      vseqr.apb_master_seqr = apb_env.apb_system_env.master.sequencer;
      for (int i = 0; i < cfg.apb_cfg.num_slaves; i++)
        vseqr.apb_slave_seqr.push_back(apb_env.apb_system_env.slave[i].sequencer);
    end

    // 把额外 DUT 接口 agent 的 sequencer 暴露给虚拟 sequencer
    foreach (aux_env.agents[name])
      vseqr.aux_seqr[name] = aux_env.get_sequencer(name);
  endfunction

endclass

`endif // GUARD_AMBA_ENV_SV
