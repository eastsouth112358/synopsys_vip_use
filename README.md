# Synopsys AMBA VIP UVM Testbench

基于 Synopsys AMBA SVT VIP 的 **AXI4 / AHB-Lite / APB3** UVM 验证环境。

默认使用 VIP 自环（VIP master <-> VIP slave）跑通编译、读写和 scoreboard；接真实 DUT 时，把自环连接替换成 DUT 连接即可。AXI 侧带有一个基于 monitor analysis port 的 scoreboard，支持随机写/读、逐字段比对、WSTRB/WLAST/ARSIZE 检查、参考 memory 和错误响应检查。

本仓库包含 `tb/` 环境代码和本 README。Synopsys VIP 本身不包含在仓库里，需要在本机安装并配置路径。

## 1. 目录结构

```text
tb/
├── cfg/
│   ├── vip_path.mk              # VIP 安装路径（移植时主要改这里）
│   └── tool.mk                  # VCS/UVM/波形/DUT 源文件选项
├── env/
│   ├── amba_env_cfg.sv          # 各协议、端口数量、scoreboard 配置
│   ├── amba_env.sv              # 顶层 env
│   ├── amba_axi_env.sv          # AXI env 和 scoreboard 连接
│   ├── amba_axi_scoreboard.sv   # AXI scoreboard / WLAST checker
│   ├── amba_ahb_env.sv
│   ├── amba_apb_env.sv
│   ├── amba_vsequencer.sv
│   └── aux_agents/              # 其他 DUT 接口 agent 的扩展示例
├── seq/
│   ├── amba_axi_seq_base.sv
│   ├── amba_axi_seq.sv
│   ├── amba_axi_rand_seq.sv     # 随机写 + 重叠读 + 随机读
│   ├── amba_ahb_seq.sv
│   ├── amba_apb_seq.sv
│   └── ...
├── tests/
│   ├── amba_base_test.sv        # 测试基类
│   ├── amba_smoke_tests.sv      # smoke / 多端口测试
│   └── amba_axi_scb_tests.sv    # AXI scoreboard 随机/错误响应测试
├── top/
│   ├── tb_top.sv                # 时钟复位、VIP 接口、run_test
│   └── tb_loopback.sv           # 自环连接
├── if/
│   ├── clk_rst_if.sv            # OpenTitan 时钟/复位接口
│   ├── common_ifs_pkg.sv
│   └── dut_sideband_if.sv       # 额外 DUT 接口示例
├── include/
│   ├── dv_macros.svh
│   └── svt_*_user_defines.svi   # 端口数量/位宽上限
├── sim/
│   ├── Makefile                 # 编译/仿真/回归入口
│   ├── scripts/
│   │   ├── check_vip.sh
│   │   └── gen_axi_mem_init.py  # 生成 AXI 初始 memory 镜像
│   └── axi_mem_init.txt         # AXI 初始 memory 镜像
└── tb_pkg.sv                    # package include 汇总
```

## 2. 环境准备

已验证环境：

- VCS `O-2018.09-SP2`
- UVM `1.2`
- Synopsys AMBA VIP `R-2020.12`
- Verdi `O-2018.09-SP2`（生成 FSDB 时需要）

需要的环境变量/工具：

```bash
export DESIGNWARE_HOME=/home/synopsys/vc_vip   # 含 vip/svt 的安装根目录
export VERDI_HOME=/home/synopsys/verdi/Verdi_O-2018.09-SP2
which vcs
```

- `DESIGNWARE_HOME` 用于默认推导 VIP 路径。
- `VERDI_HOME` 仅在使用默认 FSDB 波形时需要；没有 Verdi 可用 `WAVES=vcd`。
- `vcs`（以及需要 FSDB 时的 `verdi`）需要在 `PATH` 中；Synopsys VIP 需要有效 license。
- 重新生成 `axi_mem_init.txt` 需要 Python 3（`make gen_mem` / `make run` / `make regress` 的依赖目标会调用 `python3`）。
- 如果 VCS/UVM 版本不同，在 `tb/cfg/tool.mk` 中调整 `VCS`、`UVM_VERSION` 等选项。

