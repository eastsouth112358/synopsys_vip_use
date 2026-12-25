`ifndef GUARD_AMBA_ENV_CFG_SV
`define GUARD_AMBA_ENV_CFG_SV

// ============================================================================
// AXI 配置
// 默认：1 master + 1 slave，AXI4，32-bit 数据/地址，4-bit ID。
// 通过 set_num_ports(masters, slaves) 配置端口数量；数量上限由
// tb/include/svt_axi_user_defines.svi 中的 SVT_AXI_MAX_NUM_* 宏决定。
// 设置数量后，可以继续直接修改 master_cfg[i] / slave_cfg[i] 的任意字段。
// ============================================================================
class amba_axi_cfg extends svt_axi_system_configuration;

  `uvm_object_utils(amba_axi_cfg)

  function new(string name = "amba_axi_cfg");
    super.new(name);
    set_num_ports(1, 1);
  endfunction

  function void set_num_ports(int n_masters, int n_slaves);
    if (n_masters < 1 || n_masters > `SVT_AXI_MAX_NUM_MASTERS)
      `uvm_fatal("AXI_CFG", $sformatf(
        "axi num_masters=%0d out of range [1:%0d]", n_masters, `SVT_AXI_MAX_NUM_MASTERS))
    if (n_slaves < 1 || n_slaves > `SVT_AXI_MAX_NUM_SLAVES)
      `uvm_fatal("AXI_CFG", $sformatf(
        "axi num_slaves=%0d out of range [1:%0d]", n_slaves, `SVT_AXI_MAX_NUM_SLAVES))

    num_masters = n_masters;
    num_slaves  = n_slaves;
    create_sub_cfgs(num_masters, num_slaves);

    system_monitor_enable = 1;
    common_clock_mode     = 1;

    // 默认端口配置：AXI3 是 VIP 默认值，这里显式指定为 AXI4
    for (int i = 0; i < num_masters; i++) begin
      master_cfg[i].axi_interface_type = svt_axi_port_configuration::AXI4;
      master_cfg[i].data_width         = 32;
      master_cfg[i].addr_width         = 32;
      master_cfg[i].id_width           = 4;
      master_cfg[i].is_active          = 1;
      // scoreboard 按 bus lane 直接比对 data/wstrb；让 VIP 所见即所得。
      master_cfg[i].wysiwyg_enable     = 1;
    end

    for (int i = 0; i < num_slaves; i++) begin
      slave_cfg[i].axi_interface_type = svt_axi_port_configuration::AXI4;
      slave_cfg[i].data_width         = 32;
      slave_cfg[i].addr_width         = 32;
      slave_cfg[i].id_width           = 4;
      slave_cfg[i].is_active          = 1;
      slave_cfg[i].wysiwyg_enable     = 1;
    end

    apply_default_addr_ranges();
  endfunction

  // 给多个 slave 分配默认的非重叠地址区间；master[i] 默认访问 slave[i] 区间
  function void apply_default_addr_ranges();
    int unsigned aw;
    bit [63:0] total;
    int shift;

    // create_sub_cfgs 可能已经建立了默认全地址范围；先清空，避免重复/重叠
    slave_addr_ranges.delete();
    for (int i = 0; i < num_slaves; i++) begin
      slave_cfg[i].slave_addr_ranges.delete();
      slave_cfg[i].is_slave_addr_range_set = 0;
    end
    for (int i = 0; i < num_masters; i++) begin
      master_cfg[i].slave_addr_ranges.delete();
      master_cfg[i].is_slave_addr_range_set = 0;
    end

    aw = (num_slaves > 0) ? slave_cfg[0].addr_width : master_cfg[0].addr_width;
    total = (aw >= 64) ? 64'hFFFF_FFFF_FFFF_FFFF : ((64'h1 << aw) - 1);

    if (num_slaves == 1) begin
      set_addr_range(0, 64'h0, total);
      if (num_masters > 0)
        master_cfg[0].set_addr_range(64'h0, total);
    end
    else begin
      shift = 0;
      while ((1 << shift) < num_slaves) shift++;

      for (int i = 0; i < num_slaves; i++) begin
        bit [63:0] region;
        bit [63:0] lo;
        bit [63:0] hi;

        if (aw >= 64)
          region = 64'h1 << (64 - shift);
        else
          region = 64'h1 << (aw - shift);

        lo = i * region;
        hi = lo + region - 1;
        set_addr_range(i, lo, hi);

        if (i < num_masters)
          master_cfg[i].set_addr_range(lo, hi);
      end
    end

    // 超出 slave 数量的 master 使用全地址空间
    for (int i = num_slaves; i < num_masters; i++)
      master_cfg[i].set_addr_range(64'h0, total);
  endfunction

endclass

// ============================================================================
// AHB 配置
// 默认：1 master + 1 slave，AHB-Lite，32-bit。
// 通过 set_num_ports(masters, slaves) 配置端口数量。
// ============================================================================
class amba_ahb_cfg extends svt_ahb_system_configuration;

  `uvm_object_utils(amba_ahb_cfg)

  function new(string name = "amba_ahb_cfg");
    super.new(name);
    set_num_ports(1, 1);
  endfunction

  function void set_num_ports(int n_masters, int n_slaves);
    if (n_masters < 1 || n_masters > `SVT_AHB_MAX_NUM_MASTERS)
      `uvm_fatal("AHB_CFG", $sformatf(
        "ahb num_masters=%0d out of range [1:%0d]", n_masters, `SVT_AHB_MAX_NUM_MASTERS))
    if (n_slaves < 1 || n_slaves > `SVT_AHB_MAX_NUM_SLAVES)
      `uvm_fatal("AHB_CFG", $sformatf(
        "ahb num_slaves=%0d out of range [1:%0d]", n_slaves, `SVT_AHB_MAX_NUM_SLAVES))

    num_masters = n_masters;
    num_slaves  = n_slaves;
    create_sub_cfgs(num_masters, num_slaves);

    // 显式点对点连接模式：编译时定义 SVT_AHB_DISABLE_IMPLICIT_BUS_CONNECTION，
    // tb/top/tb_loopback.sv 中把 master_if[i] 与 slave_if[i] 直接连接。
    // 多 master 时按 AHB-Lite multilayer 方式配置。
    use_bus            = 0;
    ahb_lite           = 1;
    ahb_lite_multilayer = (num_masters > 1);

    for (int i = 0; i < num_masters; i++) begin
      master_cfg[i].addr_width = 32;
      master_cfg[i].data_width = 32;
      master_cfg[i].is_active  = 1;
    end

    for (int i = 0; i < num_slaves; i++) begin
      slave_cfg[i].addr_width  = 32;
      slave_cfg[i].data_width  = 32;
      slave_cfg[i].is_active   = 1;
    end

    apply_default_addr_ranges();
  endfunction

  function void apply_default_addr_ranges();
    // create_sub_cfgs 可能已经建立了默认全地址范围；先清空，避免重复/重叠
    slave_addr_ranges.delete();
    for (int i = 0; i < num_slaves; i++)
      slave_cfg[i].slave_addr_ranges.delete();

    if (num_slaves == 1) begin
      set_addr_range(0, 32'h0000_0000, 32'hFFFF_FFFF);
    end
    else begin
      int shift;
      bit [31:0] region;

      shift = 0;
      while ((1 << shift) < num_slaves) shift++;
      region = 32'd1 << (32 - shift);

      for (int i = 0; i < num_slaves; i++) begin
        bit [31:0] lo;
        bit [31:0] hi;
        lo = i * region;
        hi = lo + region - 1;
        set_addr_range(i, lo, hi);
      end
    end
  endfunction

endclass

// ============================================================================
// APB 配置
// 默认：1 master + 1 slave，APB3，32-bit。
// APB system env 固定 1 个 master；通过 set_num_ports(n_slaves) 配置 slave 数量。
// ============================================================================
class amba_apb_cfg extends svt_apb_system_configuration;

  `uvm_object_utils(amba_apb_cfg)

  function new(string name = "amba_apb_cfg");
    super.new(name);
    set_num_ports(1);
  endfunction

  function void set_num_ports(int n_slaves);
    if (n_slaves < 1 || n_slaves > `SVT_APB_MAX_NUM_SLAVES)
      `uvm_fatal("APB_CFG", $sformatf(
        "apb num_slaves=%0d out of range [1:%0d]", n_slaves, `SVT_APB_MAX_NUM_SLAVES))

    num_slaves = n_slaves;
    create_sub_cfgs(num_slaves);

    paddr_width = svt_apb_system_configuration::PADDR_WIDTH_32;
    pdata_width = svt_apb_system_configuration::PDATA_WIDTH_32;
    apb4_enable = 0;
    is_active   = 1;

    for (int i = 0; i < num_slaves; i++)
      slave_cfg[i].is_active = 1;

    apply_default_addr_ranges();
  endfunction

  function void apply_default_addr_ranges();
    slave_addr_ranges = new[num_slaves];

    if (num_slaves == 1) begin
      slave_addr_ranges[0] = new("slave_addr_ranges[0]");
      slave_addr_ranges[0].start_addr = 32'h0000_0000;
      slave_addr_ranges[0].end_addr   = 32'hFFFF_FFFF;
      slave_addr_ranges[0].slave_id   = 0;
    end
    else begin
      int shift;
      bit [31:0] region;

      shift = 0;
      while ((1 << shift) < num_slaves) shift++;
      region = 32'd1 << (32 - shift);

      for (int i = 0; i < num_slaves; i++) begin
        bit [31:0] lo;
        bit [31:0] hi;

        lo = i * region;
        hi = lo + region - 1;

        slave_addr_ranges[i] = new($sformatf("slave_addr_ranges[%0d]", i));
        slave_addr_ranges[i].start_addr = lo;
        slave_addr_ranges[i].end_addr   = hi;
        slave_addr_ranges[i].slave_id   = i;
      end
    end
  endfunction

