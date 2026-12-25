`ifndef GUARD_AMBA_VSEQUENCER_SV
`define GUARD_AMBA_VSEQUENCER_SV

// ============================================================================
// 顶层虚拟 sequencer
//
// 保存各协议 master/slave sequencer 的句柄。各协议支持多个端口，
// 因此用队列保存；APB master 固定为 1 个。
// aux_seqr 保存其他 DUT 接口 agent 的 sequencer。
// ============================================================================
class amba_vsequencer extends uvm_sequencer;

  `uvm_component_utils(amba_vsequencer)

  uvm_sequencer_base axi_master_seqr[$];
  uvm_sequencer_base axi_slave_seqr[$];
  uvm_sequencer_base ahb_master_seqr[$];
  uvm_sequencer_base ahb_slave_seqr[$];
  uvm_sequencer_base apb_master_seqr;
  uvm_sequencer_base apb_slave_seqr[$];

  // 按 agent 名字（如 "sideband"、"spi"）索引
  uvm_sequencer_base aux_seqr[string];

  function new(string name = "amba_vsequencer", uvm_component parent = null);
    super.new(name, parent);
  endfunction

endclass

`endif // GUARD_AMBA_VSEQUENCER_SV