## 3. 运行仿真

所有 make 命令在 `tb/sim` 目录执行：

```bash
cd tb/sim

make vip_info                       # 检查 VIP 路径和关键文件
make comp                           # 编译 VIP + TB，生成 simv
make run TEST=amba_smoke_test       # 跑单个测试
make run TEST=axi_smoke_test SEED=2
make regress                        # 跑全部回归
```

### 3.1 Makefile 常用目标

| 目标 | 说明 |
|---|---|
| `make comp` | 编译；默认生成 FSDB（`WAVES=fsdb`） |
| `make comp WAVES=vcd` | 没有 Verdi 时用 VCD 波形 |
| `make comp WAVES=none` | 不生成波形 |
| `make comp DUT_SRCS="/path/to/dut/*.sv"` | 编译时加入 DUT RTL 文件 |
| `make run TEST=<name> [SEED=1]` | 跑单个测试，生成 `<TEST>_<SEED>.fsdb` |
| `make regress` | 跑全部回归，每个测试生成 `<TEST>.fsdb` |
| `make gen_mem` | 重新生成 `axi_mem_init.txt` |
| `make clean` | 清理编译、日志、波形等生成物 |
| `make help` | 查看用法 |

常用参数：

```bash
make run TEST=axi_smoke_test SEED=1 VERBOSITY=UVM_MEDIUM
make comp DEBUG=1                       # 增加调试访问选项
```

### 3.2 测试列表

`make regress` 当前包含 11 个测试：

- `axi_smoke_test`
- `ahb_smoke_test`
- `apb_smoke_test`
- `amba_smoke_test`
- `axi_multi_master_test`
- `ahb_multi_master_test`
- `apb_multi_slave_test`
- `axi_rand_single_test`
- `axi_rand_scoreboard_test`
- `axi_rand_error_resp_test`
- `aux_smoke_test`

其中：

- `axi_rand_single_test`：单 master 随机写 + 重叠读 + 随机读。
- `axi_rand_scoreboard_test`：2 master 并发随机读写。
- `axi_rand_error_resp_test`：写返回 `SLVERR`，验证错误响应不更新参考 memory。
- `aux_smoke_test`：演示额外接口 agent 扩展机制。

### 3.3 日志、波形和通过标准

- 编译日志：`tb/sim/comp.log`
- 单测日志：`tb/sim/<TEST>_<SEED>.log`
- 回归日志：`tb/sim/regress.log`
- 波形：`tb/sim/*.fsdb` 或 `*.vcd`

通过判据：

1. 日志中出现 `TEST PASSED`；
2. 日志中 `UVM_ERROR : 0` 且 `UVM_FATAL : 0`。

`make regress` 会在每个测试日志中查找 `TEST PASSED`，输出 `PASS <test>` 或 `FAIL <test>`。

### 3.4 AXI 初始 memory 文件

`axi_mem_init.txt` 是 AXI slave memory 和 AXI scoreboard 参考 memory 的初始镜像，覆盖：

- `0x0000_1000 .. 0x0000_1FFF`
- `0x8000_1000 .. 0x8000_1FFF`

生成脚本：

```bash
make gen_mem
# 或指定 seed：
make gen_mem MEM_INIT_SEED=123
```

`make run` / `make regress` 会自动确保该文件存在。该文件也会被加载到所有 AXI `axi_mem[]` 和 scoreboard 的独立参考 memory。

## 4. 修改 VIP 安装路径

移植到其他虚拟机时，通常只需要修改 `tb/cfg/vip_path.mk`（或通过命令行/环境变量覆盖）。

### 4.1 优先级

`VIP_HOME` 的优先级：

