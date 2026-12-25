`ifndef GUARD_AMBA_APB_ENV_SV
`define GUARD_AMBA_APB_ENV_SV

// ============================================================================
// APB VIP 包装环境
// ============================================================================
class amba_apb_env extends uvm_env;

  `uvm_component_utils(amba_apb_env)

  svt_apb_system_env        apb_system_env;
  svt_apb_system_configuration cfg;
  svt_apb_vif               vif;

  function new(string name = "amba_apb_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(svt_apb_system_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_ENV", "svt_apb_system_configuration not found")

    if (!uvm_config_db#(svt_apb_vif)::get(this, "", "vif", vif))
      `uvm_fatal("APB_ENV", "svt_apb_vif not found")

    uvm_config_db#(svt_apb_system_configuration)::set(this, "apb_system_env", "cfg", cfg);
    uvm_config_db#(svt_apb_vif)::set(this, "apb_system_env", "vif", vif);

    apb_system_env = svt_apb_system_env::type_id::create("apb_system_env", this);
  endfunction

endclass

`endif // GUARD_AMBA_APB_ENV_SV
