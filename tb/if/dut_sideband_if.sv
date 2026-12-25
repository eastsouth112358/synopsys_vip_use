`ifndef GUARD_DUT_SIDEBAND_IF_SV
`define GUARD_DUT_SIDEBAND_IF_SV

// ============================================================================
// 通用 DUT sideband 接口占位。
// 用来验证/演示“其他 DUT 接口 agent”的扩展机制；不是某个具体协议。
// 后续接 SPI/I2C/UART/GPIO 等接口时，可按同样方式新增 interface + agent，
// 并通过 amba_env_cfg::set_aux_agent() 启用。
// ============================================================================
interface dut_sideband_if;

  logic        clk;
  logic        rst_n;

  // agent -> DUT
  logic [15:0] gpio_o;

  // DUT -> agent
  logic [15:0] gpio_i;
  logic [15:0] irq;

endinterface

`endif // GUARD_DUT_SIDEBAND_IF_SV
