// Copyright 2026 Google LLC
// Modifications Copyright 2026 CoreIntuition
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

`ifndef HDL_VERILOG_RVV_DESIGN_RVV_SVH
`include "rvv_backend.svh"
`endif
`ifdef ASSERT_ON
`ifndef RVV_ASSERT__SVH
`include "rvv_backend_sva.svh"
`endif
`endif

`ifndef FPGA_XILINX
/**
 * zvt_mt_bank: Single-Read / Single-Write Byte-Enabled Register Bank for ASIC
 *
 * Implements one conflict-free bank of the Zvt matrix tile register file
 * (16x128b for 64-PE/256-PE or 8x128b for 512-PE) using byte-enabled edff
 * primitives with 0-cycle combinational read to preserve exact cycle timing.
 */
module zvt_mt_bank #(
  parameter int DEPTH      = 16,
  parameter int ADDR_WIDTH = $clog2(DEPTH)
) (
  input  logic                                     clk,
  input  logic                                     rst_n,
  input  logic [ADDR_WIDTH-1:0]                    raddr,
  output logic [`SUBTILE_SIZE*8-1:0]               rdata,
  input  logic [`SUBTILE_SIZE-1:0]                 wen,
  input  logic [ADDR_WIDTH-1:0]                    waddr,
  input  logic [`SUBTILE_SIZE*8-1:0]               wdata
`ifdef RVVI_ON
  ,output logic [DEPTH-1:0][`SUBTILE_SIZE*8-1:0]   mem_out
`endif
);

  logic [DEPTH-1:0][`SUBTILE_SIZE*8-1:0] mem;

  genvar e, h;
  generate
    for (e = 0; e < DEPTH; e++) begin : gen_entry
      wire entry_sel = (waddr == ADDR_WIDTH'(e));
      for (h = 0; h < `SUBTILE_SIZE; h++) begin : gen_byte
        edff #(
          .T (logic [`BYTE_WIDTH-1:0])
        ) mtBankByte (
          .q     (mem[e][h*`BYTE_WIDTH +: `BYTE_WIDTH]),
          .e     (entry_sel && wen[h]),
          .d     (wdata[h*`BYTE_WIDTH +: `BYTE_WIDTH]),
          .clk   (clk),
          .rst_n (rst_n)
        );
      `ifdef ASSERT_ON
        `rvv_forbid($isunknown(mem[e][h*`BYTE_WIDTH +: `BYTE_WIDTH]))
        else $error("MTBANK: data is unknown at entry[%0d][%0d:%0d]", e, 8*h+7, 8*h);
      `endif
      end
    end
  endgenerate

  assign rdata = mem[raddr];

`ifdef RVVI_ON
  assign mem_out = mem;
`endif

endmodule
`endif // !FPGA_XILINX

module zvt_mt (
  clk,
  rst_n,
  readMtIdx,
  readSubIdx,
  readData,
`ifdef RVVI_ON
  rvviMtIdx,
  rvviSubIdx,
  rvviReadData,
`endif 
  writeEn, 
  writeMtIdx,
  writeSubIdx,
  writeData,
  mtModeMvlsuRd,
  mtModeMvlsuWr,
  mtModeZero
);

