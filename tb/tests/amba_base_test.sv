`ifndef GUARD_AMBA_BASE_TEST_SV
`define GUARD_AMBA_BASE_TEST_SV

// ============================================================================
// 基础测试
//
// 负责：
//   1. 创建 amba_env_cfg 并交给 env；
//   2. 为启用的协议挂 slave 常驻响应序列；
//   3. 等待复位释放后执行 run_scenario()；
//   4. 汇总 UVM_ERROR/UVM_FATAL，打印 TEST PASSED / TEST FAILED。
//
// 新增测试时继承本类，覆盖 configure_env() 和 run_scenario() 即可。
// ============================================================================
class amba_base_test extends uvm_test;

  `uvm_component_utils(amba_base_test)

  amba_env_cfg cfg;
  amba_env     env;

  // OpenTitan clk_rst_if 虚拟接口，可用于等待复位/控制时钟
  virtual clk_rst_if clk_rst_vif;

  // 外部 svt_mem：按 slave 端口索引。
  // 这些 memory 会被注入到对应 slave agent，DUT 作为 master 时可读写它们。
  svt_mem        axi_mem[];
  svt_mem        ahb_mem[];
  svt_apb_memory apb_mem[];

  function new(string name = "amba_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // 子类可覆盖：修改 cfg 中的协议开关、位宽、地址范围、aux agent 等
  virtual function void configure_env(amba_env_cfg cfg);
  endfunction

  // 创建每个 slave 端口对应的外部 memory。
  // AXI/AHB 通过 svt_config_object_db 注入 slave agent；
  // APB 在 connect_phase 中赋值给 slave_agent.apb_slave_mem。
  virtual function void create_memories();
    if (cfg.enable_axi) begin
      int n;
      n = cfg.axi_cfg.num_slaves;
      axi_mem = new[n];
      for (int i = 0; i < n; i++) begin
        axi_mem[i] = new($sformatf("axi_mem_%0d", i),
                         "AMBA3",
                         cfg.axi_cfg.slave_cfg[i].data_width,
                         0,
                         0,
                         64'hFFFF_FFFF_FFFF_FFFF);
        axi_mem[i].meminit = svt_mem::ZEROES;

        // 从 sim 目录下的 txt 加载初始 memory 内容。
        // scoreboard 的参考 memory 也加载同一个文件。
        if (cfg.axi_scb_cfg.mem_init_file != "") begin
          if (!axi_mem[i].load_mem(cfg.axi_scb_cfg.mem_init_file, 0,
                                   cfg.axi_cfg.slave_cfg[i].data_width))
            `uvm_fatal("MEM_INIT", $sformatf(
              "failed to load AXI initial memory file '%s' into axi_mem[%0d]",
              cfg.axi_scb_cfg.mem_init_file, i))
        end

        svt_config_object_db#(svt_mem)::set(this,
            $sformatf("env.axi_env.axi_system_env.slave[%0d]", i),
            "axi_slave_mem", axi_mem[i]);
      end
    end

    if (cfg.enable_ahb) begin
      int n;
      n = cfg.ahb_cfg.num_slaves;
      ahb_mem = new[n];
      for (int i = 0; i < n; i++) begin
        ahb_mem[i] = new($sformatf("ahb_mem_%0d", i),
                         "AMBA3",
                         cfg.ahb_cfg.slave_cfg[i].data_width,
                         0,
                         0,
                         64'hFFFF_FFFF_FFFF_FFFF);
        ahb_mem[i].meminit = svt_mem::ZEROES;

        svt_config_object_db#(svt_mem)::set(this,
            $sformatf("env.ahb_env.ahb_system_env.slave[%0d]", i),
            "ahb_slave_mem", ahb_mem[i]);
      end
    end

    if (cfg.enable_apb) begin
      int n;
      n = cfg.apb_cfg.num_slaves;
      apb_mem = new[n];
      for (int i = 0; i < n; i++) begin
        apb_mem[i] = new($sformatf("apb_mem_%0d", i),
                         cfg.apb_cfg.pdata_width,
                         0,
                         0,
                         64'hFFFF_FFFF_FFFF_FFFF);
        apb_mem[i].meminit = svt_mem::ZEROES;
      end
    end
  endfunction

  // 测试里预置一个 32-bit word 到 memory
  function void preload_mem_word(svt_mem mem, bit [63:0] addr, bit [31:0] data);
    void'(mem.write(addr, data, '1));
  endfunction

  // 测试里检查 memory 中一个 32-bit word
  function void check_mem_word(svt_mem mem, bit [63:0] addr, bit [31:0] exp, string tag);
    svt_mem::data_t got;
    got = mem.read(addr);
    if (got[31:0] !== exp)
      `uvm_error("MEM_CHECK", $sformatf("%s mem[0x%0h]=0x%08h, expected 0x%08h",
                 tag, addr, got[31:0], exp))
    else
      `uvm_info("MEM_CHECK", $sformatf("%s mem[0x%0h]=0x%08h OK",
                tag, addr, got[31:0]), UVM_LOW)
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    cfg = amba_env_cfg::type_id::create("cfg");
    configure_env(cfg);

    uvm_config_db#(amba_env_cfg)::set(this, "env", "cfg", cfg);
    create_memories();
    env = amba_env::type_id::create("env", this);

    if (!uvm_config_db#(virtual clk_rst_if)::get(this, "", "clk_rst_vif", clk_rst_vif))
      `uvm_fatal("TEST", "clk_rst_vif not found")

    // 让仿真在异常挂死时退出，避免回归卡住
    uvm_root::get().set_timeout(10ms, 1);

    // 各协议 slave 常驻内存响应序列
    if (cfg.enable_axi) begin
      uvm_config_db#(uvm_object_wrapper)::set(this,
        "env.axi_env.axi_system_env.slave*.sequencer.run_phase",
        "default_sequence", get_axi_slave_default_seq());
    end

    if (cfg.enable_ahb) begin
      uvm_config_db#(uvm_object_wrapper)::set(this,
        "env.ahb_env.ahb_system_env.slave*.sequencer.run_phase",
        "default_sequence", amba_ahb_slave_mem_seq::type_id::get());
    end

    if (cfg.enable_apb) begin
      uvm_config_db#(uvm_object_wrapper)::set(this,
        "env.apb_env.apb_system_env.slave*.sequencer.run_phase",
        "default_sequence", svt_apb_slave_memory_sequence::type_id::get());
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    // 再次显式绑定 memory，确保 slave sequence 使用的是 base test 中的 svt_mem。
    if (cfg.enable_axi) begin
      for (int i = 0; i < cfg.axi_cfg.num_slaves; i++)
        env.axi_env.axi_system_env.slave[i].axi_slave_mem = axi_mem[i];
    end

    if (cfg.enable_ahb) begin
      for (int i = 0; i < cfg.ahb_cfg.num_slaves; i++)
        env.ahb_env.ahb_system_env.slave[i].ahb_slave_mem = ahb_mem[i];
    end

    // APB 没有 config_db 注入 key，直接把外部 memory 赋给 slave agent。
    // default_sequence 在 run_phase 才启动，此时赋值可以保证它使用该 memory。
    if (cfg.enable_apb) begin
      for (int i = 0; i < cfg.apb_cfg.num_slaves; i++)
        env.apb_env.apb_system_env.slave[i].apb_slave_mem = apb_mem[i];
    end
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    `uvm_info("TEST", $sformatf(
      "test=%s enable_axi=%0b(%0dm/%0ds) enable_ahb=%0b(%0dm/%0ds) enable_apb=%0b(%0ds)",
      get_type_name(),
      cfg.enable_axi, cfg.axi_cfg.num_masters, cfg.axi_cfg.num_slaves,
      cfg.enable_ahb, cfg.ahb_cfg.num_masters, cfg.ahb_cfg.num_slaves,
      cfg.enable_apb, cfg.apb_cfg.num_slaves), UVM_LOW)
  endfunction

  // 子类覆盖：AXI slave 默认响应 sequence 类型（默认使用 VIP 内置 memory sequence）
  virtual function uvm_object_wrapper get_axi_slave_default_seq();
    return svt_axi_slave_memory_sequence::type_id::get();
  endfunction

  // 子类覆盖：真正要跑的激励
  virtual task run_scenario();
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);

    // 使用 clk_rst_if 等待复位释放，再留几个时钟给 slave sequence 启动
    if (clk_rst_vif != null) begin
      clk_rst_vif.wait_for_reset();
      clk_rst_vif.wait_clks(5);
    end
    else begin
      #400ns;
    end

    run_scenario();
    #100ns;

    phase.drop_objection(this);
  endtask

  virtual function void final_phase(uvm_phase phase);
    uvm_report_server svr;
    int errs;

    super.final_phase(phase);
    svr  = uvm_report_server::get_server();
    errs = svr.get_severity_count(UVM_FATAL) + svr.get_severity_count(UVM_ERROR);

    if (errs > 0)
      `uvm_info("TEST", $sformatf("TEST FAILED (%0d errors/fatals)", errs), UVM_NONE)
    else
      `uvm_info("TEST", "TEST PASSED", UVM_NONE)
  endfunction

endclass

`endif // GUARD_AMBA_BASE_TEST_SV
