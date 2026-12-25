`ifndef GUARD_AMBA_AXI_SCOREBOARD_SV
`define GUARD_AMBA_AXI_SCOREBOARD_SV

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

  function new(string name = "amba_axi_scb_cfg");
    super.new(name);
  endfunction

endclass

// ============================================================================
// AXI scoreboard
//
// 数据来源：AXI master monitor 的 item_observed_port（事务结束时送出）。
// 参考存储：独立的 svt_mem，初始内容由 mem_init_file 加载。
// 写事务：与期望逐字段比对；只有 BRESP==OKAY 时才更新参考 memory，
//         更新时使用期望数据/期望 wstrb。
// 读事务：与期望逐字段比对；按 ARSIZE/ARBURST/ARLEN 逐拍计算地址，
//         从参考 memory 取期望字节与读回数据逐字节比较。
// ============================================================================
class amba_axi_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(amba_axi_scoreboard)

  amba_axi_scb_cfg scb_cfg;
  svt_mem          ref_mem;

  // 每个 master、每个方向一个期望队列。按方向分开，支持读、写同时存在。
  svt_axi_transaction exp_wr_q[`SVT_AXI_MAX_NUM_MASTERS][$];
  svt_axi_transaction exp_rd_q[`SVT_AXI_MAX_NUM_MASTERS][$];

  int unsigned n_wr, n_rd;
  int unsigned n_wr_matched, n_rd_matched;
  int unsigned n_wr_beats, n_rd_beats;
  int unsigned n_wr_bytes, n_rd_bytes;
  int unsigned n_err;

  function new(string name = "amba_axi_scoreboard", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (scb_cfg == null)
      `uvm_fatal("AXI_SCB", "scb_cfg is null")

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

  // --------------------------------------------------------------------------
  // expected queue
  // --------------------------------------------------------------------------
  function void expect_write(int master_idx, svt_axi_transaction t);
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

  function void expect_read(int master_idx, svt_axi_transaction t);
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

  function bit pop_exp_write(int m, svt_axi_transaction got,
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

  function bit pop_exp_read(int m, svt_axi_transaction got,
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

  // --------------------------------------------------------------------------
  // monitor callback
  // --------------------------------------------------------------------------
  function void observed(int master_idx, svt_axi_transaction tr);
    svt_axi_transaction t;
    if (scb_cfg == null || !scb_cfg.enable)
      return;
    if (!$cast(t, tr.clone()))
      `uvm_fatal("AXI_SCB", "observed: clone failed")

    case (t.xact_type)
      svt_axi_transaction::WRITE: handle_write(master_idx, t);
      svt_axi_transaction::READ : handle_read(master_idx, t);
      default: ;
    endcase
  endfunction

  // --------------------------------------------------------------------------
  // helpers
  // --------------------------------------------------------------------------
  function void report_error(string msg);
    n_err++;
    `uvm_error("AXI_SCB", msg)
  endfunction

  function void compare_field(string name, bit [63:0] got, bit [63:0] exp,
                              int m, bit [63:0] addr, bit [15:0] id);
    if (got !== exp)
      report_error($sformatf("master[%0d] %s mismatch: got=0x%0h exp=0x%0h addr=0x%0h id=0x%0h",
                             m, name, got, exp, addr, id));
  endfunction

  function bit [7:0] mem_read_byte(bit [63:0] addr);
    svt_mem::data_t word;
    int bytes_per_word;
    int lane;
    bytes_per_word = scb_cfg.data_width / 8;
    word = ref_mem.read((addr / bytes_per_word) * bytes_per_word);
    lane = addr % bytes_per_word;
    return word[8*lane +: 8];
  endfunction

  function void mem_write_byte(bit [63:0] addr, bit [7:0] data);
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

  // 把 t 的写数据/wstrb 写入参考 memory。t 可以是期望事务，也可以是观测事务。
  function void apply_write_to_mem(svt_axi_transaction t, int m, string src);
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

  function void check_4k(svt_axi_transaction t, string tag, int m);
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

  function void compare_write_fields(int m, svt_axi_transaction got,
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

  function void compare_read_fields(int m, svt_axi_transaction got,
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

  // --------------------------------------------------------------------------
  // write / read handlers
  // --------------------------------------------------------------------------
  function void handle_write(int m, svt_axi_transaction t);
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

  function void handle_read(int m, svt_axi_transaction t);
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

  // --------------------------------------------------------------------------
  // end-of-test checks / report
  // --------------------------------------------------------------------------
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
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

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("AXI_SCB", $sformatf(
      "\n===== AXI SCOREBOARD =====\nWR=%0d (matched=%0d) RD=%0d (matched=%0d)\nWR_BEAT=%0d RD_BEAT=%0d WR_BYTES=%0d RD_BYTES=%0d ERR=%0d",
      n_wr, n_wr_matched, n_rd, n_rd_matched,
      n_wr_beats, n_rd_beats, n_wr_bytes, n_rd_bytes, n_err), UVM_LOW)
  endfunction

endclass

// ============================================================================
// Master monitor -> scoreboard subscriber
//
// 每个 AXI master 一个 subscriber，把观测事务带 master_idx 送到 scoreboard。
// ============================================================================
class amba_axi_obs_subscriber extends uvm_subscriber#(svt_axi_transaction);

  `uvm_component_utils(amba_axi_obs_subscriber)

  int                  master_idx;
  amba_axi_scoreboard  scb;

  function new(string name = "amba_axi_obs_subscriber",
               uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void write(svt_axi_transaction t);
    if (scb != null)
      scb.observed(master_idx, t);
  endfunction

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

  function new(string name = "amba_axi_master_vif_bundle");
    super.new(name);
  endfunction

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

  function new(string name = "amba_axi_wlast_checker",
               uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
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

  function void clear_master(int m);
    aw_beats_q[m].delete();
    wlast_q[m].delete();
    cur_w_beat[m] = 0;
  endfunction

  function void process_pending(int m);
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

  task watch_master(int m);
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

  virtual function void check_phase(uvm_phase phase);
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

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (!enable || vif_bundle == null)
      return;
    for (int m = 0; m < num_masters; m++) begin
      `uvm_info("AXI_WLAST", $sformatf(
        "master[%0d] WLAST bursts=%0d beats=%0d", m, n_bursts[m], n_beats[m]), UVM_LOW)
    end
  endfunction

endclass

`endif // GUARD_AMBA_AXI_SCOREBOARD_SV
