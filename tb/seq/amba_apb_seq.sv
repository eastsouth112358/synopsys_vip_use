`ifndef GUARD_AMBA_APB_SEQ_SV
`define GUARD_AMBA_APB_SEQ_SV

// ============================================================================
// APB master 定向读写序列（APB3，32-bit）
// ============================================================================
class amba_apb_master_seq extends svt_apb_master_base_sequence;

  `uvm_object_utils(amba_apb_master_seq)

  bit [31:0] addr    = 32'h0000_0100;
  bit [31:0] wr_data = 32'hC000_0001;

  function new(string name = "amba_apb_master_seq");
    super.new(name);
  endfunction

  virtual task body();
    svt_apb_master_transaction wr, rd;

    `uvm_info("APB_SEQ", "start APB directed write/read", UVM_LOW)

    // ---------------- WRITE ----------------
    `uvm_create(wr)
    wr.cfg             = cfg;
    wr.xact_type       = svt_apb_transaction::WRITE;
    wr.address         = addr;
    wr.data            = wr_data;
    wr.num_wait_cycles = 3;

    `uvm_send(wr)
    get_response(rsp);
    `uvm_info("APB_SEQ", "APB WRITE completed", UVM_LOW)

    // ---------------- READ ----------------
    `uvm_create(rd)
    rd.cfg       = cfg;
    rd.xact_type = svt_apb_transaction::READ;
    rd.address   = addr;

    `uvm_send(rd)
    get_response(rsp);
    `uvm_info("APB_SEQ", "APB READ completed", UVM_LOW)

    `uvm_info("APB_SEQ", "APB directed write/read done", UVM_LOW)
  endtask

endclass

`endif // GUARD_AMBA_APB_SEQ_SV