endclass

// ============================================================================
// 顶层 env 配置
// ============================================================================
class amba_env_cfg extends uvm_object;

  `uvm_object_utils(amba_env_cfg)

  bit enable_axi;
  bit enable_ahb;
  bit enable_apb;

  amba_axi_cfg axi_cfg;
  amba_ahb_cfg ahb_cfg;
  amba_apb_cfg apb_cfg;

  // AXI scoreboard 配置：字段比对开关、参考 memory 初始化文件等。
  amba_axi_scb_cfg axi_scb_cfg;

  // 其他 DUT 接口的 agent 扩展点。
  // 例：set_aux_agent("sideband", "sideband_agent", 1);
  // 需要 agent 类型已通过 uvm_component_utils 注册，并继承 dut_aux_agent_base。
  string aux_agent_type[string];
  bit    aux_agent_enable[string];

  function new(string name = "amba_env_cfg");
    super.new(name);

    enable_axi = 1;
    enable_ahb = 1;
    enable_apb = 1;

    axi_cfg = amba_axi_cfg::type_id::create("axi_cfg");
    ahb_cfg = amba_ahb_cfg::type_id::create("ahb_cfg");
    apb_cfg = amba_apb_cfg::type_id::create("apb_cfg");

    axi_scb_cfg = amba_axi_scb_cfg::type_id::create("axi_scb_cfg");

    // 预留：通用 sideband 引脚 agent（默认关闭，示例见 aux_smoke_test）
    aux_agent_type["sideband"]   = "sideband_agent";
    aux_agent_enable["sideband"] = 0;
  endfunction

  // ---- 端口数量配置便捷入口 ----
  function void set_axi_ports(int n_masters, int n_slaves);
    axi_cfg.set_num_ports(n_masters, n_slaves);
  endfunction

  function void set_axi_num_masters(int n);
    axi_cfg.set_num_ports(n, axi_cfg.num_slaves);
  endfunction

  function void set_axi_num_slaves(int n);
    axi_cfg.set_num_ports(axi_cfg.num_masters, n);
  endfunction

  function void set_ahb_ports(int n_masters, int n_slaves);
    ahb_cfg.set_num_ports(n_masters, n_slaves);
  endfunction

  function void set_ahb_num_masters(int n);
    ahb_cfg.set_num_ports(n, ahb_cfg.num_slaves);
  endfunction

  function void set_ahb_num_slaves(int n);
    ahb_cfg.set_num_ports(ahb_cfg.num_masters, n);
  endfunction

  function void set_apb_ports(int n_slaves);
    apb_cfg.set_num_ports(n_slaves);
  endfunction

  function void set_apb_num_slaves(int n);
    apb_cfg.set_num_ports(n);
  endfunction

  // 注册/启用一个额外的 DUT 接口 agent
  function void set_aux_agent(string name, string type_name, bit enable = 1);
    aux_agent_type[name]   = type_name;
    aux_agent_enable[name] = enable;
  endfunction

  function void disable_all_amba();
    enable_axi = 0;
    enable_ahb = 0;
    enable_apb = 0;
  endfunction

endclass

`endif // GUARD_AMBA_ENV_CFG_SV
