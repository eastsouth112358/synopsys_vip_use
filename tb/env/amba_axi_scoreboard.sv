`ifndef GUARD_AMBA_AXI_SCOREBOARD_SV
`define GUARD_AMBA_AXI_SCOREBOARD_SV

// ============================================================================
// 本文件结构：
//   1. 类声明：成员变量 + extern 函数/task 声明（每个接口都有中文说明）
//   2. Method implementations：类外实现
// ============================================================================

// ============================================================================
// AXI scoreboard configuration
//
// 每个 check_* 开关都可以单独关闭；关闭某个字段后只跳过该字段的比对，
// 其他比对和参考 memory 更新仍然继续。
// ============================================================================

class amba_axi_scb_cfg extends uvm_object;

  `uvm_object_utils(amba_axi_scb_cfg)

  // 总开关。关闭后 scoreboard 不处理任何 monitor 事务。
  bit enable = 1;

  // 1: sequence 通过 expect_write()/expect_read() 登记期望事务，
  //    scoreboard 与 monitor 观测事务逐字段比对。
  // 0: 不要求期望队列，只用参考 memory 做数据一致性检查。
  bit use_expected_queue = 1;

  bit check_addr          = 1;
  bit check_burst_type    = 1;
  bit check_burst_length  = 1;
  bit check_burst_size    = 1; // AWSize / ARSize
  bit check_id            = 1;
  bit check_write_data    = 1;
  bit check_read_data     = 1;
  bit check_wstrb         = 1;
  bit check_wlast         = 1;
  bit check_resp          = 1;
  bit check_4k            = 1;

  int data_width = 32;
  string mem_init_file = "axi_mem_init.txt";

  // 构造 AXI scoreboard 配置对象。
  // 默认打开所有 check_* 开关；mem_init_file 默认是 axi_mem_init.txt。
  extern function new(string name = "amba_axi_scb_cfg");

endclass

// ============================================================================
// Monitor analysis imp 输入
//
// 每个 VIP master monitor 的 item_observed_port 直接连接到 scoreboard 的一个
// analysis imp。uvm_analysis_imp 默认只允许绑定一个 provider，因此当前最多
// 4 个 master 分别使用 m0..m3 四个 imp。
// ============================================================================
`uvm_analysis_imp_decl(_m0)
`uvm_analysis_imp_decl(_m1)
`uvm_analysis_imp_decl(_m2)
`uvm_analysis_imp_decl(_m3)

// ============================================================================
// Scoreboard 观测队列项
//
// 携带 master_idx 和已经 clone 的观测事务，只在 monitor 回调入队与
// scoreboard run_phase 出队之间传递。
// ============================================================================
class amba_axi_obs_item extends uvm_object;

  // 观测事务所属的 AXI master 索引。
  int                 master_idx;

  // 已经从 VIP monitor transaction clone 出来的观测事务。
  svt_axi_transaction tr;

  // 构造队列项；实际字段由 enqueue_obs() 赋值。
  extern function new(string name = "amba_axi_obs_item");

endclass

// ============================================================================
// AXI scoreboard
//
// 主要职责：
//   1. 通过 m0..m3 analysis imp 直接接收 VIP master monitor 的观测事务；
//      write_mX() 只做 clone + 入队，不做比对；
//   2. run_phase 从观测队列取出事务，再分派到 handle_write()/handle_read()
//      执行比对；
//   3. 通过 expect_write()/expect_read() 接收 sequence 登记的期望事务，
//      按 master_idx + ID 匹配（同 master、同 ID 保持顺序）；
//   4. 写事务：逐字段比对；BRESP==OKAY 时用期望数据/期望 WSTRB 更新独立参考
//      memory，错误响应不更新 memory；
//   5. 读事务：逐字段比对；按 ARSIZE/ARBURST/ARLEN 计算每拍地址和 lane，
//      与参考 memory 逐字节比较；
//   6. 检查 WSTRB、WLAST（事务字段 + 独立 WLAST checker 逐拍采样）、
//      BRESP/RRESP 和 4KB 边界；
//   7. 检查结束时先排空观测队列，再检查期望队列是否残留；report_phase 输出统计。
//
// expected queue 按 master 分开、读/写队列分开；参考 memory 与 slave 的
// axi_mem[] 是两套独立的 svt_mem，但加载同一个 axi_mem_init.txt。
// ============================================================================
class amba_axi_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(amba_axi_scoreboard)

  amba_axi_scb_cfg scb_cfg;
  svt_mem          ref_mem;

  // 当前配置的 AXI master 个数，由 amba_axi_env 在 build_phase 中设置；
  // 用于只创建实际用到的 analysis imp，避免未连接的 imp 在 elaboration 报错。
  int num_masters = 1;

  // 每个 master 一个 analysis imp，由 amba_axi_env 直接连接 VIP master monitor。
  uvm_analysis_imp_m0 #(svt_axi_transaction, amba_axi_scoreboard) m0_imp;
  uvm_analysis_imp_m1 #(svt_axi_transaction, amba_axi_scoreboard) m1_imp;
  uvm_analysis_imp_m2 #(svt_axi_transaction, amba_axi_scoreboard) m2_imp;
  uvm_analysis_imp_m3 #(svt_axi_transaction, amba_axi_scoreboard) m3_imp;

  // 观测事务队列：write_mX() 入队，run_phase 出队后执行比对。
  mailbox #(amba_axi_obs_item) obs_mbx;

  // 每个 master、每个方向一个期望队列。按方向分开，支持读、写同时存在。
  svt_axi_transaction exp_wr_q[`SVT_AXI_MAX_NUM_MASTERS][$];
  svt_axi_transaction exp_rd_q[`SVT_AXI_MAX_NUM_MASTERS][$];

  int unsigned n_wr, n_rd;
  int unsigned n_wr_matched, n_rd_matched;
  int unsigned n_wr_beats, n_rd_beats;
  int unsigned n_wr_bytes, n_rd_bytes;
  int unsigned n_err;

  // 构造 AXI scoreboard 组件。
  // 参考 memory 不在构造函数中创建，而是在 build_phase 中创建并加载初始镜像。
  extern function new(string name = "amba_axi_scoreboard", uvm_component parent = null);

  // 创建独立参考 memory 并加载初始镜像；同时创建 m0..m3 analysis imp 和
  // 观测队列 obs_mbx。参考 memory 与 slave 的 axi_mem[] 相互独立。
  extern virtual function void build_phase(uvm_phase phase);

  // run_phase 中的消费线程从 obs_mbx 取观测事务并调用 process_obs() 比对。
  // 该任务不 raise objection；仿真结束时由 check_phase 负责排空剩余队列。
  extern virtual task run_phase(uvm_phase phase);

  // --------------------------------------------------------------------------
  // expected queue
  // --------------------------------------------------------------------------

  // 登记一笔期望写事务。
  // 参数 master_idx：该事务所属的 AXI master 索引；
  // 参数 t：sequence 即将发送的写事务，包含期望的 addr/data/wstrb 等字段。
  // 若 scoreboard 关闭或 use_expected_queue=0 则直接返回；否则 clone t 后放入
  // exp_wr_q[master_idx]，避免后续 driver/monitor 复用原对象影响比对。
  extern function void expect_write(int master_idx, svt_axi_transaction t);

  // 登记一笔期望读事务。
  // 参数 master_idx：该事务所属的 AXI master 索引；
  // 参数 t：sequence 即将发送的读事务，包含期望的 addr/burst/id 等字段。
  // 若 scoreboard 关闭或 use_expected_queue=0 则直接返回；否则 clone t 后放入
  // exp_rd_q[master_idx]。
  extern function void expect_read(int master_idx, svt_axi_transaction t);

  // 从指定 master 的写期望队列中取出与 got.id 匹配的第一笔期望事务。
  // 匹配成功时通过 exp 返回该事务并从队列删除，返回 1；否则返回 0。
  // 同一 master 同一 ID 的期望保持 FIFO 顺序；不同 ID 允许乱序匹配。
  extern function bit pop_exp_write(int m, svt_axi_transaction got,
                                    output svt_axi_transaction exp);

  // 从指定 master 的读期望队列中取出与 got.id 匹配的第一笔期望事务。
  // 匹配成功时通过 exp 返回该事务并从队列删除，返回 1；否则返回 0。
  // 同一 master 同一 ID 的期望保持 FIFO 顺序；不同 ID 允许乱序匹配。
  extern function bit pop_exp_read(int m, svt_axi_transaction got,
                                   output svt_axi_transaction exp);

  // --------------------------------------------------------------------------
  // monitor input / 观测队列
  // --------------------------------------------------------------------------

  // analysis imp 回调（master 0）。
  // 由 VIP master[0].monitor.item_observed_port 直接触发。
  // 只调用 enqueue_obs(0, t) 做 clone + 入队；不做任何比对。
  extern function void write_m0(svt_axi_transaction t);

  // analysis imp 回调（master 1）。只 clone + 入队，不做比对。
  extern function void write_m1(svt_axi_transaction t);

  // analysis imp 回调（master 2）。只 clone + 入队，不做比对。
  extern function void write_m2(svt_axi_transaction t);

  // analysis imp 回调（master 3）。只 clone + 入队，不做比对。
  extern function void write_m3(svt_axi_transaction t);

  // 将一笔观测事务 clone 后包装成 amba_axi_obs_item（带 master_idx），
  // 放入 obs_mbx 等待 run_phase 消费。若 scoreboard 关闭则直接返回。
  // 本函数不做比对，也不更新参考 memory。
  extern function void enqueue_obs(int master_idx, svt_axi_transaction t);

  // 从 obs_mbx 取出一个观测队列项，按 xact_type 分派到 handle_write() 或
  // handle_read() 执行比对。该函数只在 run_phase 或 check_phase 排空队列时调用。
  extern function void process_obs(amba_axi_obs_item item);

  // --------------------------------------------------------------------------
  // helpers
  // --------------------------------------------------------------------------

  // 统一错误上报入口：n_err 加 1，并调用 `uvm_error("AXI_SCB", msg)`。
  // 所有比对失败都通过这里计数，便于 report_phase 汇总。
  extern function void report_error(string msg);

  // 通用字段比较函数。
  // 若 got 与 exp 使用 !== 比较不相等，则输出包含 master 索引、字段名、
  // 期望/实际值、地址和 ID 的错误信息。
  extern function void compare_field(string name, bit [63:0] got, bit [63:0] exp,
                                     int m, bit [63:0] addr, bit [15:0] id);

  // 从参考 memory 读取指定字节。
  // 按 scb_cfg.data_width 计算每个 memory word 的字节数，读整字后用
  // 8*lane +: 8 取出目标字节返回。
  extern function bit [7:0] mem_read_byte(bit [63:0] addr);

  // 向参考 memory 写入指定字节。
  // 先读整字，替换目标 byte lane 上的数据，再用 byteen 仅使能该 lane 写回；
  // 其他字节保持不变。
  extern function void mem_write_byte(bit [63:0] addr, bit [7:0] data);

  // 将事务 t 的写数据按 WSTRB 写入参考 memory。
  // 对每个 beat 用 get_beat_addr_and_lane() 计算地址和有效 lane；
  // 只写入 WSTRB 为 1 的字节；t 可以是期望事务或观测事务。
  // data/wstrb 数组长度小于 burst_length 时报错并返回。
  extern function void apply_write_to_mem(svt_axi_transaction t, int m, string src);

  // 检查事务是否跨越 4KB 地址边界。
  // 取首 beat 地址和末 beat 结束地址，比较两者所在的 4KB 页号；
  // burst_length 为 0 时直接返回。
  extern function void check_4k(svt_axi_transaction t, string tag, int m);

  // 比对写事务的配置和数据字段。
  // 按开关比较：addr、burst_type、burst_length、burst_size(AWSIZE)、id；
  // WDATA 按有效 byte lane 逐字节比对；WSTRB 逐拍比对；
  // 同时检查观测事务的 is_last_write_data_beat 是否为 1
  // （逐拍 WLAST 由 amba_axi_wlast_checker 单独检查）。
  extern function void compare_write_fields(int m, svt_axi_transaction got,
                                            svt_axi_transaction exp);

  // 比对读事务的配置字段。
  // 按开关比较：addr、burst_type、burst_length、burst_size(ARSIZE)、id。
  // 读数据不在这里比对，由 handle_read() 与参考 memory 逐字节比较。
  extern function void compare_read_fields(int m, svt_axi_transaction got,
                                           svt_axi_transaction exp);

  // --------------------------------------------------------------------------
  // write / read handlers
  // --------------------------------------------------------------------------

  // 处理一笔观测写事务。
  // 流程：计数 -> 4KB 检查 -> 从期望队列按 ID 匹配并逐字段比对 ->
  //       检查 BRESP -> 只有 BRESP==OKAY 才更新参考 memory。
  // 没有匹配到期望事务时也报告 unexpected WRITE；错误响应不更新 memory。
  extern function void handle_write(int m, svt_axi_transaction t);

  // 处理一笔观测读事务。
  // 流程：计数 -> 4KB 检查 -> 按 ID 匹配期望并比对配置字段 ->
  //       逐 beat 检查 RRESP；错误 beat 跳过数据比对；
  //       对 OKAY beat 根据 ARSIZE/ARBURST/ARLEN 计算地址和 lane，
  //       与参考 memory 逐字节比较。
  extern function void handle_read(int m, svt_axi_transaction t);

  // --------------------------------------------------------------------------
  // end-of-test checks / report
  // --------------------------------------------------------------------------

  // 结束阶段检查。
  // 先排空 obs_mbx 中尚未被 run_phase 消费的观测事务，再检查每个 master
  // 是否还有未匹配的期望写/读事务；有残留时报错。
  extern virtual function void check_phase(uvm_phase phase);

  // 结束时打印 scoreboard 统计：
  // 写/读事务数、匹配数、beat 数、写入字节数、比较字节数、错误数。
  extern virtual function void report_phase(uvm_phase phase);

endclass

// ============================================================================
// Master sub-interface bundle
//
// svt_axi_if 里的 master_if[] 是子接口实例，不能直接通过 virtual svt_axi_if
// 访问（vif.master_if 非法）；因此由 tb_top 把每个 master_if 的 virtual
// handle 放进 bundle，再通过 config_db 交给 WLAST checker。
// ============================================================================
class amba_axi_master_vif_bundle extends uvm_object;

  `uvm_object_utils(amba_axi_master_vif_bundle)

  virtual svt_axi_master_if vif[`SVT_AXI_MAX_NUM_MASTERS];

  // 构造 master 子接口 virtual handle 集合。
  // vif[] 由 tb_top 在启动时填充，供 WLAST checker 使用。
  extern function new(string name = "amba_axi_master_vif_bundle");

endclass

// ============================================================================
// WLAST beat checker
//
// VIP 的 transaction 对象不提供逐拍 wlast 字段，因此直接从 master 接口采样
// AW/W 通道：
//   - AWVALID && AWREADY 时记录该 burst 的拍数（AWLEN+1）
//   - WVALID && WREADY 时记录 WLAST
//   - WLAST 应只在最后一拍为 1
//
// 支持 W 数据早于 AW 到达的场景（先缓存 WLAST，等 AW 到达后再配对）。
// RLAST 不在本 checker 范围内（读数据乱序/交织时需按 ID 跟踪）。
// ============================================================================
class amba_axi_wlast_checker extends uvm_component;

  `uvm_component_utils(amba_axi_wlast_checker)

  amba_axi_master_vif_bundle vif_bundle;
  int                        num_masters = 0;
  bit                        enable = 1;

  int         aw_beats_q[`SVT_AXI_MAX_NUM_MASTERS][$];
  bit         wlast_q[`SVT_AXI_MAX_NUM_MASTERS][$];
  int         cur_w_beat[`SVT_AXI_MAX_NUM_MASTERS];
  int         n_bursts[`SVT_AXI_MAX_NUM_MASTERS];
  int         n_beats[`SVT_AXI_MAX_NUM_MASTERS];
  int unsigned n_err;

  // 构造 WLAST checker。
  // vif_bundle、num_masters、enable 由 amba_axi_env 创建后赋值。
  extern function new(string name = "amba_axi_wlast_checker",
                      uvm_component parent = null);

  // 为每个 master 创建一个 watch_master() 线程，并发监听 AW/W 通道；
  // 等待所有线程结束。enable=0、vif_bundle=null 或 num_masters<=0 时直接返回。
  extern virtual task run_phase(uvm_phase phase);

  // 清空指定 master 的 WLAST 检查状态：
  // AW 拍数队列、WLAST 缓存队列和当前 burst 拍计数；
  // 在复位或重新开始检查时调用。
  extern function void clear_master(int m);

  // 将缓存的 WLAST 与 AW 拍数按顺序配对检查。
  // 对当前 burst 维护已收到拍数：WLAST 应只在最后一拍为 1；
  // 提前/延后断言则报错；一个 burst 完成后弹出 AW，继续处理后续缓存。
  // 支持 W 数据早于 AW 到达的场景。
  extern function void process_pending(int m);

  // 在指定 master 的时钟事件上采样 AW/W 通道：
  // - awvalid && awready：记录 AWLEN+1 到 aw_beats_q；
  // - wvalid && wready：记录 WLAST 到 wlast_q；
  // - 每拍调用 process_pending() 完成配对检查；
  // - 复位时将本 master 的检查状态清零。
  extern task watch_master(int m);

  // 结束时检查每个 master 是否还有未配对的 AW 拍数或 WLAST 缓存；
  // 有残留则报错，避免最后一个 burst 的 WLAST 问题被漏掉。
  extern virtual function void check_phase(uvm_phase phase);

  // 打印每个 master 已检查的 WLAST burst 数和 beat 数。
  extern virtual function void report_phase(uvm_phase phase);

endclass

// ============================================================================
// Method implementations
//
// 以下为类内 extern 声明的具体实现。每个函数/task 的用途、参数和副作用说明
// 见上方对应 class 内的 extern 声明处。
// ============================================================================

// ----------------------------------------------------------------------------
// amba_axi_scb_cfg
// ----------------------------------------------------------------------------

function amba_axi_scb_cfg::new(string name = "amba_axi_scb_cfg");
  super.new(name);
endfunction

// ----------------------------------------------------------------------------
// amba_axi_obs_item
// ----------------------------------------------------------------------------

function amba_axi_obs_item::new(string name = "amba_axi_obs_item");
  super.new(name);
endfunction

// ----------------------------------------------------------------------------
// amba_axi_scoreboard
// ----------------------------------------------------------------------------

function amba_axi_scoreboard::new(string name = "amba_axi_scoreboard", uvm_component parent = null);
  super.new(name, parent);
endfunction

function void amba_axi_scoreboard::build_phase(uvm_phase phase);
  super.build_phase(phase);

  if (scb_cfg == null)
    `uvm_fatal("AXI_SCB", "scb_cfg is null")

  // 每个实际使用的 master 一个 analysis imp，供 amba_axi_env 直接连接
  // VIP master monitor；未配置的 imp 不创建，避免 UVM 检查未连接端口。
  m0_imp = new("m0_imp", this);
  if (num_masters > 1)
    m1_imp = new("m1_imp", this);
  if (num_masters > 2)
    m2_imp = new("m2_imp", this);
  if (num_masters > 3)
    m3_imp = new("m3_imp", this);

  // 观测事务队列：write_mX() 只入队，run_phase 消费并执行比对。
  obs_mbx = new();

  ref_mem = new("axi_scb_ref_mem", "AMBA3",
                scb_cfg.data_width, 0, 0, 64'hFFFF_FFFF_FFFF_FFFF);
  ref_mem.meminit = svt_mem::ZEROES;

  if (scb_cfg.mem_init_file != "") begin
    if (!ref_mem.load_mem(scb_cfg.mem_init_file, 0, scb_cfg.data_width))
      `uvm_fatal("AXI_SCB", $sformatf(
        "failed to load AXI reference memory init file '%s'",
        scb_cfg.mem_init_file))
    `uvm_info("AXI_SCB", $sformatf(
      "loaded reference memory init file '%s' (data_width=%0d)",
      scb_cfg.mem_init_file, scb_cfg.data_width), UVM_LOW)
  end
endfunction

task amba_axi_scoreboard::run_phase(uvm_phase phase);
  amba_axi_obs_item item;

  forever begin
    obs_mbx.get(item);
    process_obs(item);
  end
endtask

function void amba_axi_scoreboard::expect_write(int master_idx, svt_axi_transaction t);
  svt_axi_transaction c;
  if (scb_cfg == null || !scb_cfg.enable || !scb_cfg.use_expected_queue)
    return;
  if (master_idx < 0 || master_idx >= `SVT_AXI_MAX_NUM_MASTERS) begin
    `uvm_fatal("AXI_SCB", $sformatf("expect_write: invalid master_idx=%0d", master_idx))
  end
  if (!$cast(c, t.clone()))
    `uvm_fatal("AXI_SCB", "expect_write: clone failed")
  exp_wr_q[master_idx].push_back(c);
endfunction

function void amba_axi_scoreboard::expect_read(int master_idx, svt_axi_transaction t);
  svt_axi_transaction c;
  if (scb_cfg == null || !scb_cfg.enable || !scb_cfg.use_expected_queue)
    return;
  if (master_idx < 0 || master_idx >= `SVT_AXI_MAX_NUM_MASTERS) begin
    `uvm_fatal("AXI_SCB", $sformatf("expect_read: invalid master_idx=%0d", master_idx))
  end
  if (!$cast(c, t.clone()))
    `uvm_fatal("AXI_SCB", "expect_read: clone failed")
  exp_rd_q[master_idx].push_back(c);
endfunction

function bit amba_axi_scoreboard::pop_exp_write(int m, svt_axi_transaction got,
                                                output svt_axi_transaction exp);
  for (int i = 0; i < exp_wr_q[m].size(); i++) begin
    if (exp_wr_q[m][i].id === got.id) begin
      exp = exp_wr_q[m][i];
      exp_wr_q[m].delete(i);
      return 1;
    end
  end
  return 0;
endfunction

function bit amba_axi_scoreboard::pop_exp_read(int m, svt_axi_transaction got,
                                               output svt_axi_transaction exp);
  for (int i = 0; i < exp_rd_q[m].size(); i++) begin
    if (exp_rd_q[m][i].id === got.id) begin
      exp = exp_rd_q[m][i];
      exp_rd_q[m].delete(i);
      return 1;
    end
  end
  return 0;
endfunction

function void amba_axi_scoreboard::write_m0(svt_axi_transaction t);
  enqueue_obs(0, t);
endfunction

function void amba_axi_scoreboard::write_m1(svt_axi_transaction t);
  enqueue_obs(1, t);
endfunction

function void amba_axi_scoreboard::write_m2(svt_axi_transaction t);
  enqueue_obs(2, t);
endfunction

function void amba_axi_scoreboard::write_m3(svt_axi_transaction t);
  enqueue_obs(3, t);
endfunction

function void amba_axi_scoreboard::enqueue_obs(int master_idx, svt_axi_transaction t);
  svt_axi_transaction c;
  amba_axi_obs_item item;

  if (scb_cfg == null || !scb_cfg.enable)
    return;
  if (!$cast(c, t.clone()))
    `uvm_fatal("AXI_SCB", "observed: clone failed")

  item = new("obs_item");
  item.master_idx = master_idx;
  item.tr = c;
  // analysis imp 回调是 function，不能阻塞；观测 mailbox 无界，try_put 立即成功。
  if (!obs_mbx.try_put(item))
    `uvm_fatal("AXI_SCB", "failed to enqueue observed transaction")
endfunction

function void amba_axi_scoreboard::process_obs(amba_axi_obs_item item);
  case (item.tr.xact_type)
    svt_axi_transaction::WRITE: handle_write(item.master_idx, item.tr);
    svt_axi_transaction::READ : handle_read(item.master_idx, item.tr);
    default: ;
  endcase
endfunction

function void amba_axi_scoreboard::report_error(string msg);
  n_err++;
  `uvm_error("AXI_SCB", msg)
endfunction

function void amba_axi_scoreboard::compare_field(string name, bit [63:0] got, bit [63:0] exp,
                                                 int m, bit [63:0] addr, bit [15:0] id);
  if (got !== exp)
    report_error($sformatf("master[%0d] %s mismatch: got=0x%0h exp=0x%0h addr=0x%0h id=0x%0h",
                           m, name, got, exp, addr, id));
endfunction

function bit [7:0] amba_axi_scoreboard::mem_read_byte(bit [63:0] addr);
  svt_mem::data_t word;
  int bytes_per_word;
  int lane;
  bytes_per_word = scb_cfg.data_width / 8;
  word = ref_mem.read((addr / bytes_per_word) * bytes_per_word);
  lane = addr % bytes_per_word;
  return word[8*lane +: 8];
endfunction

function void amba_axi_scoreboard::mem_write_byte(bit [63:0] addr, bit [7:0] data);
  svt_mem::data_t word;
  int bytes_per_word;
  int lane;
  bit [7:0] be;
  bytes_per_word = scb_cfg.data_width / 8;
  word = ref_mem.read((addr / bytes_per_word) * bytes_per_word);
  lane = addr % bytes_per_word;
  word[8*lane +: 8] = data;
  be = 8'b1 << lane;
  void'(ref_mem.write((addr / bytes_per_word) * bytes_per_word, word, be));
endfunction

function void amba_axi_scoreboard::apply_write_to_mem(svt_axi_transaction t, int m, string src);
  bit [63:0] a;
  int lo, hi;

  for (int b = 0; b < t.burst_length; b++) begin
    if (b >= t.data.size() || b >= t.wstrb.size()) begin
      report_error($sformatf(
        "master[%0d] WRITE(%s) beat=%0d array size too small: data=%0d wstrb=%0d burst_length=%0d",
        m, src, b, t.data.size(), t.wstrb.size(), t.burst_length));
      return;
    end
    t.get_beat_addr_and_lane(b, a, lo, hi, 1'b0);
    for (int k = lo; k <= hi; k++) begin
      if (t.wstrb[b][k]) begin
        mem_write_byte(a + (k - lo), t.data[b][8*k +: 8]);
        n_wr_bytes++;
      end
    end
  end
endfunction

function void amba_axi_scoreboard::check_4k(svt_axi_transaction t, string tag, int m);
  bit [63:0] a0, a1;
  int lo, hi;
  if (t.burst_length == 0)
    return;
  t.get_beat_addr_and_lane(0, a0, lo, hi, 1'b0);
  t.get_beat_addr_and_lane(t.burst_length - 1, a1, lo, hi, 1'b0);
  a1 = a1 + (hi - lo);
  if ((a0 >> 12) != (a1 >> 12))
    report_error($sformatf("master[%0d] %s crosses 4KB boundary: 0x%0h..0x%0h",
                           m, tag, a0, a1));
endfunction

function void amba_axi_scoreboard::compare_write_fields(int m, svt_axi_transaction got,
                                                        svt_axi_transaction exp);
  bit [63:0] a;
  int lo, hi;

  if (scb_cfg.check_addr)
    compare_field("ADDR", got.addr, exp.addr, m, exp.addr, exp.id);
  if (scb_cfg.check_burst_type && got.burst_type !== exp.burst_type)
    report_error($sformatf("master[%0d] BURST_TYPE mismatch: got=%s exp=%s addr=0x%0h id=0x%0h",
                           m, got.burst_type.name(), exp.burst_type.name(),
                           exp.addr, exp.id));
  if (scb_cfg.check_burst_length && got.burst_length !== exp.burst_length)
    report_error($sformatf("master[%0d] BURST_LENGTH mismatch: got=%0d exp=%0d addr=0x%0h id=0x%0h",
                           m, got.burst_length, exp.burst_length, exp.addr, exp.id));
  if (scb_cfg.check_burst_size && got.burst_size !== exp.burst_size)
    report_error($sformatf("master[%0d] AWSIZE/BURST_SIZE mismatch: got=%s exp=%s addr=0x%0h id=0x%0h",
                           m, got.burst_size.name(), exp.burst_size.name(),
                           exp.addr, exp.id));
  if (scb_cfg.check_id)
    compare_field("ID", got.id, exp.id, m, exp.addr, exp.id);

  if (scb_cfg.check_write_data) begin
    if (got.data.size() != exp.data.size()) begin
      report_error($sformatf(
        "master[%0d] WRITE data.size mismatch: got=%0d exp=%0d addr=0x%0h id=0x%0h",
        m, got.data.size(), exp.data.size(), exp.addr, exp.id));
    end
    else begin
      foreach (exp.data[b]) begin
        exp.get_beat_addr_and_lane(b, a, lo, hi, 1'b0);
        for (int k = lo; k <= hi; k++) begin
          if (got.data[b][8*k +: 8] !== exp.data[b][8*k +: 8]) begin
            report_error($sformatf(
              "master[%0d] WDATA mismatch: beat=%0d addr=0x%0h lane=%0d got=0x%02h exp=0x%02h id=0x%0h",
              m, b, a + (k - lo), k, got.data[b][8*k +: 8],
              exp.data[b][8*k +: 8], exp.id));
          end
        end
      end
    end
  end

  if (scb_cfg.check_wstrb) begin
    if (got.wstrb.size() != exp.wstrb.size()) begin
      report_error($sformatf(
        "master[%0d] WSTRB size mismatch: got=%0d exp=%0d addr=0x%0h id=0x%0h",
        m, got.wstrb.size(), exp.wstrb.size(), exp.addr, exp.id));
    end
    else begin
      foreach (exp.wstrb[b]) begin
        if (got.wstrb[b] !== exp.wstrb[b])
          report_error($sformatf(
            "master[%0d] WSTRB mismatch: beat=%0d got=0x%0h exp=0x%0h addr=0x%0h id=0x%0h",
            m, b, got.wstrb[b], exp.wstrb[b], exp.addr, exp.id));
      end
    end
  end

  if (scb_cfg.check_wlast && got.is_last_write_data_beat !== 1'b1) begin
    report_error($sformatf(
      "master[%0d] WLAST not observed on last beat: addr=0x%0h id=0x%0h",
      m, exp.addr, exp.id));
  end
endfunction

function void amba_axi_scoreboard::compare_read_fields(int m, svt_axi_transaction got,
                                                       svt_axi_transaction exp);
  if (scb_cfg.check_addr)
    compare_field("ADDR", got.addr, exp.addr, m, exp.addr, exp.id);
  if (scb_cfg.check_burst_type && got.burst_type !== exp.burst_type)
    report_error($sformatf("master[%0d] BURST_TYPE mismatch: got=%s exp=%s addr=0x%0h id=0x%0h",
                           m, got.burst_type.name(), exp.burst_type.name(),
                           exp.addr, exp.id));
  if (scb_cfg.check_burst_length && got.burst_length !== exp.burst_length)
    report_error($sformatf("master[%0d] BURST_LENGTH mismatch: got=%0d exp=%0d addr=0x%0h id=0x%0h",
                           m, got.burst_length, exp.burst_length, exp.addr, exp.id));
  if (scb_cfg.check_burst_size && got.burst_size !== exp.burst_size)
    report_error($sformatf("master[%0d] ARSIZE/BURST_SIZE mismatch: got=%s exp=%s addr=0x%0h id=0x%0h",
                           m, got.burst_size.name(), exp.burst_size.name(),
                           exp.addr, exp.id));
  if (scb_cfg.check_id)
    compare_field("ID", got.id, exp.id, m, exp.addr, exp.id);
endfunction

function void amba_axi_scoreboard::handle_write(int m, svt_axi_transaction t);
  svt_axi_transaction exp;
  bit have_exp;
  bit resp_ok;

  n_wr++;
  n_wr_beats += t.data.size();
  if (scb_cfg.check_4k)
    check_4k(t, "WRITE", m);

  if (scb_cfg.use_expected_queue) begin
    have_exp = pop_exp_write(m, t, exp);
    if (have_exp) begin
      n_wr_matched++;
      compare_write_fields(m, t, exp);
    end
    else begin
      report_error($sformatf(
        "master[%0d] unexpected WRITE: addr=0x%0h id=0x%0h",
        m, t.addr, t.id));
    end
  end
  else begin
    have_exp = 0;
  end

  resp_ok = (t.bresp == svt_axi_transaction::OKAY);
  if (!resp_ok && scb_cfg.check_resp) begin
    report_error($sformatf(
      "master[%0d] WRITE BRESP=%s (not OKAY): addr=0x%0h id=0x%0h; reference memory NOT updated",
      m, t.bresp.name(), t.addr, t.id));
  end

  // 错误响应不更新参考 memory；正常响应时用期望事务更新（没有期望则用观测事务）。
  if (resp_ok) begin
    if (have_exp) apply_write_to_mem(exp, m, "expected");
    else          apply_write_to_mem(t,   m, "observed");
  end
endfunction

function void amba_axi_scoreboard::handle_read(int m, svt_axi_transaction t);
  svt_axi_transaction exp;
  bit have_exp;
  bit [63:0] a;
  int lo, hi;
  bit [7:0] exp_byte, got_byte;
  bit resp_ok;

  n_rd++;
  if (scb_cfg.check_4k)
    check_4k(t, "READ", m);

  if (scb_cfg.use_expected_queue) begin
    have_exp = pop_exp_read(m, t, exp);
    if (have_exp) begin
      n_rd_matched++;
      compare_read_fields(m, t, exp);
    end
    else begin
      report_error($sformatf(
        "master[%0d] unexpected READ: addr=0x%0h id=0x%0h",
        m, t.addr, t.id));
    end
  end

  for (int b = 0; b < t.burst_length; b++) begin
    n_rd_beats++;
    resp_ok = (b < t.rresp.size()) &&
              (t.rresp[b] == svt_axi_transaction::OKAY);
    if (!resp_ok) begin
      if (scb_cfg.check_resp)
        report_error($sformatf(
          "master[%0d] READ RRESP=%s (not OKAY): addr=0x%0h beat=%0d id=0x%0h",
          m, (b < t.rresp.size()) ? t.rresp[b].name() : "MISSING",
          t.addr, b, t.id));
      continue; // 错误 beat 的数据不参与比对
    end

    if (!scb_cfg.check_read_data)
      continue;

    if (b >= t.data.size()) begin
      report_error($sformatf(
        "master[%0d] READ data.size too small: addr=0x%0h beat=%0d id=0x%0h",
        m, t.addr, b, t.id));
      continue;
    end

    t.get_beat_addr_and_lane(b, a, lo, hi, 1'b0);
    for (int k = lo; k <= hi; k++) begin
      exp_byte = mem_read_byte(a + (k - lo));
      got_byte = t.data[b][8*k +: 8];
      n_rd_bytes++;
      if (got_byte !== exp_byte) begin
        report_error($sformatf(
          "master[%0d] RDATA mismatch: beat=%0d addr=0x%0h lane=%0d got=0x%02h exp=0x%02h id=0x%0h",
          m, b, a + (k - lo), k, got_byte, exp_byte, t.id));
      end
    end
  end
endfunction

function void amba_axi_scoreboard::check_phase(uvm_phase phase);
  amba_axi_obs_item item;

  super.check_phase(phase);

  // 先排空 run_phase 可能尚未消费完的观测事务，避免结束时漏比对。
  if (obs_mbx != null) begin
    while (obs_mbx.try_get(item))
      process_obs(item);
  end

  if (scb_cfg == null || !scb_cfg.enable || !scb_cfg.use_expected_queue)
    return;

  for (int m = 0; m < `SVT_AXI_MAX_NUM_MASTERS; m++) begin
    if (exp_wr_q[m].size() != 0)
      report_error($sformatf("master[%0d] has %0d unmatched expected WRITE transaction(s)",
                             m, exp_wr_q[m].size()));
    if (exp_rd_q[m].size() != 0)
      report_error($sformatf("master[%0d] has %0d unmatched expected READ transaction(s)",
                             m, exp_rd_q[m].size()));
  end
endfunction

function void amba_axi_scoreboard::report_phase(uvm_phase phase);
  super.report_phase(phase);
  `uvm_info("AXI_SCB", $sformatf(
    "\n===== AXI SCOREBOARD =====\nWR=%0d (matched=%0d) RD=%0d (matched=%0d)\nWR_BEAT=%0d RD_BEAT=%0d WR_BYTES=%0d RD_BYTES=%0d ERR=%0d",
    n_wr, n_wr_matched, n_rd, n_rd_matched,
    n_wr_beats, n_rd_beats, n_wr_bytes, n_rd_bytes, n_err), UVM_LOW)
endfunction

// ----------------------------------------------------------------------------
// amba_axi_master_vif_bundle
// ----------------------------------------------------------------------------

function amba_axi_master_vif_bundle::new(string name = "amba_axi_master_vif_bundle");
  super.new(name);
endfunction

// ----------------------------------------------------------------------------
// amba_axi_wlast_checker
// ----------------------------------------------------------------------------

function amba_axi_wlast_checker::new(string name = "amba_axi_wlast_checker",
                                     uvm_component parent = null);
  super.new(name, parent);
endfunction

task amba_axi_wlast_checker::run_phase(uvm_phase phase);
  if (!enable || vif_bundle == null || num_masters <= 0)
    return;

  for (int i = 0; i < num_masters; i++) begin
    automatic int m = i;
    fork
      watch_master(m);
    join_none
  end
  wait fork;
endtask

function void amba_axi_wlast_checker::clear_master(int m);
  aw_beats_q[m].delete();
  wlast_q[m].delete();
  cur_w_beat[m] = 0;
endfunction

function void amba_axi_wlast_checker::process_pending(int m);
  bit last;
  bit exp_last;
  int len;

  while (aw_beats_q[m].size() > 0 && wlast_q[m].size() > 0) begin
    last = wlast_q[m].pop_front();
    len  = aw_beats_q[m][0];
    cur_w_beat[m]++;
    n_beats[m]++;
    exp_last = (cur_w_beat[m] == len);
    if (last !== exp_last) begin
      n_err++;
      `uvm_error("AXI_WLAST", $sformatf(
        "master[%0d] WLAST mismatch at beat %0d/%0d: got=%0b expected=%0b",
        m, cur_w_beat[m], len, last, exp_last))
    end
    if (last || cur_w_beat[m] == len) begin
      aw_beats_q[m].pop_front();
      cur_w_beat[m] = 0;
      n_bursts[m]++;
    end
  end
endfunction

task amba_axi_wlast_checker::watch_master(int m);
  int awlen;
  bit wlast;
  virtual svt_axi_master_if mif;
  mif = vif_bundle.vif[m];
  forever begin
    @(mif.axi_monitor_cb);

    if (mif.axi_monitor_cb.aresetn !== 1'b1) begin
      clear_master(m);
      continue;
    end

    if (mif.axi_monitor_cb.awvalid === 1'b1 &&
        mif.axi_monitor_cb.awready === 1'b1) begin
      awlen = mif.axi_monitor_cb.awlen;
      aw_beats_q[m].push_back(awlen + 1);
    end

    if (mif.axi_monitor_cb.wvalid === 1'b1 &&
        mif.axi_monitor_cb.wready === 1'b1) begin
      wlast = mif.axi_monitor_cb.wlast;
      wlast_q[m].push_back(wlast);
    end

    process_pending(m);
  end
endtask

function void amba_axi_wlast_checker::check_phase(uvm_phase phase);
  super.check_phase(phase);
  if (!enable || vif_bundle == null)
    return;
  for (int m = 0; m < num_masters; m++) begin
    if (aw_beats_q[m].size() != 0 || wlast_q[m].size() != 0) begin
      n_err++;
      `uvm_error("AXI_WLAST", $sformatf(
        "master[%0d] pending WLAST check state at end of test: aw_beats=%0d wlast=%0d",
        m, aw_beats_q[m].size(), wlast_q[m].size()))
    end
  end
endfunction

function void amba_axi_wlast_checker::report_phase(uvm_phase phase);
  super.report_phase(phase);
  if (!enable || vif_bundle == null)
    return;
  for (int m = 0; m < num_masters; m++) begin
    `uvm_info("AXI_WLAST", $sformatf(
      "master[%0d] WLAST bursts=%0d beats=%0d", m, n_bursts[m], n_beats[m]), UVM_LOW)
  end
endfunction

`endif // GUARD_AMBA_AXI_SCOREBOARD_SV