1. make 命令行：`make comp VIP_HOME=/path/to/vip/svt`
2. 环境变量：`export AMBA_VIP_HOME=/path/to/vip/svt`
3. 默认值：`$(DESIGNWARE_HOME)/vip/svt`

### 4.2 常用命令

```bash
# 方式一：命令行指定
make comp VIP_HOME=/home/synopsys/vc_vip/vip/svt

# 方式二：环境变量
export AMBA_VIP_HOME=/home/synopsys/vc_vip/vip/svt
make comp

# 指定 VIP 版本目录（默认是 latest）
make comp AMBA_VIP_VERSION=R-2020.12

# 目录布局不是 <root>/vip/svt 时，显式指定 DESIGNWARE_INCDIR
make comp DESIGNWARE_INCDIR=/opt/synopsys/designware
```

脚本 `tb/sim/scripts/check_vip.sh` 会检查：

- `VIP_HOME` 下的 `amba_svt/`、`common/` 目录；
- 需要的 package/interface 文件是否存在；
- `DESIGNWARE_INCDIR` 是否能指向 VIP 的 include 路径。

先运行：

```bash
make vip_info
```

如果提示 `WAVES=fsdb requires VERDI_HOME`，设置 `VERDI_HOME`，或者改用 `WAVES=vcd`。

## 5. 新增 Case

### 5.1 新增一个 test

在 `tb/tests/` 下新建一个测试类，继承 `amba_base_test`，覆盖：

- `configure_env(cfg)`：配置启用的协议、端口数量和 VIP 角色；
- `run_scenario()`：真正启动 sequence 的位置。

示例 `tb/tests/my_axi_test.sv`：

```systemverilog
class my_axi_test extends amba_base_test;

  `uvm_component_utils(my_axi_test)

  function new(string name = "my_axi_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_env(amba_env_cfg cfg);
    cfg.enable_axi = 1;
    cfg.enable_ahb = 0;
    cfg.enable_apb = 0;
    cfg.set_axi_ports(1, 1);
  endfunction

  virtual task run_scenario();
    amba_axi_master_seq seq;

    seq = amba_axi_master_seq::type_id::create("seq");
    seq.master_idx = 0;
    seq.base_addr  = 64'h0000_1000;
    seq.data_base  = 32'hA000_0000;
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);

    #100ns;
    check_mem_word(axi_mem[0], 64'h1000, 32'hA000_0000, "MY");
  endtask

endclass
```

然后：

1. 在 `tb/tb_pkg.sv` 的 package 中增加 include：

```systemverilog
`include "tests/my_axi_test.sv"
```

2. 如果希望进入回归，把测试名加到 `tb/sim/Makefile` 的 `REGRESS_TESTS`：

```make
REGRESS_TESTS ?= ... my_axi_test
```

3. 运行：

```bash
cd tb/sim
make run TEST=my_axi_test
```

### 5.2 随机 AXI 测试

已有 `amba_axi_rand_seq` 可直接用：

```systemverilog
amba_axi_rand_seq seq;
seq = amba_axi_rand_seq::type_id::create("rand_seq");
seq.master_idx     = 0;
seq.region_base    = 64'h0000_1000;
seq.num_iterations = 2;
seq.start(env.axi_env.axi_system_env.master[0].sequencer);
```

随机序列每轮会做：

1. 随机写；
2. 读地址从写范围末尾附近开始，覆盖部分已写地址，并读到未写地址的初始值；
3. 再随机一笔任意 burst 类型的读。

### 5.3 新增 AXI master sequence

如果需要自定义 AXI master 激励：

- 继承 `amba_axi_seq_base`；
- 设置 `master_idx`；
- 在 `body()` 中调用 `get_scb()`；
- 在 `uvm_send()` 之前调用 `scb.expect_write(master_idx, wr)` / `scb.expect_read(master_idx, rd)`，让 scoreboard 做逐字段比对；
- 如果只想做参考 memory 检查，把 `cfg.axi_scb_cfg.use_expected_queue = 0`。

