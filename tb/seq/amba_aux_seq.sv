`ifndef GUARD_AMBA_AUX_SEQ_SV
`define GUARD_AMBA_AUX_SEQ_SV

// ============================================================================
// sideband 示例序列：驱动一组 GPIO 输出
// ============================================================================
class amba_sideband_seq extends uvm_sequence #(sideband_item);

  `uvm_object_utils(amba_sideband_seq)

  bit [15:0] pattern = 16'hA5A5;

  function new(string name = "amba_sideband_seq");
    super.new(name);
  endfunction

  virtual task body();
    sideband_item item;

    `uvm_info("AUX_SEQ", $sformatf("drive gpio_o = 0x%04h", pattern), UVM_LOW)

    item = sideband_item::type_id::create("item");
    start_item(item);
    item.gpio_o = pattern;
    finish_item(item);
  endtask

endclass

`endif // GUARD_AMBA_AUX_SEQ_SV
