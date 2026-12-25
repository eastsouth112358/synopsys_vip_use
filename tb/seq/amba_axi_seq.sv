`ifndef GUARD_AMBA_AXI_SEQ_SV
`define GUARD_AMBA_AXI_SEQ_SV

// ============================================================================
// AXI master 定向读写序列（4 拍 INCR，32-bit）
// ============================================================================
class amba_axi_master_seq extends amba_axi_seq_base;

  `uvm_object_utils(amba_axi_master_seq)

  // 可由测试覆盖，用于多 master / 多 slave 场景
  bit [63:0] base_addr = 64'h0000_1000;
  bit [31:0] data_base = 32'hA000_0000;
  bit [3:0]  id        = 4'h1;

  function new(string name = "amba_axi_master_seq");
    super.new(name);
  endfunction

  virtual task body();
    svt_axi_master_transaction wr, rd;
    svt_configuration          base_cfg;

    `uvm_info("AXI_SEQ", "start AXI directed write/read", UVM_LOW)

    get_scb();

    p_sequencer.get_cfg(base_cfg);
    if (!$cast(cfg, base_cfg))
      `uvm_fatal("AXI_SEQ", "cfg cast to svt_axi_port_configuration failed")

    // ---------------- WRITE ----------------
    `uvm_create(wr)
    wr.port_cfg     = cfg;
    wr.xact_type    = svt_axi_transaction::WRITE;
    wr.addr         = base_addr;
    wr.id           = id;
    wr.burst_type   = svt_axi_transaction::INCR;
    wr.burst_size   = svt_axi_transaction::BURST_SIZE_32BIT;
    wr.burst_length = 4;
    wr.atomic_type  = svt_axi_transaction::NORMAL;

    wr.data         = new[wr.burst_length];
    wr.wstrb        = new[wr.burst_length];
    wr.data_user    = new[wr.burst_length];
    wr.wvalid_delay = new[wr.burst_length];
    foreach (wr.data[i]) begin
      wr.data[i]  = data_base + i;
      wr.wstrb[i] = 4'hf;
    end
    foreach (wr.wvalid_delay[i]) wr.wvalid_delay[i] = 0;

    if (scb_use_expected())
      scb.expect_write(master_idx, wr);
    `uvm_send(wr)
    get_response(rsp);
    if (rsp.bresp != svt_axi_transaction::OKAY)
      `uvm_error("AXI_SEQ", $sformatf("BRESP=%s", rsp.bresp.name()))

    // ---------------- READ ----------------
    `uvm_create(rd)
    rd.port_cfg     = cfg;
    rd.xact_type    = svt_axi_transaction::READ;
    rd.addr         = base_addr;
    rd.id           = id;
    rd.burst_type   = svt_axi_transaction::INCR;
    rd.burst_size   = svt_axi_transaction::BURST_SIZE_32BIT;
    rd.burst_length = 4;
    rd.data          = new[rd.burst_length];
    rd.rresp         = new[rd.burst_length];
    rd.data_user     = new[rd.burst_length];
    rd.rready_delay  = new[rd.burst_length];
    foreach (rd.rready_delay[i]) rd.rready_delay[i] = 0;

    if (scb_use_expected())
      scb.expect_read(master_idx, rd);
    `uvm_send(rd)
    get_response(rsp);

    foreach (rsp.data[i]) begin
      `uvm_info("AXI_SEQ", $sformatf("RDATA[%0d]=%08h RRESP=%s",
                i, rsp.data[i], rsp.rresp[i].name()), UVM_LOW)
      if (rsp.rresp[i] != svt_axi_transaction::OKAY)
        `uvm_error("AXI_SEQ", $sformatf("RRESP[%0d]=%s", i, rsp.rresp[i].name()))
      if (rsp.data[i][31:0] !== (data_base + i))
        `uvm_error("AXI_SEQ", $sformatf("RDATA[%0d] mismatch: got %08h expected %08h",
                   i, rsp.data[i][31:0], data_base + i))
    end

    `uvm_info("AXI_SEQ", "AXI directed write/read done", UVM_LOW)
  endtask

endclass

`endif // GUARD_AMBA_AXI_SEQ_SV