### 5.4 新增 slave 响应 sequence

如果需要自定义 slave 响应，继承 `svt_axi_slave_base_sequence`，并在测试中覆盖：

```systemverilog
virtual function uvm_object_wrapper get_axi_slave_default_seq();
  return my_slave_seq::type_id::get();
endfunction
```

参考测试专用实现：`tb/seq/amba_axi_slave_err_seq.sv`（所有写返回 SLVERR，且不写 memory）。

### 5.5 端口数量和 AXI scoreboard 配置

```systemverilog
cfg.set_axi_ports(2, 2);       // 2 master + 2 slave
cfg.set_ahb_ports(2, 2);
cfg.set_apb_ports(2);
```

AXI scoreboard 字段比对开关在 `cfg.axi_scb_cfg`：

```systemverilog
cfg.axi_scb_cfg.check_wstrb  = 0; // 跳过 WSTRB 比对
cfg.axi_scb_cfg.check_id     = 0; // 跳过 ID 比对
cfg.axi_scb_cfg.check_4k     = 0; // 跳过 4KB 边界检查
cfg.axi_scb_cfg.check_resp   = 0; // 允许预期错误响应
```

完整开关见 `tb/env/amba_axi_scoreboard.sv` 中的 `amba_axi_scb_cfg`。

### 5.6 AXI scoreboard 数据流

当前 AXI scoreboard 采用“monitor 直连 + 队列 + `run_phase` 比对”的结构：

```text
VIP master monitor[i].item_observed_port
        │  analysis port
        ▼
scoreboard mX_imp  (m0_imp ~ m3_imp)
        │
        ▼
write_mX()  ── clone + 带 master_idx 入队，不做比对
        │
        ▼
obs_mbx
        │
        ▼
scoreboard.run_phase  ── 出队并分派
        │
        ├─ handle_write()
        └─ handle_read()
                │
                └─ 逐字段/逐字节比对、更新参考 memory
```

说明：

- `amba_axi_env` 在 `connect_phase` 中把 VIP master monitor 的 `item_observed_port` 直接连接到 `scb.m0_imp` ~ `scb.m3_imp`；
- 由于一个 `uvm_analysis_imp` 只能绑定一个 provider，最多 4 个 master 使用 4 个独立 imp；未使用的 master 不创建 imp；
- `write_m0()` ~ `write_m3()` 只调用 `enqueue_obs()` 做 clone 和入队，不执行任何比对；
- `run_phase` 从 `obs_mbx` 取事务并调用 `process_obs()`，再由 `handle_write()` / `handle_read()` 执行原来的比对逻辑；
- `check_phase` 在检查期望队列残留之前，会先排空 `obs_mbx` 中剩余的事务，避免结束时漏比对；
- `expect_write()` / `expect_read()`、参考 memory、各类检查开关和错误响应规则保持不变。

## 6. 集成 DUT

当前 `tb/top/tb_top.sv` 实例化的是自环模块：

```systemverilog
axi_loopback u_axi_loopback (.axi_if(axi_if));
ahb_loopback u_ahb_loopback (.ahb_if(ahb_if));
apb_loopback u_apb_loopback (.apb_if(apb_if));
```

接入 DUT 的核心步骤：

1. 编译 DUT RTL；
2. 在 `tb_top.sv` 中实例化 DUT，删掉/注释对应的 loopback 实例；
3. 把 DUT 端口连到对应的 VIP interface；
4. 在 `configure_env` 中设置 VIP master/slave 的 active/passive 和端口数量；
5. 选择正确的测试或 sequence。

### 6.1 把 DUT 源文件加入编译

方式一，命令行：

```bash
make comp DUT_SRCS="/path/to/dut/*.sv /path/to/dut/dut.f"
```

