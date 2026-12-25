`ifndef GUARD_AMBA_AXI_SEQ_BASE_SV
`define GUARD_AMBA_AXI_SEQ_BASE_SV

// ============================================================================
// AXI master sequence 公共基类
//   - master_idx：当前 sequence 运行在哪个 master 上，用于 expected queue
//   - scb       ：amba_axi_scoreboard 句柄（由 axi_env 写入 config_db）
// ============================================================================
class amba_axi_seq_base extends svt_axi_master_base_sequence;

  `uvm_object_utils(amba_axi_seq_base)

  int master_idx = 0;
  amba_axi_scoreboard scb;

  function new(string name = "amba_axi_seq_base");
    super.new(name);
  endfunction

  virtual function void get_scb();
    if (!uvm_config_db#(amba_axi_scoreboard)::get(p_sequencer, "", "axi_scb", scb))
      `uvm_fatal("AXI_SEQ", "axi_scb handle not found in config_db")
  endfunction

  function bit scb_use_expected();
    return (scb != null && scb.scb_cfg != null &&
            scb.scb_cfg.enable && scb.scb_cfg.use_expected_queue);
  endfunction

endclass

`endif // GUARD_AMBA_AXI_SEQ_BASE_SV
