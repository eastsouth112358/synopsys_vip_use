`ifndef GUARD_AMBA_AXI_SCB_TESTS_SV
`define GUARD_AMBA_AXI_SCB_TESTS_SV

// ============================================================================
// AXI scoreboard 随机测试
//   - 随机写 + 随机读
//   - 读覆盖一部分写地址，并读到未写地址（初始值来自 axi_mem_init.txt）
//   - AXI master monitor item_observed_port 送入 scoreboard 做逐字段比对
// ============================================================================
class axi_rand_single_test extends amba_base_test;

  `uvm_component_utils(axi_rand_single_test)

  function new(string name = "axi_rand_single_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 1;
    cfg.enable_ahb = 0;
    cfg.enable_apb = 0;
  endfunction

  virtual task run_scenario();
    amba_axi_rand_seq seq;

    seq = amba_axi_rand_seq::type_id::create("axi_rand_seq");
    seq.master_idx     = 0;
    seq.region_base    = 64'h0000_1000;
    seq.num_iterations = 2;
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);

    #100ns;
    if (env.axi_env.scb == null)
      `uvm_error("AXI_RAND_TEST", "AXI scoreboard is null")
    else begin
      if (env.axi_env.scb.n_wr < 2)
        `uvm_error("AXI_RAND_TEST", $sformatf(
          "expected at least 2 writes, scoreboard saw %0d", env.axi_env.scb.n_wr))
      if (env.axi_env.scb.n_rd < 4)
        `uvm_error("AXI_RAND_TEST", $sformatf(
          "expected at least 4 reads, scoreboard saw %0d", env.axi_env.scb.n_rd))
    end
  endtask

endclass

class axi_rand_scoreboard_test extends amba_base_test;

  `uvm_component_utils(axi_rand_scoreboard_test)

  function new(string name = "axi_rand_scoreboard_test", uvm_component parent = null);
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
        amba_axi_rand_seq seq0 = amba_axi_rand_seq::type_id::create("axi_rand_seq0");
        seq0.master_idx     = 0;
        seq0.region_base    = 64'h0000_1000;
        seq0.num_iterations = 2;
        seq0.start(env.axi_env.axi_system_env.master[0].sequencer);
      end
      begin
        amba_axi_rand_seq seq1 = amba_axi_rand_seq::type_id::create("axi_rand_seq1");
        seq1.master_idx     = 1;
        seq1.region_base    = 64'h8000_1000;
        seq1.num_iterations = 2;
        seq1.start(env.axi_env.axi_system_env.master[1].sequencer);
      end
    join

    #100ns;
    if (env.axi_env.scb == null)
      `uvm_error("AXI_RAND_TEST", "AXI scoreboard is null")
    else begin
      if (env.axi_env.scb.n_wr < 4)
        `uvm_error("AXI_RAND_TEST", $sformatf(
          "expected at least 4 writes from 2 masters, scoreboard saw %0d",
          env.axi_env.scb.n_wr))
      if (env.axi_env.scb.n_rd < 8)
        `uvm_error("AXI_RAND_TEST", $sformatf(
          "expected at least 8 reads from 2 masters, scoreboard saw %0d",
          env.axi_env.scb.n_rd))
    end
  endtask

endclass

// ============================================================================
// 错误响应不更新参考 memory 的验证
//   - slave 对所有写返回 SLVERR，且不写 slave memory；
//   - master 随机写后读同一区域，读到的应是初始值；
//   - scoreboard 看到 SLVERR 不更新参考 memory，因此读比对仍通过。
//   - 该用例关闭 check_resp，因为 SLVERR 是预期的。
// ============================================================================
class axi_rand_error_resp_test extends amba_base_test;

  `uvm_component_utils(axi_rand_error_resp_test)

  function new(string name = "axi_rand_error_resp_test",
               uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 1;
    cfg.enable_ahb = 0;
    cfg.enable_apb = 0;
    // 本用例故意注入 SLVERR，响应错误由测试本身期望，不在 scoreboard 中报错。
    cfg.axi_scb_cfg.check_resp = 0;
    // 避免 VIP system monitor 对预期错误响应再做默认 OKAY 检查。
    cfg.axi_cfg.system_monitor_enable = 0;
  endfunction

  virtual function uvm_object_wrapper get_axi_slave_default_seq();
    return amba_axi_slave_err_seq::type_id::get();
  endfunction

  virtual task run_scenario();
    amba_axi_rand_seq seq;

    seq = amba_axi_rand_seq::type_id::create("axi_err_rand_seq");
    seq.master_idx     = 0;
    seq.region_base    = 64'h0000_1000;
    seq.num_iterations = 1;
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);

    #100ns;
    if (env.axi_env.scb == null)
      `uvm_error("AXI_ERR_TEST", "AXI scoreboard is null")
    else begin
      if (env.axi_env.scb.n_wr < 1)
        `uvm_error("AXI_ERR_TEST", $sformatf(
          "expected at least 1 write, scoreboard saw %0d", env.axi_env.scb.n_wr))
      if (env.axi_env.scb.n_rd < 2)
        `uvm_error("AXI_ERR_TEST", $sformatf(
          "expected at least 2 reads, scoreboard saw %0d", env.axi_env.scb.n_rd))
      if (env.axi_env.scb.n_err != 0)
        `uvm_error("AXI_ERR_TEST", $sformatf(
          "scoreboard reported %0d errors during expected-SLVERR test",
          env.axi_env.scb.n_err))
    end
  endtask

endclass

`endif // GUARD_AMBA_AXI_SCB_TESTS_SV
