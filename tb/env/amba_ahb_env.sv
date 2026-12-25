`ifndef GUARD_AMBA_AHB_ENV_SV
`define GUARD_AMBA_AHB_ENV_SV

// ============================================================================
// AHB VIP 包装环境
// ============================================================================
class amba_ahb_env extends uvm_env;

  `uvm_component_utils(amba_ahb_env)

  svt_ahb_system_env        ahb_system_env;
  svt_ahb_system_configuration cfg;
  svt_ahb_vif               vif;

  function new(string name = "amba_ahb_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(svt_ahb_system_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("AHB_ENV", "svt_ahb_system_configuration not found")

    if (!uvm_config_db#(svt_ahb_vif)::get(this, "", "vif", vif))
      `uvm_fatal("AHB_ENV", "svt_ahb_vif not found")

    uvm_config_db#(svt_ahb_system_configuration)::set(this, "ahb_system_env", "cfg", cfg);
    uvm_config_db#(svt_ahb_vif)::set(this, "ahb_system_env", "vif", vif);

    ahb_system_env = svt_ahb_system_env::type_id::create("ahb_system_env", this);
  endfunction

endclass

`endif // GUARD_AMBA_AHB_ENV_SV
