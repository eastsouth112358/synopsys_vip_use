`ifndef GUARD_AMBA_AXI_RAND_SEQ_SV
`define GUARD_AMBA_AXI_RAND_SEQ_SV

// ============================================================================
// AXI 随机写/读序列（配合 amba_axi_scoreboard）
//
// 每轮流程：
//   1. 随机生成一笔写事务：地址、burst 类型/长度/size、ID、data、wstrb 随机，
//      地址限制在 region 内的写窗口，且不会越界；
//   2. 写完成后，随机生成一笔 INCR 读事务，读地址从写范围末尾附近开始，
//      保证覆盖一部分写地址，并越过写范围读到未写地址（初始值来自 txt）；
//   3. 再随机生成一笔任意 burst 类型的读事务（INCR/FIXED/WRAP）。
//
// 多 master 并发时，每个 sequence 通过 master_idx 向 scoreboard 登记期望；
// master 之间的地址区域互不重叠。
// ============================================================================
class amba_axi_rand_seq extends amba_axi_seq_base;

  `uvm_object_utils(amba_axi_rand_seq)

  int unsigned num_iterations = 1;
  bit [63:0]   region_base    = 64'h0000_1000;
  int unsigned region_bytes   = 32'h1000;
  int unsigned write_win_lo   = 32'h200;
  int unsigned write_win_hi   = 32'h700;
  bit          do_random_read = 1;

  function new(string name = "amba_axi_rand_seq");
    super.new(name);
  endfunction

  function svt_axi_transaction::burst_size_enum choose_burst_size();
    int r;
    r = $urandom_range(0, 2);
    case (r)
      0: return svt_axi_transaction::BURST_SIZE_8BIT;
      1: return svt_axi_transaction::BURST_SIZE_16BIT;
      default: return svt_axi_transaction::BURST_SIZE_32BIT;
    endcase
  endfunction

  function svt_axi_transaction::burst_type_enum choose_burst_type(
      bit allow_fixed = 1, bit allow_wrap = 1);
    int r;
    r = $urandom_range(0, 2);
    if (r == 0) return svt_axi_transaction::INCR;
    if (r == 1 && allow_fixed) return svt_axi_transaction::FIXED;
    if (r == 2 && allow_wrap) return svt_axi_transaction::WRAP;
    return svt_axi_transaction::INCR;
  endfunction

  function int choose_wrap_len();
    int r;
    r = $urandom_range(0, 3);
    case (r)
      0: return 2;
      1: return 4;
      2: return 8;
      default: return 16;
    endcase
  endfunction

  // 在 region 内随机选择一个合法的 地址/burst/size/length。
  function bit choose_random_config(
      output bit [63:0] addr,
      output svt_axi_transaction::burst_type_enum bt,
      output svt_axi_transaction::burst_size_enum sz,
      output int len,
      output int sz_bytes,
      input bit allow_fixed = 1,
      input bit allow_wrap  = 1);

    int attempts;
    int block;
    int nblocks;

    attempts = 0;
    while (attempts < 50) begin
      attempts++;
      sz = choose_burst_size();
      sz_bytes = 1 << int'(sz);
      bt = choose_burst_type(allow_fixed, allow_wrap);

      if (bt == svt_axi_transaction::WRAP) begin
        len = choose_wrap_len();
        block = len * sz_bytes;
        if (write_win_hi <= write_win_lo)
          continue;
        nblocks = (write_win_hi - write_win_lo) / block;
        if (nblocks <= 0)
          continue;
        addr = region_base + write_win_lo +
               ($urandom_range(0, nblocks - 1) * block);
        if ((addr - region_base + block) > region_bytes)
          continue;
      end
      else begin
        len = $urandom_range(1, 16);
        addr = region_base +
               (($urandom_range(write_win_lo, write_win_hi) / sz_bytes) * sz_bytes);
        if (bt == svt_axi_transaction::INCR &&
            ((addr - region_base + len * sz_bytes) > region_bytes))
          continue;
      end

      if (addr < region_base)
        continue;
      if ((addr - region_base) >= region_bytes)
        continue;

      return 1;
    end

    return 0;
  endfunction

  // 计算事务实际写入的字节地址范围（只统计 wstrb=1 的字节）。
  function void get_span(svt_axi_transaction t,
                         output bit [63:0] lo, output bit [63:0] hi);
    bit [63:0] a;
    bit [63:0] ba;
    int l, h;
    lo = 64'hFFFF_FFFF_FFFF_FFFF;
    hi = 64'h0;
    for (int b = 0; b < t.burst_length; b++) begin
      t.get_beat_addr_and_lane(b, a, l, h, 1'b0);
      for (int k = l; k <= h; k++) begin
        if (t.wstrb[b][k]) begin
          ba = a + (k - l);
          if (ba < lo) lo = ba;
          if (ba > hi) hi = ba;
        end
      end
    end
  endfunction

  // 生成 lane 对齐的写数据与 wstrb（本工程 AXI port cfg 使用 wysiwyg_enable=1）。
  function void gen_write_data(svt_axi_master_transaction wr);
    bit [63:0] a;
    int lo, hi;
    bit any;

    any = 1'b0;
    for (int b = 0; b < wr.burst_length; b++) begin
      wr.data[b]  = '0;
      wr.wstrb[b] = '0;
      wr.get_beat_addr_and_lane(b, a, lo, hi, 1'b0);
      for (int k = lo; k <= hi; k++) begin
        wr.data[b][8*k +: 8] = $urandom_range(0, 255);
        if ($urandom_range(0, 1)) begin
          wr.wstrb[b][k] = 1'b1;
          any = 1'b1;
        end
      end
    end

    if (!any) begin
      wr.get_beat_addr_and_lane(0, a, lo, hi, 1'b0);
      wr.wstrb[0][lo] = 1'b1;
    end
  endfunction

  task send_write(bit [63:0] addr,
                  svt_axi_transaction::burst_type_enum bt,
                  svt_axi_transaction::burst_size_enum sz,
                  int len,
                  int id,
                  output bit [63:0] w_lo,
                  output bit [63:0] w_hi);
    svt_axi_master_transaction wr;

    `uvm_create(wr)
    wr.port_cfg     = cfg;
    wr.xact_type    = svt_axi_transaction::WRITE;
    wr.atomic_type  = svt_axi_transaction::NORMAL;
    wr.addr         = addr;
    wr.id           = id;
    wr.burst_type   = bt;
    wr.burst_size   = sz;
    wr.burst_length = len;

    wr.data         = new[len];
    wr.wstrb        = new[len];
    wr.data_user    = new[len];
    wr.wvalid_delay = new[len];
    foreach (wr.data_user[i])    wr.data_user[i]    = '0;
    foreach (wr.wvalid_delay[i]) wr.wvalid_delay[i] = 0;

    gen_write_data(wr);
    get_span(wr, w_lo, w_hi);

    if (scb_use_expected())
      scb.expect_write(master_idx, wr);
    `uvm_send(wr)
    get_response(rsp);
    // 给 monitor/scoreboard 留出完成写事务观测和参考 memory 更新的时间，
    // 避免紧接着的读事务在参考 memory 更新前完成。
    #10ns;
  endtask

  task send_read(bit [63:0] addr,
                 svt_axi_transaction::burst_type_enum bt,
                 svt_axi_transaction::burst_size_enum sz,
                 int len,
                 int id);
    svt_axi_master_transaction rd;

    `uvm_create(rd)
    rd.port_cfg     = cfg;
    rd.xact_type    = svt_axi_transaction::READ;
    rd.atomic_type  = svt_axi_transaction::NORMAL;
    rd.addr         = addr;
    rd.id           = id;
    rd.burst_type   = bt;
    rd.burst_size   = sz;
    rd.burst_length = len;

    rd.data         = new[len];
    rd.rresp        = new[len];
    rd.data_user    = new[len];
    rd.rready_delay = new[len];
    foreach (rd.data_user[i])    rd.data_user[i]    = '0;
    foreach (rd.rready_delay[i]) rd.rready_delay[i] = 0;

    if (scb_use_expected())
      scb.expect_read(master_idx, rd);
    `uvm_send(rd)
    get_response(rsp);
    #1ns;
  endtask

  virtual task body();
    svt_configuration base_cfg;
    svt_axi_transaction::burst_type_enum bt, rbt, rbt2;
    svt_axi_transaction::burst_size_enum sz, rsz, rsz2;
    bit [63:0] addr, r_addr, r_addr2;
    bit [63:0] w_lo, w_hi;
    int len, sz_bytes, r_len, r_sz_bytes, r_len2, r_sz_bytes2;
    int id, rid, rid2;

    get_scb();
    p_sequencer.get_cfg(base_cfg);
    if (!$cast(cfg, base_cfg))
      `uvm_fatal("AXI_RAND", "cfg cast to svt_axi_port_configuration failed")

    `uvm_info("AXI_RAND", $sformatf(
      "master[%0d] start: region=0x%0h..0x%0h iterations=%0d",
      master_idx, region_base, region_base + region_bytes - 1,
      num_iterations), UVM_LOW)

    for (int it = 0; it < num_iterations; it++) begin
      // ---------------- random write ----------------
      if (!choose_random_config(addr, bt, sz, len, sz_bytes, 1, 1))
        `uvm_fatal("AXI_RAND", "failed to choose write config")
      id = $urandom_range(0, 3);

      `uvm_info("AXI_RAND", $sformatf(
        "master[%0d] iter=%0d WRITE addr=0x%0h type=%s size=%s len=%0d id=%0d",
        master_idx, it, addr, bt.name(), sz.name(), len, id), UVM_LOW)
      send_write(addr, bt, sz, len, id, w_lo, w_hi);
      `uvm_info("AXI_RAND", $sformatf(
        "master[%0d] iter=%0d WRITE span=0x%0h..0x%0h",
        master_idx, it, w_lo, w_hi), UVM_LOW)

      // ---------------- overlap read: INCR, start near w_hi ----------------
      rsz = choose_burst_size();
      r_sz_bytes = 1 << int'(rsz);
      r_addr = (w_hi / r_sz_bytes) * r_sz_bytes; // <= w_hi
      r_len = $urandom_range(2, 16);             // >= 2 beats -> extends past w_hi
      while (((r_addr + r_len * r_sz_bytes) > (region_base + region_bytes)) &&
             (r_len > 2))
        r_len--;
      rid = $urandom_range(0, 3);

      `uvm_info("AXI_RAND", $sformatf(
        "master[%0d] iter=%0d READ(overlap) addr=0x%0h type=INCR size=%s len=%0d id=%0d covers=[0x%0h..0x%0h]",
        master_idx, it, r_addr, rsz.name(), r_len, rid,
        r_addr, r_addr + r_len * r_sz_bytes - 1), UVM_LOW)
      send_read(r_addr, svt_axi_transaction::INCR, rsz, r_len, rid);

      // ---------------- additional random read ----------------
      if (do_random_read) begin
        if (!choose_random_config(r_addr2, rbt2, rsz2, r_len2, r_sz_bytes2, 1, 1))
          `uvm_fatal("AXI_RAND", "failed to choose random read config")
        rid2 = $urandom_range(0, 3);
        `uvm_info("AXI_RAND", $sformatf(
          "master[%0d] iter=%0d READ(random) addr=0x%0h type=%s size=%s len=%0d id=%0d",
          master_idx, it, r_addr2, rbt2.name(), rsz2.name(), r_len2, rid2), UVM_LOW)
        send_read(r_addr2, rbt2, rsz2, r_len2, rid2);
      end
    end

    `uvm_info("AXI_RAND", $sformatf(
      "master[%0d] done: %0d iterations", master_idx, num_iterations), UVM_LOW)
  endtask

endclass

`endif // GUARD_AMBA_AXI_RAND_SEQ_SV
