`ifndef GUARD_AMBA_SMOKE_TESTS_SV
`define GUARD_AMBA_SMOKE_TESTS_SV

// ============================================================================
// 单协议 smoke
// ============================================================================
class axi_smoke_test extends amba_base_test;

  `uvm_component_utils(axi_smoke_test)

  function new(string name = "axi_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 1;
    cfg.enable_ahb = 0;
    cfg.enable_apb = 0;
  endfunction

  virtual task run_scenario();
    amba_axi_master_seq seq = amba_axi_master_seq::type_id::create("axi_master_seq");
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);

    for (int i = 0; i < 4; i++)
      check_mem_word(axi_mem[0], 64'h1000 + i*4, 32'hA000_0000 + i, "AXI");
  endtask

endclass

class ahb_smoke_test extends amba_base_test;

  `uvm_component_utils(ahb_smoke_test)

  function new(string name = "ahb_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 0;
    cfg.enable_ahb = 1;
    cfg.enable_apb = 0;
  endfunction

  virtual task run_scenario();
    amba_ahb_master_seq seq = amba_ahb_master_seq::type_id::create("ahb_master_seq");
    seq.start(env.ahb_env.ahb_system_env.master[0].sequencer);

    for (int i = 0; i < 4; i++)
      check_mem_word(ahb_mem[0], 32'h100 + i*4, 32'hB000_0000 + i, "AHB");
  endtask

endclass

class apb_smoke_test extends amba_base_test;

  `uvm_component_utils(apb_smoke_test)

  function new(string name = "apb_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 0;
    cfg.enable_ahb = 0;
    cfg.enable_apb = 1;
  endfunction

  virtual task run_scenario();
    amba_apb_master_seq seq = amba_apb_master_seq::type_id::create("apb_master_seq");
    seq.start(env.apb_env.apb_system_env.master.sequencer);

    check_mem_word(apb_mem[0], 32'h100, 32'hC000_0001, "APB");
  endtask

endclass

// ============================================================================
// 三个协议并行 smoke
// ============================================================================
class amba_smoke_test extends amba_base_test;

  `uvm_component_utils(amba_smoke_test)

  function new(string name = "amba_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 1;
    cfg.enable_ahb = 1;
    cfg.enable_apb = 1;
  endfunction

  virtual task run_scenario();
    fork
      begin
        amba_axi_master_seq seq = amba_axi_master_seq::type_id::create("axi_master_seq");
        seq.start(env.axi_env.axi_system_env.master[0].sequencer);
      end
      begin
        amba_ahb_master_seq seq = amba_ahb_master_seq::type_id::create("ahb_master_seq");
        seq.start(env.ahb_env.ahb_system_env.master[0].sequencer);
      end
      begin
        amba_apb_master_seq seq = amba_apb_master_seq::type_id::create("apb_master_seq");
        seq.start(env.apb_env.apb_system_env.master.sequencer);
      end
    join
  endtask

endclass

// ============================================================================
// 多端口配置测试
// ============================================================================
class axi_multi_master_test extends amba_base_test;

  `uvm_component_utils(axi_multi_master_test)

  function new(string name = "axi_multi_master_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 1;
    cfg.enable_ahb = 0;
    cfg.enable_apb = 0;
    cfg.set_axi_ports(2, 2);
  endfunction

  virtual task run_scenario();
    fork
      begin
        amba_axi_master_seq seq0 = amba_axi_master_seq::type_id::create("axi_mseq0");
        seq0.master_idx = 0;
        seq0.base_addr = 64'h0000_1000;
        seq0.data_base = 32'hA000_0000;
        seq0.id        = 4'h1;
        seq0.start(env.axi_env.axi_system_env.master[0].sequencer);
      end
      begin
        amba_axi_master_seq seq1 = amba_axi_master_seq::type_id::create("axi_mseq1");
        seq1.master_idx = 1;
        seq1.base_addr = 64'h8000_1000;
        seq1.data_base = 32'hD000_0000;
        seq1.id        = 4'h2;
        seq1.start(env.axi_env.axi_system_env.master[1].sequencer);
      end
    join

    for (int i = 0; i < 4; i++) begin
      check_mem_word(axi_mem[0], 64'h1000 + i*4, 32'hA000_0000 + i, "AXI0");
      check_mem_word(axi_mem[1], 64'h8000_1000 + i*4, 32'hD000_0000 + i, "AXI1");
    end
  endtask

endclass

class ahb_multi_master_test extends amba_base_test;

  `uvm_component_utils(ahb_multi_master_test)

  function new(string name = "ahb_multi_master_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 0;
    cfg.enable_ahb = 1;
    cfg.enable_apb = 0;
    cfg.set_ahb_ports(2, 2);
  endfunction

  virtual task run_scenario();
    if (env.ahb_env.ahb_system_env.master.size() != 2)
      `uvm_error("AHB_MULTI", $sformatf("expected 2 AHB masters, got %0d",
                 env.ahb_env.ahb_system_env.master.size()))

    fork
      begin
        amba_ahb_master_seq seq0 = amba_ahb_master_seq::type_id::create("ahb_mseq0");
        seq0.addr      = 32'h0000_0100;
        seq0.data_base = 32'hB000_0000;
        seq0.start(env.ahb_env.ahb_system_env.master[0].sequencer);
      end
      begin
        amba_ahb_master_seq seq1 = amba_ahb_master_seq::type_id::create("ahb_mseq1");
        seq1.addr      = 32'h8000_0200;
        seq1.data_base = 32'hE000_0000;
        seq1.start(env.ahb_env.ahb_system_env.master[1].sequencer);
      end
    join

    for (int i = 0; i < 4; i++) begin
      check_mem_word(ahb_mem[0], 32'h100 + i*4, 32'hB000_0000 + i, "AHB0");
      check_mem_word(ahb_mem[1], 32'h8000_0200 + i*4, 32'hE000_0000 + i, "AHB1");
    end
  endtask

endclass

class apb_multi_slave_test extends amba_base_test;

  `uvm_component_utils(apb_multi_slave_test)

  function new(string name = "apb_multi_slave_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 0;
    cfg.enable_ahb = 0;
    cfg.enable_apb = 1;
    cfg.set_apb_ports(2);
  endfunction

  virtual task run_scenario();
    amba_apb_master_seq seq = amba_apb_master_seq::type_id::create("apb_mseq");
    seq.addr    = 32'h8000_0100;
    seq.wr_data = 32'hC000_0002;
    seq.start(env.apb_env.apb_system_env.master.sequencer);

    check_mem_word(apb_mem[1], 32'h8000_0100, 32'hC000_0002, "APB1");
  endtask

endclass

// ============================================================================
// 额外 DUT 接口 agent 扩展示例
// ============================================================================
class aux_smoke_test extends amba_base_test;

  `uvm_component_utils(aux_smoke_test)

  function new(string name = "aux_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.disable_all_amba();
    cfg.set_aux_agent("sideband", "sideband_agent", 1);
  endfunction

  virtual task run_scenario();
    uvm_sequencer_base seqr = env.aux_env.get_sequencer("sideband");
    amba_sideband_seq seq;

    if (seqr == null)
      `uvm_fatal("AUX_TEST", "sideband agent sequencer is null")

    seq = amba_sideband_seq::type_id::create("sideband_seq");
    seq.start(seqr);
  endtask

endclass

`endif // GUARD_AMBA_SMOKE_TESTS_SV
