`ifndef GUARD_TB_LOOPBACK_SV
`define GUARD_TB_LOOPBACK_SV

// ============================================================================
// 无 DUT 自环连接：VIP master 端口 <-> VIP slave 端口
//
// 说明：
//   - AXI：master[i] <-> slave[i] 成对连接，最多到接口数组上限。
//   - APB：一个 master 连接所有 slave 接口，通过 PSEL/地址选择。
//   - AHB：自环只连接 master[0]/slave[0]；多于一个 AHB master 时，
//     未连接端口只做 hgrant=0 处理。多 master AHB 需要接 DUT 或
//     AHB interconnect/arbiter，不能简单自环。
//
// 接真实 DUT 时，用 dut_wrapper 替换对应模块，把 VIP 接口接到 DUT 端口。
// ============================================================================

// ----------------------------------------------------------------------------
// AXI 自环：按 master/slave 索引成对连接
// ----------------------------------------------------------------------------
module axi_loopback (svt_axi_if axi_if);

  localparam int N_AXI_PORTS =
      (`SVT_AXI_MAX_NUM_MASTERS < `SVT_AXI_MAX_NUM_SLAVES) ?
       `SVT_AXI_MAX_NUM_MASTERS : `SVT_AXI_MAX_NUM_SLAVES;

  generate
    for (genvar i = 0; i < N_AXI_PORTS; i++) begin : g_axi_pair

      // AW channel
      assign axi_if.slave_if[i].awvalid  = axi_if.master_if[i].awvalid;
      assign axi_if.slave_if[i].awaddr   = axi_if.master_if[i].awaddr;
      assign axi_if.slave_if[i].awlen    = axi_if.master_if[i].awlen;
      assign axi_if.slave_if[i].awsize   = axi_if.master_if[i].awsize;
      assign axi_if.slave_if[i].awburst  = axi_if.master_if[i].awburst;
      assign axi_if.slave_if[i].awlock   = axi_if.master_if[i].awlock;
      assign axi_if.slave_if[i].awcache  = axi_if.master_if[i].awcache;
      assign axi_if.slave_if[i].awprot   = axi_if.master_if[i].awprot;
      assign axi_if.slave_if[i].awid     = axi_if.master_if[i].awid;
      assign axi_if.slave_if[i].awregion = axi_if.master_if[i].awregion;
      assign axi_if.slave_if[i].awqos    = axi_if.master_if[i].awqos;
      assign axi_if.slave_if[i].awuser   = axi_if.master_if[i].awuser;
      assign axi_if.master_if[i].awready = axi_if.slave_if[i].awready;

      // AR channel
      assign axi_if.slave_if[i].arvalid  = axi_if.master_if[i].arvalid;
      assign axi_if.slave_if[i].araddr   = axi_if.master_if[i].araddr;
      assign axi_if.slave_if[i].arlen    = axi_if.master_if[i].arlen;
      assign axi_if.slave_if[i].arsize   = axi_if.master_if[i].arsize;
      assign axi_if.slave_if[i].arburst  = axi_if.master_if[i].arburst;
      assign axi_if.slave_if[i].arlock   = axi_if.master_if[i].arlock;
      assign axi_if.slave_if[i].arcache  = axi_if.master_if[i].arcache;
      assign axi_if.slave_if[i].arprot   = axi_if.master_if[i].arprot;
      assign axi_if.slave_if[i].arid     = axi_if.master_if[i].arid;
      assign axi_if.slave_if[i].arregion = axi_if.master_if[i].arregion;
      assign axi_if.slave_if[i].arqos    = axi_if.master_if[i].arqos;
      assign axi_if.slave_if[i].aruser   = axi_if.master_if[i].aruser;
      assign axi_if.master_if[i].arready = axi_if.slave_if[i].arready;

      // W channel
      assign axi_if.slave_if[i].wvalid   = axi_if.master_if[i].wvalid;
      assign axi_if.slave_if[i].wlast    = axi_if.master_if[i].wlast;
      assign axi_if.slave_if[i].wdata    = axi_if.master_if[i].wdata;
      assign axi_if.slave_if[i].wstrb    = axi_if.master_if[i].wstrb;
      assign axi_if.slave_if[i].wid      = axi_if.master_if[i].wid;
      assign axi_if.slave_if[i].wuser    = axi_if.master_if[i].wuser;
      assign axi_if.master_if[i].wready  = axi_if.slave_if[i].wready;

      // R channel
      assign axi_if.master_if[i].rvalid  = axi_if.slave_if[i].rvalid;
      assign axi_if.master_if[i].rlast   = axi_if.slave_if[i].rlast;
      assign axi_if.master_if[i].rdata   = axi_if.slave_if[i].rdata;
      assign axi_if.master_if[i].rresp   = axi_if.slave_if[i].rresp;
      assign axi_if.master_if[i].rid     = axi_if.slave_if[i].rid;
      assign axi_if.master_if[i].ruser   = axi_if.slave_if[i].ruser;
      assign axi_if.slave_if[i].rready   = axi_if.master_if[i].rready;

      // B channel
      assign axi_if.master_if[i].bvalid  = axi_if.slave_if[i].bvalid;
      assign axi_if.master_if[i].bresp   = axi_if.slave_if[i].bresp;
      assign axi_if.master_if[i].bid     = axi_if.slave_if[i].bid;
      assign axi_if.master_if[i].buser   = axi_if.slave_if[i].buser;
      assign axi_if.slave_if[i].bready   = axi_if.master_if[i].bready;

    end
  endgenerate

