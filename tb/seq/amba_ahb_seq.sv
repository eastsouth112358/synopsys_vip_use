`ifndef GUARD_AMBA_AHB_SEQ_SV
`define GUARD_AMBA_AHB_SEQ_SV

// ============================================================================
// AHB master 定向读写序列（INCR4，32-bit）
// ============================================================================
class amba_ahb_master_seq extends svt_ahb_master_transaction_base_sequence;

  `uvm_object_utils(amba_ahb_master_seq)

  bit [31:0] addr      = 32'h0000_0100;
  bit [31:0] data_base = 32'hB000_0000;

  function new(string name = "amba_ahb_master_seq");
    super.new(name);
  endfunction

  virtual task body();
    svt_ahb_master_transaction wr, rd;
    svt_configuration           base_cfg;

    `uvm_info("AHB_SEQ", "start AHB directed write/read", UVM_LOW)

    p_sequencer.get_cfg(base_cfg);
    if (!$cast(cfg, base_cfg))
      `uvm_fatal("AHB_SEQ", "cfg cast to svt_ahb_port_configuration failed")

    // ---------------- WRITE ----------------
    `uvm_create(wr)
    wr.cfg = cfg;

`ifndef SVT_UVM_1800_2_2017_OR_HIGHER
    `uvm_rand_send_with (wr, {
      wr.xact_type  == svt_ahb_transaction::WRITE;
      wr.addr       == local::addr;
      wr.burst_type == svt_ahb_transaction::INCR4;
      wr.burst_size == svt_ahb_transaction::BURST_SIZE_32BIT;
      foreach (wr.data[i]) {
        wr.data[i] == (local::data_base + i);
      }
    })
`else
    `uvm_rand_send (wr,, {
      wr.xact_type  == svt_ahb_transaction::WRITE;
      wr.addr       == local::addr;
      wr.burst_type == svt_ahb_transaction::INCR4;
      wr.burst_size == svt_ahb_transaction::BURST_SIZE_32BIT;
      foreach (wr.data[i]) {
        wr.data[i] == (local::data_base + i);
      }
    })
`endif

    get_response(rsp);
    `uvm_info("AHB_SEQ", "AHB WRITE completed", UVM_LOW)

    // ---------------- READ ----------------
    `uvm_create(rd)
    rd.cfg = cfg;

`ifndef SVT_UVM_1800_2_2017_OR_HIGHER
    `uvm_rand_send_with (rd, {
      rd.xact_type  == svt_ahb_transaction::READ;
      rd.addr       == local::addr;
      rd.burst_type == svt_ahb_transaction::INCR4;
      rd.burst_size == svt_ahb_transaction::BURST_SIZE_32BIT;
    })
`else
    `uvm_rand_send (rd,, {
      rd.xact_type  == svt_ahb_transaction::READ;
      rd.addr       == local::addr;
      rd.burst_type == svt_ahb_transaction::INCR4;
      rd.burst_size == svt_ahb_transaction::BURST_SIZE_32BIT;
    })
`endif

    get_response(rsp);
    `uvm_info("AHB_SEQ", "AHB READ completed", UVM_LOW)

    `uvm_info("AHB_SEQ", "AHB directed write/read done", UVM_LOW)
  endtask

endclass

`endif // GUARD_AMBA_AHB_SEQ_SV