方式二，在 `tb/cfg/tool.mk` 中设置：

```make
DUT_SRCS ?= /path/to/dut/*.sv /path/to/dut/dut.f
```

如果 DUT 还需要额外的 include 路径，在 `tb/cfg/tool.mk` 的 `VCS_OPTS` 中追加 `+incdir+...`。

### 6.2 时钟和复位

`tb_top.sv` 使用 OpenTitan `clk_rst_if` 生成：

- `sys_clk`
- `sys_rst_n`

DUT 必须使用这两个时钟/复位，或者修改 `tb_top.sv` 中 `CLK_FREQ_MHZ` / `RESET_CLKS` 参数。默认：

```systemverilog
parameter int unsigned CLK_FREQ_MHZ = 100;
parameter int unsigned RESET_CLKS   = 20;
```

### 6.3 DUT 作为 AXI slave（VIP master 驱动 DUT）

- VIP master 保持 active：`cfg.axi_cfg.master_cfg[i].is_active = 1`；
- DUT 接到 `axi_if.master_if[i]` 对应的 AW/W/B/AR/R 信号；
- 删除/注释 `axi_loopback`；
- `amba_axi_master_seq` 或 `amba_axi_rand_seq` 会产生激励；
- AXI scoreboard 的 master monitor 能看到 VIP master 事务，可直接工作；
- VIP slave 端口可以不连接；它的默认 memory sequence 不会收到事务。如果希望彻底关闭，可在测试中按需修改 base test 的 `default_sequence` 配置。

示例（只列出部分信号，其余 AXI 通道按 DUT 端口补齐）：

```systemverilog
// tb_top.sv 中删除 axi_loopback 后：
dut u_dut (
  .aclk    (sys_clk),
  .aresetn (sys_rst_n),

  .awvalid (axi_if.master_if[0].awvalid),
  .awready (axi_if.master_if[0].awready),
  .awaddr  (axi_if.master_if[0].awaddr),
  .awlen   (axi_if.master_if[0].awlen),
  .awsize  (axi_if.master_if[0].awsize),
  .awburst (axi_if.master_if[0].awburst),
  .awid    (axi_if.master_if[0].awid),

  .wvalid  (axi_if.master_if[0].wvalid),
  .wready  (axi_if.master_if[0].wready),
  .wdata   (axi_if.master_if[0].wdata),
  .wstrb   (axi_if.master_if[0].wstrb),
  .wlast   (axi_if.master_if[0].wlast),

  .bvalid  (axi_if.master_if[0].bvalid),
  .bready  (axi_if.master_if[0].bready),
  .bresp   (axi_if.master_if[0].bresp),

  .arvalid (axi_if.master_if[0].arvalid),
  .arready (axi_if.master_if[0].arready),
  .araddr  (axi_if.master_if[0].araddr),
  .arlen   (axi_if.master_if[0].arlen),
  .arsize  (axi_if.master_if[0].arsize),
  .arburst (axi_if.master_if[0].arburst),
  .arid    (axi_if.master_if[0].arid),

  .rvalid  (axi_if.master_if[0].rvalid),
  .rready  (axi_if.master_if[0].rready),
  .rdata   (axi_if.master_if[0].rdata),
  .rresp   (axi_if.master_if[0].rresp),
  .rlast   (axi_if.master_if[0].rlast)
);
```

### 6.4 DUT 作为 AXI master（VIP slave 响应 DUT）

- VIP slave 保持 active：`cfg.axi_cfg.slave_cfg[j].is_active = 1`；
- DUT 接到 `axi_if.slave_if[j]` 对应的 AXI 通道信号；
- VIP master 设为 passive 或不启动 master sequence；
- VIP slave 会从 `svt_mem` 返回读数据，并把 DUT 写入的数据写入 `svt_mem`；
- 测试里可以直接 `check_mem_word(axi_mem[j], ...)` 检查 DUT 写入结果。

示例：

