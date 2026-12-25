`ifndef GUARD_SIDEBAND_AGENT_SV
`define GUARD_SIDEBAND_AGENT_SV

// ============================================================================
// 通用 sideband 引脚 agent（示例/占位）
//
// 作用：
//   - 演示如何把一个非 AMBA 的 DUT 接口 agent 接入环境；
//   - 提供一个可以主动驱动 gpio_o 的 sequencer/driver，以及 monitor；
//   - 真正的 SPI/I2C/UART 等 agent 可以按同样的模式包装对应 VIP。
// ============================================================================

class sideband_item extends uvm_sequence_item;

  rand logic [15:0] gpio_o;
  logic      [15:0] gpio_i;
  logic      [15:0] irq;

  `uvm_object_utils_begin(sideband_item)
    `uvm_field_int(gpio_o, UVM_ALL_ON)
    `uvm_field_int(gpio_i, UVM_ALL_ON)
    `uvm_field_int(irq,    UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "sideband_item");
    super.new(name);
  endfunction

endclass

class sideband_sequencer extends uvm_sequencer #(sideband_item);

  `uvm_component_utils(sideband_sequencer)

  function new(string name = "sideband_sequencer", uvm_component parent = null);
    super.new(name, parent);
  endfunction

endclass

class sideband_driver extends uvm_driver #(sideband_item);

  `uvm_component_utils(sideband_driver)

  virtual dut_sideband_if vif;

  function new(string name = "sideband_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual dut_sideband_if)::get(this, "", "vif", vif))
      `uvm_fatal("SIDEBAND_DRV", "dut_sideband_if vif not found")
  endfunction

  virtual task run_phase(uvm_phase phase);
    vif.gpio_o <= '0;
    forever begin
      seq_item_port.get_next_item(req);
      @(posedge vif.clk);
      vif.gpio_o <= req.gpio_o;
      seq_item_port.item_done();
    end
  endtask

endclass

class sideband_monitor extends uvm_monitor;

  `uvm_component_utils(sideband_monitor)

  virtual dut_sideband_if vif;
  uvm_analysis_port #(sideband_item) ap;

  function new(string name = "sideband_monitor", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual dut_sideband_if)::get(this, "", "vif", vif))
      `uvm_fatal("SIDEBAND_MON", "dut_sideband_if vif not found")
    ap = new("ap", this);
  endfunction

  virtual task run_phase(uvm_phase phase);
    logic [15:0] last_gpio_i;
    logic [15:0] last_irq;
    bit        have_sample;

    forever begin
      @(posedge vif.clk);
      if (!vif.rst_n)
        continue;

      if (!have_sample || (vif.gpio_i !== last_gpio_i) || (vif.irq !== last_irq)) begin
        sideband_item item = sideband_item::type_id::create("item");
        item.gpio_i = vif.gpio_i;
        item.irq    = vif.irq;
        ap.write(item);
        last_gpio_i = vif.gpio_i;
        last_irq    = vif.irq;
        have_sample = 1;
      end
    end
  endtask

endclass

class sideband_agent extends dut_aux_agent_base;

  `uvm_component_utils(sideband_agent)

  sideband_sequencer sequencer;
  sideband_driver    driver;
  sideband_monitor   monitor;
  virtual dut_sideband_if vif;

  function new(string name = "sideband_agent", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(virtual dut_sideband_if)::get(this, "", "vif", vif))
      `uvm_fatal("SIDEBAND_AGT", "dut_sideband_if vif not found")

    // 显式转发给 driver/monitor，避免依赖 config_db 的层次继承
    uvm_config_db#(virtual dut_sideband_if)::set(this, "driver",  "vif", vif);
    uvm_config_db#(virtual dut_sideband_if)::set(this, "monitor", "vif", vif);

    sequencer = sideband_sequencer::type_id::create("sequencer", this);
    driver    = sideband_driver::type_id::create("driver", this);
    monitor   = sideband_monitor::type_id::create("monitor", this);

    seqr = sequencer;
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction

endclass

`endif // GUARD_SIDEBAND_AGENT_SV