// interface signals
  input  logic clk;
  input  logic rst_n;
  // read subtile     
  input  logic [`NUM_BLK-1:0][`NUM_BLKPORT-1:0][$clog2(`NUM_MT)-1:0]      readMtIdx;
  input  logic [`NUM_BLK-1:0][`NUM_BLKPORT-1:0][$clog2(`NUM_SUBTILE)-1:0] readSubIdx;
  output logic [`NUM_BLK-1:0][`NUM_BLKPORT-1:0][`SUBTILE_SIZE*8-1:0]      readData;
`ifdef RVVI_ON
  // rvvi read subtile     
  input  logic [`NUM_BLK-1:0][3:0][$clog2(`NUM_MT)-1:0]                          rvviMtIdx;
  input  logic [`NUM_BLK-1:0][3:0][`NUM_SUBTILE/2-1:0][$clog2(`NUM_SUBTILE)-1:0] rvviSubIdx;
  output logic [`NUM_BLK-1:0][3:0][`NUM_SUBTILE/2-1:0][`SUBTILE_SIZE*8-1:0]      rvviReadData;
`endif 
  // write subtile
  input  logic [`NUM_BLK-1:0][`NUM_BLKPORT-1:0][`SUBTILE_SIZE-1:0]        writeEn;  
  input  logic [`NUM_BLK-1:0][`NUM_BLKPORT-1:0][$clog2(`NUM_MT)-1:0]      writeMtIdx;
  input  logic [`NUM_BLK-1:0][`NUM_BLKPORT-1:0][$clog2(`NUM_SUBTILE)-1:0] writeSubIdx;
  input  logic [`NUM_BLK-1:0][`NUM_BLKPORT-1:0][`SUBTILE_SIZE*8-1:0]      writeData;    
  // access mode flags from zvt_ctrl (mutually exclusive; all 0 = PE array)
  input  logic                                                            mtModeMvlsuRd;
  input  logic                                                            mtModeMvlsuWr;
  input  logic                                                            mtModeZero;

// -------------- code start --------------------    
`ifdef FPGA_XILINX
  zvt_mt_fpga u_zvt_mt_fpga (
    .clk          (clk),
    .rst_n        (rst_n),
    .readMtIdx    (readMtIdx),
    .readSubIdx   (readSubIdx),
    .readData     (readData),
  `ifdef RVVI_ON
    .rvviMtIdx    (rvviMtIdx),
    .rvviSubIdx   (rvviSubIdx),
    .rvviReadData (rvviReadData),
  `endif
    .writeEn      (writeEn),
    .writeMtIdx   (writeMtIdx),
    .writeSubIdx  (writeSubIdx),
    .writeData    (writeData)
  );
`else
  localparam int MT_WIDTH        = $clog2(`NUM_MT);
  localparam int SUB_WIDTH       = $clog2(`NUM_SUBTILE);
  localparam int NUM_BANKS       = `NUM_BLK * `NUM_BLKPORT;
  localparam bit USE_BANKED_ASIC =
      (`NUM_MT == 16) && (`NUM_BLK == 4) &&
      (((`TE == 16) && (`NUM_BLKPORT == 4))  ||   // VLEN=128 (64 PE, 16 banks x 16)
       ((`TE == 32) && (`NUM_BLKPORT == 16)) ||   // VLEN=256 (256 PE, 64 banks x 16)
       ((`TE == 32) && (`NUM_BLKPORT == 32)));    // VLEN=256 (512 PE, 128 banks x 8)

  generate
    if (USE_BANKED_ASIC) begin : gen_banked_asic
      localparam int BANK_ID_W   = $clog2(NUM_BANKS);
      localparam int BANK_DEPTH  = (`NUM_MT * `NUM_SUBTILE) / NUM_BANKS;
      localparam int BANK_ADDR_W = $clog2(BANK_DEPTH);
      localparam int PE_FANOUT   = `PROCESS_DELAY;
      localparam int PE_F_W      = $clog2(PE_FANOUT);
      localparam int MVLSU_PORTS = `TE / 4;

      // -----------------------------------------------------------------------
      // Invertible XOR-Folding Bank Hashing (Conflict-Free Across PE/MVLSU/Zero)
      //
      //  - VLEN=128 / 64 PE  (16 banks x 16):
      //      bank_id   = {mt[1], sub[1], mt[0]^sub[3], sub[0]^sub[2]}
      //      bank_addr = {mt[3:2], sub[3:2]}
      //  - VLEN=256 / 256 PE (64 banks x 16):
      //      bank_id   = {mt[1], sub[2], mt[0]^sub[5], sub[3], sub[1]^sub[4], sub[0]}
      //      bank_addr = {mt[3:2], sub[5:4]}
      //  - VLEN=256 / 512 PE (128 banks x 8):
      //      bank_id   = {mt[1], sub[2], mt[0]^sub[5], sub[4], sub[3], sub[1], sub[0]}
      //      bank_addr = {mt[3:2], sub[5]}
      //
      // Because {mt[1], sub[BLK_BIT]} = BLKID is never XORed with readMtId,
      // all 4 systolic PE blocks access disjoint bank quadrants regardless of
      // cross-block readMtId stagger. Within each block, every PE port maps to
      // at most PE_FANOUT (4 for 64/256 PE, 2 for 512 PE) fixed banks.
      // -----------------------------------------------------------------------
      function automatic logic [BANK_ID_W-1:0] get_bank_id(
        input logic [MT_WIDTH-1:0]  mt,
        input logic [SUB_WIDTH-1:0] sub
      );
        logic [5:0] sub_p;
        sub_p = 6'(sub);
        if (`TE == 16) begin
          return BANK_ID_W'({mt[1], sub_p[1], mt[0] ^ sub_p[3], sub_p[0] ^ sub_p[2]});
        end else if (NUM_BANKS == 64) begin
          return BANK_ID_W'({mt[1], sub_p[2], mt[0] ^ sub_p[5], sub_p[3], sub_p[1] ^ sub_p[4], sub_p[0]});
        end else begin
          return BANK_ID_W'({mt[1], sub_p[2], mt[0] ^ sub_p[5], sub_p[4], sub_p[3], sub_p[1], sub_p[0]});
        end
      endfunction

      function automatic logic [BANK_ADDR_W-1:0] get_bank_addr(
        input logic [MT_WIDTH-1:0]  mt,
        input logic [SUB_WIDTH-1:0] sub
      );
        logic [5:0] sub_p;
        sub_p = 6'(sub);
        if (`TE == 16) begin
          return BANK_ADDR_W'({mt[3:2], sub_p[3:2]});
        end else if (NUM_BANKS == 64) begin
          return BANK_ADDR_W'({mt[3:2], sub_p[5:4]});
        end else begin
          return BANK_ADDR_W'({mt[3:2], sub_p[5]});
        end
      endfunction

      function automatic logic [PE_F_W-1:0] get_pe_f(
        input logic [SUB_WIDTH-1:0] sub
      );
        logic [5:0] sub_p;
        sub_p = 6'(sub);
        if (`TE == 16) begin
          return PE_F_W'(sub_p[3:2]);
        end else if (NUM_BANKS == 64) begin
          return PE_F_W'(sub_p[5:4]);
        end else begin
          return PE_F_W'(sub_p[5]);
        end
      endfunction

      function automatic int pe_bank_id(input int b, input int p, input int f);
        if (`TE == 16) begin
          return ((b & 3) << 2) | ((((p & 1) ^ ((f >> 1) & 1)) << 1) | (((p >> 1) & 1) ^ (f & 1)));
        end else if (NUM_BANKS == 64) begin
          return ((b & 3) << 4) | (((p & 1) ^ ((f >> 1) & 1)) << 3) | (((p >> 3) & 1) << 2) |
                 ((((p >> 2) & 1) ^ (f & 1)) << 1) | ((p >> 1) & 1);
        end else begin
          return ((b & 3) << 5) | (((p & 1) ^ (f & 1)) << 4) | (((p >> 4) & 1) << 3) |
                 (((p >> 3) & 1) << 2) | (((p >> 2) & 1) << 1) | ((p >> 1) & 1);
        end
      endfunction

      function automatic int pe_port_for_bank(input int k, input int f);
        if (`TE == 16) begin
          return ((((k & 1) ^ (f & 1)) << 1) | (((k >> 1) & 1) ^ ((f >> 1) & 1)));
        end else if (NUM_BANKS == 64) begin
          return (((k >> 2) & 1) << 3) | ((((k >> 1) & 1) ^ (f & 1)) << 2) |
                 ((k & 1) << 1) | (((k >> 3) & 1) ^ ((f >> 1) & 1));
        end else begin
          return (((k >> 3) & 1) << 4) | (((k >> 2) & 1) << 3) |
                 (((k >> 1) & 1) << 2) | ((k & 1) << 1) | (((k >> 4) & 1) ^ (f & 1));
        end
      endfunction

      // Compile-time reachability filter for vtzero ports (eliminates >85% of
      // unreachable (blk, port) comparators per bank at elaboration time).
      function automatic bit zero_can_hit_bank(input int blk, input int p, input int k);
        bit e8, e16, e32;
        if (`TE == 16) begin
          e8  = (p == 0) && (((k >> 2) & 1) == ((blk >> 1) & 1));
          e16 = (p < 2)  && (((k >> 2) & 1) == (p & 1));
          e32 = (((k >> 3) & 1) == ((blk >> 1) & 1)) && (((k >> 2) & 1) == ((p >> 1) & 1));
          return e8 || e16 || e32;
        end else if (NUM_BANKS == 64) begin
          e8  = (p < 4) && (((k >> 2) & 1) == ((p >> 1) & 1)) &&
                (((k >> 4) & 1) == (p & 1)) && ((k & 1) == (blk & 1));
          e16 = (p < 8) && (((k >> 2) & 1) == ((p >> 2) & 1)) &&
                (((k >> 4) & 1) == ((p >> 1) & 1)) && ((k & 1) == (blk & 1));
          e32 = (((k >> 5) & 1) == ((blk >> 1) & 1)) && (((k >> 2) & 1) == ((p >> 3) & 1)) &&
                (((k >> 4) & 1) == ((p >> 2) & 1)) && ((k & 1) == (p & 1));
          return e8 || e16 || e32;
        end else begin
          e8  = (p < 8) && (((k >> 2) & 3) == ((p >> 1) & 3)) &&
                (((k >> 5) & 1) == (p & 1)) && ((k & 3) == (blk & 3));
          e16 = (p < 16) && (((k >> 2) & 3) == ((p >> 2) & 3)) &&
                (((k >> 5) & 1) == ((p >> 1) & 1)) && (((k >> 1) & 1) == (p & 1)) &&
                ((k & 1) == (blk & 1));
          e32 = (((k >> 6) & 1) == ((blk >> 1) & 1)) && (((k >> 2) & 3) == ((p >> 3) & 3)) &&
                (((k >> 5) & 1) == ((p >> 2) & 1)) && ((k & 3) == (p & 3));
          return e8 || e16 || e32;
        end
      endfunction

      // Bank signals
      logic [NUM_BANKS-1:0][BANK_ADDR_W-1:0]      bank_raddr;
      logic [NUM_BANKS-1:0][`SUBTILE_SIZE*8-1:0]  bank_rdata;
      logic [NUM_BANKS-1:0][`SUBTILE_SIZE-1:0]    bank_wen;
      logic [NUM_BANKS-1:0][BANK_ADDR_W-1:0]      bank_waddr;
      logic [NUM_BANKS-1:0][`SUBTILE_SIZE*8-1:0]  bank_wdata;
    `ifdef RVVI_ON
      logic [NUM_BANKS-1:0][BANK_DEPTH-1:0][`SUBTILE_SIZE*8-1:0] bank_mem;
    `endif

      // Precompute mvlsu bank IDs, addresses, and active read enables once
      // (only TE/4 = 4 or 8 ports). Port m=0 is always active in mvlsu read
      // modes; ports m>0 are unused when (readMtIdx, readSubIdx) == (0, 0),
      // so gating prevents unused zero ports from stomping bank_raddr[0].
      logic [MVLSU_PORTS-1:0]                  mvlsu_rd_active;
      logic [MVLSU_PORTS-1:0][BANK_ID_W-1:0]   mvlsu_rd_bid;
      logic [MVLSU_PORTS-1:0][BANK_ADDR_W-1:0] mvlsu_rd_baddr;
      logic [MVLSU_PORTS-1:0][BANK_ID_W-1:0]   mvlsu_wr_bid;
      logic [MVLSU_PORTS-1:0][BANK_ADDR_W-1:0] mvlsu_wr_baddr;

      always_comb begin
        for (int m = 0; m < MVLSU_PORTS; m++) begin
          mvlsu_rd_active[m] = (m == 0) || (readMtIdx[0][m] != '0) || (readSubIdx[0][m] != '0);
          mvlsu_rd_bid[m]    = get_bank_id  (readMtIdx [0][m], readSubIdx [0][m]);
          mvlsu_rd_baddr[m]  = get_bank_addr(readMtIdx [0][m], readSubIdx [0][m]);
          mvlsu_wr_bid[m]    = get_bank_id  (writeMtIdx[0][m], writeSubIdx[0][m]);
          mvlsu_wr_baddr[m]  = get_bank_addr(writeMtIdx[0][m], writeSubIdx[0][m]);
        end
      end

      // Per-bank steering and storage instantiation
      genvar k;
      for (k = 0; k < NUM_BANKS; k++) begin : gen_bank
        localparam int BLK_K = k >> (BANK_ID_W - 2);

        // Read address steering:
        // - In PE mode, all ports in block BLK_K share identical (mt[3:2], readMtId)
        //   so bank_raddr[k] is a direct 4-bit (or 3-bit) wire from port 0.
        // - In mvlsu read mode, select from active MVLSU_PORTS (4 or 8) block-0 ports.
        always_comb begin
          if (mtModeMvlsuRd) begin
            bank_raddr[k] = '0;
            for (int m = 0; m < MVLSU_PORTS; m++) begin
              if (mvlsu_rd_active[m] && (mvlsu_rd_bid[m] == BANK_ID_W'(k))) begin
                bank_raddr[k] = mvlsu_rd_baddr[m];
              end
            end
          end else begin
            bank_raddr[k] = get_bank_addr(readMtIdx[BLK_K][0], readSubIdx[BLK_K][0]);
          end
        end

        // Write steering (PE: 4-or-2 fixed ports; mvlsu: 4-or-8 ports; zero: wdata='0)
        always_comb begin
          bank_wen[k]   = '0;
          bank_waddr[k] = '0;
          bank_wdata[k] = '0;

          if (mtModeMvlsuWr) begin
            for (int m = 0; m < MVLSU_PORTS; m++) begin
              if (|writeEn[0][m] && (mvlsu_wr_bid[m] == BANK_ID_W'(k))) begin
                bank_wen[k]   = writeEn[0][m];
                bank_waddr[k] = mvlsu_wr_baddr[m];
                bank_wdata[k] = writeData[0][m];
              end
            end
          end else if (mtModeZero) begin
            bank_wdata[k] = '0;
            for (int b = 0; b < `NUM_BLK; b++) begin
              for (int p = 0; p < `NUM_BLKPORT; p++) begin
                if (zero_can_hit_bank(b, p, k)) begin
                  if (|writeEn[b][p] && (get_bank_id(writeMtIdx[b][p], writeSubIdx[b][p]) == BANK_ID_W'(k))) begin
                    bank_wen[k]   = writeEn[b][p];
                    bank_waddr[k] = get_bank_addr(writeMtIdx[b][p], writeSubIdx[b][p]);
                  end
                end
              end
            end
          end else begin
            for (int f = 0; f < PE_FANOUT; f++) begin
              if (|writeEn[BLK_K][pe_port_for_bank(k, f)] &&
                  (get_pe_f(writeSubIdx[BLK_K][pe_port_for_bank(k, f)]) == PE_F_W'(f))) begin
                bank_wen[k]   = writeEn[BLK_K][pe_port_for_bank(k, f)];
                bank_waddr[k] = get_bank_addr(writeMtIdx[BLK_K][pe_port_for_bank(k, f)],
                                              writeSubIdx[BLK_K][pe_port_for_bank(k, f)]);
                bank_wdata[k] = writeData[BLK_K][pe_port_for_bank(k, f)];
              end
            end
          end
        end

        zvt_mt_bank #(
          .DEPTH      (BANK_DEPTH),
          .ADDR_WIDTH (BANK_ADDR_W)
        ) u_bank (
          .clk     (clk),
          .rst_n   (rst_n),
          .raddr   (bank_raddr[k]),
          .rdata   (bank_rdata[k]),
          .wen     (bank_wen[k]),
          .waddr   (bank_waddr[k]),
          .wdata   (bank_wdata[k])
        `ifdef RVVI_ON
          ,.mem_out (bank_mem[k])
        `endif
        );
      end

      // Read output demultiplexing:
      // - Block 0 ports 0..MVLSU_PORTS-1 support mvlsu full-bank read OR PE 4:1/2:1 read.
      // - All remaining ports only ever perform PE reads (pure 4:1 or 2:1 mux).
      genvar gb, gp;
      for (gb = 0; gb < `NUM_BLK; gb++) begin : gen_rd_blk
        for (gp = 0; gp < `NUM_BLKPORT; gp++) begin : gen_rd_port
          logic [PE_FANOUT-1:0][`SUBTILE_SIZE*8-1:0] pe_rd_candidates;
          logic [`SUBTILE_SIZE*8-1:0]                pe_rd_data;

          for (genvar gf = 0; gf < PE_FANOUT; gf++) begin : gen_rd_cand
            assign pe_rd_candidates[gf] = bank_rdata[pe_bank_id(gb, gp, gf)];
          end
          assign pe_rd_data = pe_rd_candidates[get_pe_f(readSubIdx[gb][gp])];

          if ((gb == 0) && (gp < MVLSU_PORTS)) begin : gen_mvlsu_rd_mux
            assign readData[gb][gp] = mtModeMvlsuRd ? bank_rdata[mvlsu_rd_bid[gp]] : pe_rd_data;
          end else begin : gen_pe_only_rd
            assign readData[gb][gp] = pe_rd_data;
          end
        end
      end

    `ifdef RVVI_ON
      // RVVI verification readback directly from bank storage (no shadow FF duplication)
      always_comb begin
        for (int i = 0; i < `NUM_BLK; i++) begin
          for (int j = 0; j < 4; j++) begin
            for (int s = 0; s < `NUM_SUBTILE/2; s++) begin
              rvviReadData[i][j][s] =
                  bank_mem[get_bank_id  (rvviMtIdx[i][j], rvviSubIdx[i][j][s])]
                          [get_bank_addr(rvviMtIdx[i][j], rvviSubIdx[i][j][s])];
            end
          end
        end
      end
    `endif

    `ifdef ASSERT_ON
      logic [NUM_BANKS-1:0][NUM_BANKS-1:0] bank_wr_req;
      always_comb begin
        bank_wr_req = '0;
        for (int b = 0; b < `NUM_BLK; b++) begin
          for (int p = 0; p < `NUM_BLKPORT; p++) begin
            if (|writeEn[b][p]) begin
              bank_wr_req[get_bank_id(writeMtIdx[b][p], writeSubIdx[b][p])][b*`NUM_BLKPORT + p] = 1'b1;
            end
          end
        end
      end

      for (genvar ab = 0; ab < NUM_BANKS; ab++) begin : gen_assert_wr
        property p_exclusive_bank_write;
          @(posedge clk) disable iff (!rst_n)
          $onehot0(bank_wr_req[ab]);
        endproperty
        assert property (p_exclusive_bank_write)
          else $error("ZVT_MT FATAL ERROR: Bank %0d has concurrent write port collisions!", ab);
      end
    `endif

    end else begin : gen_fallback_unbanked
      // Generic fallback for non-standard TE/COMPRATIO configurations
      logic [`NUM_MT-1:0][`NUM_SUBTILE-1:0][`SUBTILE_SIZE-1:0]   wen;
      logic [`NUM_MT-1:0][`NUM_SUBTILE-1:0][`SUBTILE_SIZE*8-1:0] wdata;
      logic [`NUM_MT-1:0][`NUM_SUBTILE-1:0][`SUBTILE_SIZE*8-1:0] mt;

      always_comb begin
        wen      = 'b0;
        wdata    = 'b0;
        readData = 'b0;

        for (int i = 0; i < `NUM_BLK; i++) begin : block_addr
          for (int j = 0; j < `NUM_BLKPORT; j++) begin : block_subtile_addr
            if (|writeEn[i][j]) begin
              wen[  writeMtIdx[i][j]][writeSubIdx[i][j]] = writeEn[i][j];
              wdata[writeMtIdx[i][j]][writeSubIdx[i][j]] = writeData[i][j];
            end
            readData[i][j] = mt[readMtIdx[i][j]][readSubIdx[i][j]];
          end
        end
      end

    `ifdef RVVI_ON
      always_comb begin
        for (int i = 0; i < `NUM_BLK; i++) begin
          for (int j = 0; j < 4; j++) begin
            for (int s = 0; s < `NUM_SUBTILE/2; s++) begin
              rvviReadData[i][j][s] = mt[rvviMtIdx[i][j]][rvviSubIdx[i][j][s]];
            end
          end
        end
      end
    `endif

      zvt_mt_reg mtReg (
        .clk    (clk),
        .rst_n  (rst_n),
        .wen    (wen),
        .wdata  (wdata),
        .mt     (mt)
      );
    end
  endgenerate
`endif

endmodule
