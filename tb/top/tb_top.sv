`timescale 1ns/1ps

// ============================================================================
// VIP package 的 include/import 顺序：
//   uvm_pkg -> common -> AXI/AHB/APB -> 用户 TB package
// ============================================================================
`include "uvm_pkg.sv"
`include "svt_amba_common.uvm.pkg"
`include "svt_axi.uvm.pkg"
`include "svt_ahb.uvm.pkg"
`include "svt_apb.uvm.pkg"

// 用户接口 / package / DUT 环回模块
`include "common_ifs_pkg.sv"
`include "clk_rst_if.sv"
`include "dut_sideband_if.sv"
`include "tb_pkg.sv"
`include "tb_loopback.sv"

module tb_top;

  import uvm_pkg::*;
  import svt_uvm_pkg::*;
  import svt_amba_common_uvm_pkg::*;
  import svt_axi_uvm_pkg::*;
  import svt_ahb_uvm_pkg::*;
  import svt_apb_uvm_pkg::*;
  import amba_tb_pkg::*;
  import common_ifs_pkg::*;

  // --------------------------------------------------------------------------
  // 时钟 / 复位
  // 使用 OpenTitan clk_rst_if 产生 sys_clk / sys_rst_n，可配置频率和复位宽度
  // --------------------------------------------------------------------------
  parameter int unsigned CLK_FREQ_MHZ = 100;
  parameter int unsigned RESET_CLKS   = 20;

  wire sys_clk;
  wire sys_rst_n;

  clk_rst_if u_clk_rst_if (.clk(sys_clk), .rst_n(sys_rst_n));

  initial begin
    u_clk_rst_if.set_freq_mhz(CLK_FREQ_MHZ);
    u_clk_rst_if.set_sole_clock(1'b1);
    u_clk_rst_if.set_active();
    u_clk_rst_if.apply_reset(.reset_width_clks(RESET_CLKS),
                             .post_reset_dly_clks(0),
                             .rst_n_scheme(RstAssertAsyncDeassertSync));
  end

  // --------------------------------------------------------------------------
  // VIP 接口
  // --------------------------------------------------------------------------
  svt_axi_if      axi_if();
  svt_ahb_if      ahb_if();
  svt_apb_if      apb_if();

  // master sub-interface 的 virtual handle 集合，供 AXI WLAST checker 使用
  amba_axi_master_vif_bundle axi_mif_bundle;

  // 额外的 DUT 接口占位（详见 tb/if/dut_sideband_if.sv）
  dut_sideband_if sideband_if();

  // 时钟
  assign axi_if.common_aclk = sys_clk;
  assign ahb_if.hclk        = sys_clk;
  assign apb_if.pclk        = sys_clk;
  assign sideband_if.clk    = sys_clk;

  // 复位：AXI 需要接到每一个可能的 master/slave 端口
  generate
    for (genvar i = 0; i < `SVT_AXI_MAX_NUM_MASTERS; i++) begin : g_axi_rst_m
      assign axi_if.master_if[i].aresetn = sys_rst_n;
    end
    for (genvar i = 0; i < `SVT_AXI_MAX_NUM_SLAVES; i++) begin : g_axi_rst_s
      assign axi_if.slave_if[i].aresetn = sys_rst_n;
    end
  endgenerate

  assign ahb_if.hresetn     = sys_rst_n;
  assign apb_if.presetn     = sys_rst_n;
  assign sideband_if.rst_n  = sys_rst_n;

  // sideband 的 DUT 侧默认值（当前没有真实 DUT；接 DUT 时删掉这两行并接 DUT 输出）
  initial begin
    sideband_if.gpio_i = '0;
    sideband_if.irq    = '0;
  end

  // --------------------------------------------------------------------------
  // 无 DUT 自环
  // 接真实 DUT 时，用 dut_wrapper 替换这些 loopback 实例。
  // --------------------------------------------------------------------------
  axi_loopback u_axi_loopback (.axi_if(axi_if));
  ahb_loopback u_ahb_loopback (.ahb_if(ahb_if));
  apb_loopback u_apb_loopback (.apb_if(apb_if));

  // --------------------------------------------------------------------------
  // 波形输出
  //   WAVES=fsdb -> *.fsdb（默认，Verdi）
  //   WAVES=vcd  -> *.vcd
  //   WAVES=none -> 不生成
  // 文件名由 Makefile 通过 +WAVE_FILE=... 传入。
  // 当前 dump 整个 tb_top；接真实 DUT 后 DUT 内部信号也会包含在内。
  // --------------------------------------------------------------------------
`ifdef WAVE_FSDB
  string wave_file;
  initial begin
    if (!$value$plusargs("WAVE_FILE=%s", wave_file))
      wave_file = "waves.fsdb";
    $fsdbDumpfile(wave_file);
    $fsdbDumpvars(0, tb_top);
  end
`elsif WAVE_VCD
  string wave_file;
  initial begin
    if (!$value$plusargs("WAVE_FILE=%s", wave_file))
      wave_file = "waves.vcd";
    $dumpfile(wave_file);
    $dumpvars(0, tb_top);
  end
`endif

  // --------------------------------------------------------------------------
  // 把 vif 传给 UVM，并在 run_test() 前完成所有 config_db 配置
  // --------------------------------------------------------------------------
  initial begin
    uvm_config_db#(svt_axi_vif)::set(uvm_root::get(), "uvm_test_top.env", "axi_vif", axi_if);
    uvm_config_db#(svt_ahb_vif)::set(uvm_root::get(), "uvm_test_top.env", "ahb_vif", ahb_if);
    uvm_config_db#(svt_apb_vif)::set(uvm_root::get(), "uvm_test_top.env", "apb_vif", apb_if);

    axi_mif_bundle = amba_axi_master_vif_bundle::type_id::create("axi_mif_bundle");
    // 接口数组的索引在跨模块引用中必须是常量，因此这里显式列出当前上限 4 个端口。
    axi_mif_bundle.vif[0] = axi_if.master_if[0];
    axi_mif_bundle.vif[1] = axi_if.master_if[1];
    axi_mif_bundle.vif[2] = axi_if.master_if[2];
    axi_mif_bundle.vif[3] = axi_if.master_if[3];
    uvm_config_db#(amba_axi_master_vif_bundle)::set(
        uvm_root::get(), "uvm_test_top.env.axi_env",
        "axi_master_vif_bundle", axi_mif_bundle);

    // 时钟/复位接口，供 test 后续动态控制时钟/复位使用
    uvm_config_db#(virtual clk_rst_if)::set(
        uvm_root::get(), "uvm_test_top", "clk_rst_vif", u_clk_rst_if);

    // 额外 DUT 接口 agent 的 vif。

    // 例如当 cfg.set_aux_agent("sideband", "sideband_agent", 1) 时，
    // 该 agent 的实例路径为 uvm_test_top.env.aux_env.sideband。
    uvm_config_db#(virtual dut_sideband_if)::set(
        uvm_root::get(), "uvm_test_top.env.aux_env.sideband", "vif", sideband_if);

    run_test();
  end

endmodule
