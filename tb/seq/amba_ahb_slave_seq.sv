`ifndef GUARD_AMBA_AHB_SLAVE_SEQ_SV
`define GUARD_AMBA_AHB_SLAVE_SEQ_SV

// ============================================================================
// AHB slave 常驻内存响应序列
// ============================================================================
class amba_ahb_slave_mem_seq extends svt_ahb_slave_transaction_base_sequence;

  `uvm_object_utils(amba_ahb_slave_mem_seq)

  svt_ahb_slave_transaction req_resp;

  function new(string name = "amba_ahb_slave_mem_seq");
    super.new(name);
  endfunction

  virtual task body();
    integer           status;
    svt_configuration get_cfg;

    p_sequencer.get_cfg(get_cfg);
    if (!$cast(cfg, get_cfg))
      `uvm_fatal("AHB_SLAVE_SEQ", "cfg cast failed")

    forever begin
      p_sequencer.response_request_port.peek(req_resp);

      status = req_resp.randomize() with {
        num_wait_cycles == 0;
        response_type   == svt_ahb_slave_transaction::OKAY;
      };
      if (!status)
        `uvm_fatal("AHB_SLAVE_SEQ", "response randomize failed")

      if (req_resp.xact_type == svt_ahb_slave_transaction::WRITE)
        put_write_transaction_data_to_mem(req_resp);
      else
        get_read_data_from_mem_to_transaction(req_resp);

      $cast(req, req_resp);
      `uvm_send(req)
    end
  endtask

endclass

`endif // GUARD_AMBA_AHB_SLAVE_SEQ_SV