```systemverilog
virtual function void configure_env(amba_env_cfg cfg);
  cfg.enable_axi = 1;
  cfg.enable_ahb = 0;
  cfg.enable_apb = 0;
  cfg.set_axi_ports(1, 1);
  cfg.axi_cfg.master_cfg[0].is_active = 0; // DUT 驱动，VIP master 不驱动
  cfg.axi_cfg.slave_cfg[0].is_active  = 1; // VIP slave 响应 DUT
endfunction
```

**AXI scoreboard 说明：** 当前 scoreboard 连接的是 `axi_system_env.master[i].monitor.item_observed_port`，适用于 VIP master 驱动 DUT slave 的场景。如果 DUT 作为 master 驱动 VIP slave，默认 master monitor 不会看到 DUT 事务；此时需要：

- 临时关闭 scoreboard：`cfg.axi_scb_cfg.enable = 0`，只使用 `svt_mem` 检查；或者
- 改造 `tb/env/amba_axi_env.sv`，把 scoreboard 的输入 imp 接到 `slave[j].monitor.item_observed_port`，并在测试中按 slave 侧补充期望事务。

### 6.5 AHB / APB 接入 DUT

- AHB 使用显式点对点连接（编译时已定义 `SVT_AHB_DISABLE_IMPLICIT_BUS_CONNECTION`）：
  - 删除 `ahb_loopback`；
  - DUT 作为 AHB slave：接到 `ahb_if.master_if[i]`；
  - DUT 作为 AHB master：接到 `ahb_if.slave_if[i]`；
  - 多 master 配置自动设置 `ahb_lite_multilayer=1`。
- APB：
  - 删除 `apb_loopback`；
  - 将 DUT 的 APB 端口接到 `apb_if` 的 `psel/penable/pwrite/paddr/pwdata/pstrb/pprot` 与 `prdata/pready/pslverr` 等对应信号；
  - 编译时已定义 `SVT_APB_DISCONNECT_TOP_LEVEL_APB_IF_SIGNALS`。
- 可参考 `tb/top/tb_loopback.sv` 中现有自环连接，逐通道替换成 DUT 端口。

### 6.6 其他 DUT 接口

AXI/AHB/APB 之外的接口可以放在 `tb/env/aux_agents/`：

- 继承 `dut_aux_agent_base` 编写 agent；
- 在 `cfg.set_aux_agent("name", "type", 1)` 启用；
- 在 `tb_top.sv` 中把接口 vif 写入 config_db；
- 通过 `env.aux_env.get_sequencer("name")` 获取 sequencer。

## 7. 注意事项和已知限制

- 本仓库**不包含 Synopsys VIP 源码**，需要本地合法安装并配置 `VIP_HOME`。
- `tb/if/clk_rst_if.sv`、`common_ifs_pkg.sv`、`tb/include/dv_macros.svh` 来自 OpenTitan，文件头保留了原始版权和许可证信息。
- `make regress` 的日志和 FSDB 属于生成物，已通过 `tb/.gitignore` 忽略。
- AXI scoreboard 当前只连接 master monitor；AHB/APB scoreboard 尚未实现。
- AXI scoreboard 的读比对按有效 byte lane 进行，WSTRB 整拍比对；WLAST 有独立 beat-level checker；**RLAST 尚未逐拍检查**。
- WLAST checker 在 `tb_top.sv` 中显式收集 4 个 master 子接口的 virtual handle；如果修改 `SVT_AXI_MAX_NUM_MASTERS`，需要同步更新 `tb_top.sv` 中的 bundle 赋值。
- `axi_mem_init.txt` 当前覆盖两个固定 region；如果测试地址范围改变，请同步修改 `tb/sim/scripts/gen_axi_mem_init.py`。
- `tb/env/aux` 已改名为 `tb/env/aux_agents`，避免 `aux` 在 Windows 下作为保留设备名导致 git 操作失败。
