`ifndef GUARD_AMBA_AXI_ENV_SV
`define GUARD_AMBA_AXI_ENV_SV

// ============================================================================
// AXI VIP 包装环境
// 职责：取配置/vif，创建并配置 svt_axi_system_env。
// ============================================================================
class amba_axi_env extends uvm_env;

  `uvm_component_utils(amba_axi_env)

  svt_axi_system_env        axi_system_env;
  svt_axi_system_configuration cfg;
  svt_axi_vif               vif;

  // AXI scoreboard 基础设施
  amba_axi_scb_cfg          scb_cfg;
  amba_axi_scoreboard       scb;
  amba_axi_wlast_checker    wlast_chk;
  amba_axi_master_vif_bundle master_vif_bundle;

  function new(string name = "amba_axi_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(svt_axi_system_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("AXI_ENV", "svt_axi_system_configuration not found")

    if (!uvm_config_db#(svt_axi_vif)::get(this, "", "vif", vif))
      `uvm_fatal("AXI_ENV", "svt_axi_vif not found")

    if (!uvm_config_db#(amba_axi_scb_cfg)::get(this, "", "scb_cfg", scb_cfg))
      `uvm_fatal("AXI_ENV", "amba_axi_scb_cfg not found")
    scb_cfg.data_width = cfg.master_cfg[0].data_width;

    uvm_config_db#(svt_axi_system_configuration)::set(this, "axi_system_env", "cfg", cfg);
    uvm_config_db#(svt_axi_vif)::set(this, "axi_system_env", "vif", vif);

    axi_system_env = svt_axi_system_env::type_id::create("axi_system_env", this);

    // AXI scoreboard 始终创建；是否比对由 scb_cfg.enable 控制。
    scb = amba_axi_scoreboard::type_id::create("axi_scb", this);
    scb.scb_cfg = scb_cfg;
    scb.num_masters = cfg.num_masters;

    if (scb_cfg.enable && scb_cfg.check_wlast) begin
      if (!uvm_config_db#(amba_axi_master_vif_bundle)::get(
              this, "", "axi_master_vif_bundle", master_vif_bundle))
        `uvm_fatal("AXI_ENV", "amba_axi_master_vif_bundle not found")
      wlast_chk = amba_axi_wlast_checker::type_id::create("axi_wlast_chk", this);
      wlast_chk.vif_bundle  = master_vif_bundle;
      wlast_chk.num_masters = cfg.num_masters;
      wlast_chk.enable      = 1;
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    for (int i = 0; i < cfg.num_masters; i++) begin
      // VIP master monitor 的 item_observed_port 直接连到 scoreboard 的
      // 对应 analysis imp；scoreboard 的 write_mX() 只入队，run_phase 再比对。
      case (i)
        0: axi_system_env.master[0].monitor.item_observed_port.connect(scb.m0_imp);
        1: axi_system_env.master[1].monitor.item_observed_port.connect(scb.m1_imp);
        2: axi_system_env.master[2].monitor.item_observed_port.connect(scb.m2_imp);
        3: axi_system_env.master[3].monitor.item_observed_port.connect(scb.m3_imp);
        default: `uvm_fatal("AXI_ENV", $sformatf(
          "expect at most 4 AXI masters, got num_masters=%0d", cfg.num_masters))
      endcase

      // 供 sequence 通过 p_sequencer 取得 scoreboard 句柄。
      uvm_config_db#(amba_axi_scoreboard)::set(this,
          $sformatf("axi_system_env.master[%0d].sequencer", i), "axi_scb", scb);
    end
    uvm_config_db#(amba_axi_scoreboard)::set(this, "*", "axi_scb", scb);
  endfunction

endclass

`endif // GUARD_AMBA_AXI_ENV_SV