endmodule

// ----------------------------------------------------------------------------
// AHB-Lite 显式点对点自环：master[i] <-> slave[i]
// 依赖编译宏 SVT_AHB_DISABLE_IMPLICIT_BUS_CONNECTION，接口提供独立的
// master_if/slave_if 信号，不再依赖顶层共享 bus 信号。
// ----------------------------------------------------------------------------
module ahb_loopback (svt_ahb_if ahb_if);

  localparam int N_AHB_PORTS =
      (`SVT_AHB_MAX_NUM_MASTERS < `SVT_AHB_MAX_NUM_SLAVES) ?
       `SVT_AHB_MAX_NUM_MASTERS : `SVT_AHB_MAX_NUM_SLAVES;

  generate
    for (genvar i = 0; i < N_AHB_PORTS; i++) begin : g_ahb_pair

      // master -> slave
      assign ahb_if.slave_if[i].haddr    = ahb_if.master_if[i].haddr;
      assign ahb_if.slave_if[i].htrans   = ahb_if.master_if[i].htrans;
      assign ahb_if.slave_if[i].hwrite   = ahb_if.master_if[i].hwrite;
      assign ahb_if.slave_if[i].hsize    = ahb_if.master_if[i].hsize;
      assign ahb_if.slave_if[i].hburst   = ahb_if.master_if[i].hburst;
      assign ahb_if.slave_if[i].hprot    = ahb_if.master_if[i].hprot;
      assign ahb_if.slave_if[i].hwdata   = ahb_if.master_if[i].hwdata;
      assign ahb_if.slave_if[i].hnonsec  = ahb_if.master_if[i].hnonsec;
      assign ahb_if.slave_if[i].control_huser = ahb_if.master_if[i].control_huser;
      assign ahb_if.slave_if[i].hwdata_huser  = ahb_if.master_if[i].hwdata_huser;

      // 单 slave 总线上的选择/仲裁信号
      assign ahb_if.slave_if[i].hsel      = 1'b1;
      assign ahb_if.slave_if[i].hmaster   = '0;
      assign ahb_if.slave_if[i].hmastlock = 1'b0;
      assign ahb_if.slave_if[i].hready_in = ahb_if.slave_if[i].hready;

      // slave -> master
      assign ahb_if.master_if[i].hgrant  = 1'b1;
      assign ahb_if.master_if[i].hrdata  = ahb_if.slave_if[i].hrdata;
      assign ahb_if.master_if[i].hready  = ahb_if.slave_if[i].hready;
      assign ahb_if.master_if[i].hresp   = ahb_if.slave_if[i].hresp;
      assign ahb_if.master_if[i].hrdata_huser = ahb_if.slave_if[i].hrdata_huser;

    end
  endgenerate

endmodule

// ----------------------------------------------------------------------------
// APB 自环：master 连接所有 slave 接口
// ----------------------------------------------------------------------------
module apb_loopback (svt_apb_if apb_if);

  generate
    for (genvar i = 0; i < `SVT_APB_MAX_NUM_SLAVES; i++) begin : g_apb_slave

      // 时钟/复位
      assign apb_if.slave_if[i].pclk    = apb_if.pclk;
      assign apb_if.slave_if[i].presetn = apb_if.presetn;

      // master -> slave
      assign apb_if.slave_if[i].psel    = apb_if.psel[i];
      assign apb_if.slave_if[i].penable = apb_if.penable;
      assign apb_if.slave_if[i].pwrite  = apb_if.pwrite;
      assign apb_if.slave_if[i].paddr   = apb_if.paddr;
      assign apb_if.slave_if[i].pwdata  = apb_if.pwdata;
      assign apb_if.slave_if[i].pstrb   = apb_if.pstrb;
      assign apb_if.slave_if[i].pprot   = apb_if.pprot;
      assign apb_if.slave_if[i].control_puser = apb_if.control_puser;

      // slave -> master
      assign apb_if.prdata[i]  = apb_if.slave_if[i].prdata;
      assign apb_if.pready[i]  = apb_if.slave_if[i].pready;
      assign apb_if.pslverr[i] = apb_if.slave_if[i].pslverr;

    end
  endgenerate

endmodule

`endif // GUARD_TB_LOOPBACK_SV
