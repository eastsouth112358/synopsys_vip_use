`ifndef GUARD_AMBA_AXI_SLAVE_ERR_SEQ_SV
`define GUARD_AMBA_AXI_SLAVE_ERR_SEQ_SV

// ============================================================================
// AXI slave error-response sequence
//
// 用于验证 scoreboard 的“错误响应不更新参考 memory”行为：
//   - 所有写事务都返回 SLVERR，且不更新 slave memory；
//   - 读事务正常从 slave memory 返回数据（因此读到的是初始值）。
//
// 这是测试用的窄用途 slave sequence，不是通用 slave 模型。
// ============================================================================
class amba_axi_slave_err_seq extends svt_axi_slave_base_sequence;

  `uvm_object_utils(amba_axi_slave_err_seq)

  function new(string name = "amba_axi_slave_err_seq");
    super.new(name);
  endfunction

  virtual task body();
    svt_axi_slave_transaction req_resp;

    sink_responses();
    instantiate_axi_slave_mem();

    forever begin
      p_sequencer.response_request_port.peek(req_resp);

      // 只随机响应属性；请求字段（addr/len/size 等）保持不变。
      if (!req_resp.randomize() with {
            bresp == svt_axi_transaction::OKAY;
            foreach (rresp[i]) rresp[i] == svt_axi_transaction::OKAY;
          })
        `uvm_fatal("AXI_ERR_SEQ", "slave response randomize failed")

      if (req_resp.get_transmitted_channel() == svt_axi_transaction::WRITE) begin
        // 写响应置为 SLVERR，并且不调用 put_write_transaction_data_to_mem()。
        req_resp.bresp = svt_axi_transaction::SLVERR;
      end
      else begin
        get_read_data_from_mem_to_transaction(req_resp);
      end

      $cast(req, req_resp);
      `uvm_send(req)
    end
  endtask

endclass

`endif // GUARD_AMBA_AXI_SLAVE_ERR_SEQ_SV
