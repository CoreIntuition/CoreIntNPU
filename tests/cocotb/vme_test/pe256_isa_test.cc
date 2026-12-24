// Copyright 2026 CoreIntuition
// SPDX-License-Identifier: Apache-2.0
//
// 256-PE (VLEN=256, TE=32) full-core ISA verification firmware covering:
//   1. BF16 RVBNA overflow & fflags/fcsr parity (including ROD overflow -> +/-Inf
//      and non-ROD FP32 RTZ overflow -> +FLT_MAX, plus NX/UF/DZ preservation).
//   2. Zvt v0.5 spec exceptions (SEW=8 TWIDEN=2 -> vill, vstart != 0 on
//      vtmms/vtfmm/vtzero, vtdiscard on MS=Off / vill=1 / legal mtwiden=0)
//      and separately recorded project-specific vtdiscard vstart != 0 constraint.
//   3. Cross-TEW tile punning (TE=32) and explicit RVV v0.t masking across
//      all 256-bit vector lanes and into Zvt tile moves.
//   4. Misaligned scalar (lh/lhu/lw/sh/sw), vector (vle*/vse* + masked), and
//      Zvt tile (vtle*/vtse*) loads/stores across 32-byte bus boundaries.

#include <riscv_vector.h>

#include <cstdint>

#include "vme_test_utils.h"

extern "C" {

static constexpr uint32_t kTe                    = 32u;  // VLEN=256 -> TE = 256/8 = 32
static constexpr uint32_t kVtypeSew8Lmul1        = 0xC0u;
static constexpr uint32_t kVtypeSew16Lmul2       = 0x0C9u;
static constexpr uint32_t kVtypeSew16Lmul2Altfmt = 0x1C9u;
static constexpr uint32_t kVtypeSew32Lmul4       = 0xD2u;

struct Bf16FflagsRecord {
  uint32_t result_00;     // tile[0, 0] FP32 bits
  uint32_t result_17_19;  // tile[17, 19] FP32 bits (crosses TE/2=16 into PE block 3)
  uint32_t fflags_after;  // fflags[4:0]
  uint32_t fcsr_after;    // fcsr[7:0]
};

struct ExcRecord {
  uint32_t traps_delta;
  uint32_t mcause;
  uint32_t mtval;
  uint32_t aux0;
  uint32_t aux1;
  uint32_t aux2;
};

// Shared data buffers (sized conservatively for 32 KiB DTCM).
alignas(64) uint8_t in_buf[4096] __attribute__((section(".data")))   = {};
alignas(64) uint8_t out_buf[10240] __attribute__((section(".data"))) = {};

// Structured result tables inspected by pe256_isa_test.py on both RTL & MPACT.
Bf16FflagsRecord bf16_records[8] __attribute__((section(".data"))) = {};
ExcRecord exc_records[12] __attribute__((section(".data")))        = {};

// Explicit RVV masking outputs (all 256-bit lanes).
alignas(64) uint8_t mask_vadd_e8_out[32] __attribute__((section(".data")))   = {};
alignas(64) uint32_t mask_vle32_out[32] __attribute__((section(".data")))    = {};
alignas(64) uint32_t mask_vse32_out[32] __attribute__((section(".data")))    = {};
alignas(64) uint32_t mask_vfadd_f32_out[16] __attribute__((section(".data"))) = {};
alignas(64) uint32_t mask_zvt_vtmv_out[32] __attribute__((section(".data"))) = {};
ExcRecord mask_vtle8_vm0_rec __attribute__((section(".data")))               = {};

// Misaligned check summary counters (checked by both firmware and Python).
volatile uint32_t misalign_fail_mask __attribute__((section(".data")))    = 0;
volatile uint32_t misalign_fail_first __attribute__((section(".data")))   = 0xFFFFFFFFu;
volatile uint32_t misalign_checks_run __attribute__((section(".data")))   = 0;
volatile uint32_t misalign_tile_traps __attribute__((section(".data")))   = 0;
volatile uint32_t misalign_scalar_traps __attribute__((section(".data"))) = 0;
volatile uint32_t misalign_vec_traps __attribute__((section(".data")))    = 0;

// Trap telemetry written by recoverable isr_handler.
volatile uint32_t trap_count __attribute__((section(".data")))  = 0;
volatile uint32_t last_mcause __attribute__((section(".data"))) = 0;
volatile uint32_t last_mtval __attribute__((section(".data")))  = 0;
volatile uint32_t last_mepc __attribute__((section(".data")))   = 0;
volatile uint32_t last_vstart __attribute__((section(".data"))) = 0;

volatile test_func_t test_fn __attribute__((section(".data"))) = nullptr;

__attribute__((interrupt)) void isr_handler(void) {
  uint32_t mcause, mtval, mepc, vstart;
  asm volatile(
      "csrr %[mcause], mcause\n"
      "csrr %[mtval], mtval\n"
      "csrr %[mepc], mepc\n"
      "csrr %[vstart], vstart\n"
      : [mcause] "=r"(mcause), [mtval] "=r"(mtval), [mepc] "=r"(mepc), [vstart] "=r"(vstart));
  last_mcause = mcause;
  last_mtval  = mtval;
  last_mepc   = mepc;
  last_vstart = vstart;
  trap_count  = trap_count + 1u;
  mepc += 4u;
  asm volatile("csrw mepc, %0" : : "r"(mepc));
}

static inline uint32_t make_tss(uint32_t tile, uint32_t pattern, uint32_t slice) {
  return ((tile & 0xFu) << 27) | ((pattern & 1u) << 24) | (slice & 0x1Fu);
}

static inline uint32_t read_mstatus_ms(void) {
  uint32_t ms;
  asm volatile("csrr %0, mstatus" : "=r"(ms));
  return (ms >> 29) & 0x3u;
}

static inline void set_mstatus_ms(uint32_t state) {
  asm volatile(
      "li t0, (3 << 29)\n"
      "csrc mstatus, t0\n"
      "slli t0, %[st], 29\n"
      "csrs mstatus, t0\n"
      :
      : [st] "r"(state & 0x3u)
      : "t0");
}

static inline uint32_t read_fflags(void) {
  uint32_t v;
  asm volatile("csrr %0, fflags" : "=r"(v));
  return v;
}

static inline uint32_t read_fcsr(void) {
  uint32_t v;
  asm volatile("csrr %0, fcsr" : "=r"(v));
  return v;
}

static inline void write_fcsr(uint32_t v) { asm volatile("csrw fcsr, %0" : : "r"(v)); }

static inline uint32_t read_vstart(void) {
  uint32_t v;
  asm volatile("csrr %0, vstart" : "=r"(v));
  return v;
}

static inline void write_vstart(uint32_t v) { asm volatile("csrw vstart, %0" : : "r"(v)); }

static __attribute__((noinline)) void vme_configure_dim(uint32_t tm, uint32_t tk, uint32_t mtwiden,
                                                        uint32_t sew_code, uint32_t tn) {
  uint32_t mtype = MtypeValue(tm, tk, mtwiden);
  uint32_t vtype = 0xC0u | ((sew_code & 0x7u) << 3);
  asm volatile(
      ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"  // msetmtype
      ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn], x0\n"           // msettn
      :
      : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn] "r"(tn)
      : "vl", "vtype");
}

static __attribute__((noinline)) void vtmv_tv_e32_row(uint32_t tile, uint32_t row,
                                                      const uint32_t *src) {
  vme_msetmtype(MtypeValue(kTe, 1u, 1u), kVtypeSew32Lmul4);
  (void)vme_msettn(kTe);
  uint32_t tss = make_tss(tile, 0u, row);
  asm volatile(
      "vle32.v v4, (%[src])\n"
      ".insn r 0b1010111, 0b110, 0b0101111, x0, %[tss], x4\n"  // vtmv.t.v
      :
      : [src] "r"(src), [tss] "r"(tss), "m"(*(const uint32_t(*)[kTe])src)
      : "v4", "v5", "v6", "v7");
}

static __attribute__((noinline)) void vtmv_vt_e32_row(uint32_t tile, uint32_t row, uint32_t *dst) {
  vme_msetmtype(MtypeValue(kTe, 1u, 1u), kVtypeSew32Lmul4);
  (void)vme_msettn(kTe);
  uint32_t tss = make_tss(tile, 0u, row);
  asm volatile(
      ".insn r 0b1010111, 0b110, 0b0100001, x4, %[tss], x31\n"  // vtmv.v.t
      "vse32.v v4, (%[dst])\n"
      : "=m"(*(uint32_t(*)[kTe])dst)
      : [dst] "r"(dst), [tss] "r"(tss)
      : "v4", "v5", "v6", "v7");
}

static __attribute__((noinline)) void vtle8_slices(uint32_t tile, uint32_t pattern,
                                                   const uint8_t *buf) {
  for (uint32_t s = 0; s < kTe; ++s) {
    uint32_t tss       = make_tss(tile, pattern, s);
    const uint8_t *ptr = buf + s * kTe;
    asm volatile(".insn r 0b0000111, 0b111, 0b0001001, zero, %[ptr], %[tss]\n"
                 :
                 : [ptr] "r"(ptr), [tss] "r"(tss), "m"(*(const uint8_t(*)[kTe])ptr));
  }
}

static __attribute__((noinline)) void vtle16_slices(uint32_t tile, uint32_t pattern,
                                                    const uint8_t *buf) {
  for (uint32_t s = 0; s < kTe; ++s) {
    uint32_t tss       = make_tss(tile, pattern, s);
    const uint8_t *ptr = buf + s * (2u * kTe);
    asm volatile(".insn r 0b0000111, 0b111, 0b0011001, zero, %[ptr], %[tss]\n"
                 :
                 : [ptr] "r"(ptr), [tss] "r"(tss), "m"(*(const uint8_t(*)[2u * kTe])ptr));
  }
}

static __attribute__((noinline)) void vtse16_slices(uint32_t tile, uint32_t pattern, uint8_t *buf) {
  for (uint32_t s = 0; s < kTe; ++s) {
    uint32_t tss = make_tss(tile, pattern, s);
    uint8_t *ptr = buf + s * (2u * kTe);
    asm volatile(".insn r 0b0100111, 0b111, 0b0011001, zero, %[ptr], %[tss]\n"
                 : "=m"(*(uint8_t(*)[2u * kTe])ptr)
                 : [ptr] "r"(ptr), [tss] "r"(tss));
  }
}

static __attribute__((noinline)) void vtse32_slices(uint32_t tile, uint32_t pattern, uint8_t *buf) {
  for (uint32_t s = 0; s < kTe; ++s) {
    uint32_t tss = make_tss(tile, pattern, s);
    uint8_t *ptr = buf + s * (4u * kTe);
    asm volatile(".insn r 0b0100111, 0b111, 0b0101001, zero, %[ptr], %[tss]\n"
                 : "=m"(*(uint8_t(*)[4u * kTe])ptr)
                 : [ptr] "r"(ptr), [tss] "r"(tss));
  }
}

// =============================================================================
// Subtest 1: BF16 overflow & fflags/fcsr parity on 256-PE (TE=32)
// =============================================================================
static void run_bf16_case(uint32_t idx, uint32_t init_fcsr, uint32_t acc_bits, uint16_t a0,
                          uint16_t a1, uint16_t b0, uint16_t b1) {
  alignas(64) uint32_t row_buf[kTe];
  alignas(64) uint16_t a_k0[kTe];
  alignas(64) uint16_t a_k1[kTe];
  alignas(64) uint16_t b_k0[kTe];
  alignas(64) uint16_t b_k1[kTe];

  for (uint32_t i = 0; i < kTe; ++i) {
    row_buf[i] = 0u;
    a_k0[i]    = 0u;
    a_k1[i]    = 0u;
    b_k0[i]    = 0u;
    b_k1[i]    = 0u;
  }

  // Zero entire mt0 first so inactive lanes stay clean (0.0) and never raise
  // spurious OF/NV flags.
  vme_msetmtype(MtypeValue(kTe, 1u, 1u), kVtypeSew32Lmul4);
  (void)vme_msettn(kTe);
  asm volatile(".word %0\n" : : "i"(ZvtVtzeroWord(0)) : "memory");

  // Populate BOTH lane [0, 0] (PE block 0) and lane [17, 19] (PE block 3).
  row_buf[0] = acc_bits;
  vtmv_tv_e32_row(0u, 0u, row_buf);
  row_buf[0]  = 0u;
  row_buf[19] = acc_bits;
  vtmv_tv_e32_row(0u, 17u, row_buf);

  a_k0[0]  = a0;
  a_k1[0]  = a1;
  b_k0[0]  = b0;
  b_k1[0]  = b1;
  a_k0[17] = a0;
  a_k1[17] = a1;
  b_k0[19] = b0;
  b_k1[19] = b1;

  vme_msetmtype(MtypeValue(kTe, 2u, 2u), kVtypeSew16Lmul2Altfmt);
  (void)vme_msettm(20u);
  (void)vme_msettn(kTe);
  asm volatile(
      "vle16.v v8,  (%[ak0])\n"
      "vle16.v v12, (%[ak1])\n"
      "vle16.v v16, (%[bk0])\n"
      "vle16.v v20, (%[bk1])\n"
      :
      : [ak0] "r"(a_k0), [ak1] "r"(a_k1), [bk0] "r"(b_k0), [bk1] "r"(b_k1)
      : "v8", "v9", "v12", "v13", "v16", "v17", "v20", "v21", "memory");
  (void)vme_msettn(20u);

  if (init_fcsr != 0xFFFFFFFFu) {
    write_fcsr(init_fcsr);
  }
  asm volatile(".word %0\n" : : "i"(ZvtMatmulFpWord(0, /*alt=*/true)) : "memory");

  uint32_t ff = read_fflags();
  uint32_t fc = read_fcsr();

  vtmv_vt_e32_row(0u, 0u, row_buf);
  uint32_t r00 = row_buf[0];
  vtmv_vt_e32_row(0u, 17u, row_buf);
  uint32_t r1719 = row_buf[19];

  bf16_records[idx].result_00    = r00;
  bf16_records[idx].result_17_19 = r1719;
  bf16_records[idx].fflags_after = ff;
  bf16_records[idx].fcsr_after   = fc;
}

VME_SUBTEST(subtest_bf16_fflags) {
  // [0] overflow_acc (+): 0x7f000000 + 2^127 * 1.0 -> +Inf (0x7f800000), OF (0x04)
  run_bf16_case(0u, 0x00u, 0x7F000000u, 0x7F00u, 0x0000u, 0x3F80u, 0x0000u);

  // [1] overflow_acc (-): 0xff000000 + (-2^127) * 1.0 -> -Inf (0xff800000), OF (0x04)
  run_bf16_case(1u, 0x00u, 0xFF000000u, 0xFF00u, 0x0000u, 0x3F80u, 0x0000u);

  // [2] overflow_dot: 0.0 + max_bf16 * max_bf16 -> +Inf (0x7f800000), OF (0x04)
  run_bf16_case(2u, 0x00u, 0x00000000u, 0x7F7Fu, 0x0000u, 0x7F7Fu, 0x0000u);

  // [3] 0 * Inf: 0.0 + 0.0 * +Inf -> canonical qNaN (0x7fc00000), NV (0x10)
  run_bf16_case(3u, 0x00u, 0x00000000u, 0x0000u, 0x0000u, 0x7F80u, 0x0000u);

  // [4] Pre-set DZ|UF|NX (0x0B) preserved across inexact RTO normal BF16 matmul
  //     1.0 + (2^-12)*(2^-12) -> 0x3f800001 (RTO), fflags remains 0x0B.
  run_bf16_case(4u, 0x0Bu, 0x3F800000u, 0x3980u, 0x0000u, 0x3980u, 0x0000u);

  // [5] Pre-set frm=RDN (2<<5) | DZ|UF|NX (0x0B) = 0x4B; overflow_acc under ROD
  //     still yields +Inf (0x7f800000, ignoring frm=RDN) and ORs OF -> fcsr=0x4F.
  run_bf16_case(5u, (2u << 5) | 0x0Bu, 0x7F000000u, 0x7F00u, 0x0000u, 0x3F80u, 0x0000u);

  // [6] Continuing from fcsr=0x4F (do not rewrite fcsr), run 0 * Inf -> qNaN,
  //     ORs NV -> fcsr=0x5F (all 5 flags set, frm=RDN intact).
  run_bf16_case(6u, 0xFFFFFFFFu, 0x00000000u, 0x0000u, 0x0000u, 0x7F80u, 0x0000u);

  // [7] Non-ROD FP32 vtfmm.tvv under frm=RTZ (1<<5): 0x7f000000 + 2^127 * 1.0
  //     MUST saturate to +FLT_MAX (0x7f7fffff) + OF (0x04), proving the ROD fix
  //     in zvt_pe_adder_fp_lane.sv preserves IEEE RTZ for non-ROD modes.
  {
    alignas(64) uint32_t row_buf[kTe];
    alignas(64) uint32_t a_f32[kTe];
    alignas(64) uint32_t b_f32[kTe];
    for (uint32_t i = 0; i < kTe; ++i) {
      row_buf[i] = 0u;
      a_f32[i]   = 0u;
      b_f32[i]   = 0u;
    }

    vme_msetmtype(MtypeValue(kTe, 1u, 1u), kVtypeSew32Lmul4);
    (void)vme_msettn(kTe);
    asm volatile(".word %0\n" : : "i"(ZvtVtzeroWord(0)) : "memory");

    row_buf[0] = 0x7F000000u;
    vtmv_tv_e32_row(0u, 0u, row_buf);
    row_buf[0]  = 0u;
    row_buf[19] = 0x7F000000u;
    vtmv_tv_e32_row(0u, 17u, row_buf);

    a_f32[0]  = 0x7F000000u;
    b_f32[0]  = 0x3F800000u;
    a_f32[17] = 0x7F000000u;
    b_f32[19] = 0x3F800000u;

    vme_msetmtype(MtypeValue(20u, 1u, 1u), kVtypeSew32Lmul4);
    (void)vme_msettn(kTe);
    asm volatile(
        "vle32.v v8,  (%[a])\n"
        "vle32.v v16, (%[b])\n"
        :
        : [a] "r"(a_f32), [b] "r"(b_f32)
        : "v8", "v9", "v10", "v11", "v16", "v17", "v18", "v19", "memory");
    (void)vme_msettn(20u);

    write_fcsr(1u << 5);  // frm = RTZ, fflags = 0
    asm volatile(".word %0\n" : : "i"(ZvtMatmulFpWord(0, /*alt=*/false)) : "memory");

    uint32_t ff = read_fflags();
    uint32_t fc = read_fcsr();

    vtmv_vt_e32_row(0u, 0u, row_buf);
    uint32_t r00 = row_buf[0];
    vtmv_vt_e32_row(0u, 17u, row_buf);
    uint32_t r1719 = row_buf[19];

    bf16_records[7].result_00    = r00;
    bf16_records[7].result_17_19 = r1719;
    bf16_records[7].fflags_after = ff;
    bf16_records[7].fcsr_after   = fc;
  }
}

// =============================================================================
// Subtest 2: Zvt v0.5 spec exceptions + project-specific vtdiscard vstart != 0
// =============================================================================
VME_SUBTEST(subtest_zvt_exceptions) {
  alignas(64) uint32_t row_buf[kTe];
  for (uint32_t i = 0; i < kTe; ++i) {
    row_buf[i] = 0x12345678u;
  }

  // --- Zvt v0.5 SPEC CHECKS [0..8] ---

  // [0] SEW=8, TWIDEN=2 (mtwiden=2) via msetmtype -> sets vill=1, mtype=0, vl=0 (no trap)
  {
    set_mstatus_ms(3u);
    uint32_t prev = trap_count;
    vme_msetmtype(MtypeValue(16u, 2u, 2u), 0x00u);  // SEW=8, mtwiden=2 (TWIDEN=2)
    exc_records[0] = {trap_count - prev, 0u, 0u, vme_read_vtype(), vme_read_mtype(),
                      vme_read_vl()};
  }

  // [1] SEW=8, TWIDEN=2 (mtwiden=2) via msetmtypei -> sets vill=1, mtype=0, vl=0 (no trap)
  // Encoding: funct7=0b1000100, rs2=x4 (vsew=00, 3'b100), rs1=x2 (3'b000, mtwiden=10), rd=x0
  {
    uint32_t prev = trap_count;
    asm volatile(".insn r 0b1010111, 0b111, 0b1000100, x0, x2, x4\n" ::: "vl", "vtype", "memory");
    exc_records[1] = {trap_count - prev, 0u, 0u, vme_read_vtype(), vme_read_mtype(),
                      vme_read_vl()};
  }

  // [2] vstart != 0 triggers illegal instruction on vtmms.tvv (SEW=8, mtwiden=3)
  {
    vtmv_tv_e32_row(0u, 0u, row_buf);
    vme_msetmtype(MtypeValue(4u, 4u, 3u), kVtypeSew8Lmul1);
    (void)vme_msettn(4u);
    uint32_t prev = trap_count;
    last_mcause   = 0u;
    last_mtval    = 0u;
    last_vstart   = 0u;
    write_vstart(1u);
    asm volatile(".word %0\n" : : "i"(ZvtMatmulIntWord(0, /*signed_a=*/true)) : "memory");
    write_vstart(0u);
    uint32_t check_row[kTe];
    vtmv_vt_e32_row(0u, 0u, check_row);
    exc_records[2] = {trap_count - prev, last_mcause, last_mtval, check_row[0], last_vstart, 0u};
  }

  // [3] vstart != 0 triggers illegal instruction on vtfmm.alt.tvv (BF16, SEW=16, mtwiden=2)
  {
    vtmv_tv_e32_row(0u, 0u, row_buf);
    vme_msetmtype(MtypeValue(4u, 2u, 2u), kVtypeSew16Lmul2Altfmt);
    (void)vme_msettn(4u);
    uint32_t prev = trap_count;
    last_mcause   = 0u;
    last_mtval    = 0u;
    last_vstart   = 0u;
    write_vstart(1u);
    asm volatile(".word %0\n" : : "i"(ZvtMatmulFpWord(0, /*alt=*/true)) : "memory");
    write_vstart(0u);
    uint32_t check_row[kTe];
    vtmv_vt_e32_row(0u, 0u, check_row);
    exc_records[3] = {trap_count - prev, last_mcause, last_mtval, check_row[0], last_vstart, 0u};
  }

  // [4] vstart != 0 triggers illegal instruction on vtfmm.tvv (FP32, SEW=32, mtwiden=1)
  {
    vtmv_tv_e32_row(0u, 0u, row_buf);
    vme_msetmtype(MtypeValue(4u, 1u, 1u), kVtypeSew32Lmul4);
    (void)vme_msettn(4u);
    uint32_t prev = trap_count;
    last_mcause   = 0u;
    last_mtval    = 0u;
    last_vstart   = 0u;
    write_vstart(1u);
    asm volatile(".word %0\n" : : "i"(ZvtMatmulFpWord(0, /*alt=*/false)) : "memory");
    write_vstart(0u);
    uint32_t check_row[kTe];
    vtmv_vt_e32_row(0u, 0u, check_row);
    exc_records[4] = {trap_count - prev, last_mcause, last_mtval, check_row[0], last_vstart, 0u};
  }

  // [5] vstart != 0 triggers illegal instruction on vtzero mt0
  {
    vtmv_tv_e32_row(0u, 0u, row_buf);
    vme_msetmtype(MtypeValue(kTe, 1u, 1u), kVtypeSew32Lmul4);
    (void)vme_msettn(kTe);
    uint32_t prev = trap_count;
    last_mcause   = 0u;
    last_mtval    = 0u;
    last_vstart   = 0u;
    write_vstart(1u);
    asm volatile(".word %0\n" : : "i"(ZvtVtzeroWord(0)) : "memory");
    write_vstart(0u);
    uint32_t check_row[kTe];
    vtmv_vt_e32_row(0u, 0u, check_row);
    exc_records[5] = {trap_count - prev, last_mcause, last_mtval, check_row[0], last_vstart, 0u};
  }

  // [6] vtdiscard traps on mstatus.MS == Off (0), with vill=0 and vstart=0
  {
    asm volatile("vsetvli zero, zero, e8, m1, ta, ma\n" ::: "vl", "vtype");
    set_mstatus_ms(0u);  // Off
    write_vstart(0u);
    uint32_t prev = trap_count;
    last_mcause   = 0u;
    last_mtval    = 0u;
    asm volatile(".word %0\n" : : "i"(kZvtVtdiscardWord) : "memory");
    uint32_t ms_after = read_mstatus_ms();
    set_mstatus_ms(3u);  // Restore Dirty for subsequent tests
    exc_records[6] = {trap_count - prev, last_mcause, last_mtval, ms_after, 0u, 0u};
  }

  // [7] vtdiscard traps on vill == 1, with MS=Dirty (3) and vstart=0
  {
    set_mstatus_ms(3u);
    write_vstart(0u);
    uint32_t vl_tmp;
    asm volatile("vsetvli %0, zero, e64, m1, ta, ma\n" : "=r"(vl_tmp) : : "vl", "vtype");
    uint32_t prev = trap_count;
    last_mcause   = 0u;
    last_mtval    = 0u;
    asm volatile(".word %0\n" : : "i"(kZvtVtdiscardWord) : "memory");
    uint32_t ms_after = read_mstatus_ms();
    exc_records[7]    = {trap_count - prev, last_mcause, last_mtval, ms_after, vme_read_vtype(),
                         0u};
  }

  // [8] vtdiscard SUCCEEDS on mtwiden == 0 (when MS=Dirty, vill=0, vstart=0),
  //     transitioning mstatus.MS from Dirty (3) -> Initial (1).
  {
    set_mstatus_ms(3u);
    write_vstart(0u);
    asm volatile("vsetvli zero, zero, e8, m1, ta, ma\n" ::: "vl", "vtype");  // mtwiden=0, vill=0
    uint32_t ms_before = read_mstatus_ms();
    uint32_t mt_before = vme_read_mtype();
    uint32_t prev      = trap_count;
    asm volatile(
        ".word %0\n"
        "nop\n"
        "nop\n"
        "nop\n"
        "nop\n"
        :
        : "i"(kZvtVtdiscardWord)
        : "memory");
    uint32_t ms_after = read_mstatus_ms();
    exc_records[8]    = {trap_count - prev, 0u, 0u, ms_before, ms_after, mt_before};
  }

  // --- PROJECT-SPECIFIC CONSTRAINT [9..10] (RvvDecode.scala:179 & mpact patch:1105) ---

  // [9] Project-specific: vstart != 0 on vtdiscard traps (mcause=2) without downgrading MS
  {
    set_mstatus_ms(2u);  // Clean -> vtzero below transitions to Dirty (3)
    vme_msetmtype(MtypeValue(4u, 4u, 3u), kVtypeSew8Lmul1);
    (void)vme_msettn(4u);
    asm volatile(".word %0\n" : : "i"(ZvtVtzeroWord(0)) : "memory");
    uint32_t ms_before = read_mstatus_ms();
    uint32_t prev      = trap_count;
    last_mcause        = 0u;
    last_mtval         = 0u;
    last_vstart        = 0u;
    write_vstart(1u);
    asm volatile(
        ".word %0\n"
        "nop\n"
        "nop\n"
        :
        : "i"(kZvtVtdiscardWord)
        : "memory");
    uint32_t ms_after_trap = read_mstatus_ms();
    exc_records[9]         = {trap_count - prev, last_mcause, last_mtval, ms_before, ms_after_trap,
                              last_vstart};

    // [10] Recovery: clear vstart=0 and re-execute vtdiscard -> succeeds, MS Dirty -> Initial
    write_vstart(0u);
    uint32_t prev2 = trap_count;
    asm volatile(
        ".word %0\n"
        "nop\n"
        "nop\n"
        "nop\n"
        "nop\n"
        :
        : "i"(kZvtVtdiscardWord)
        : "memory");
    exc_records[10] = {trap_count - prev2, 0u, 0u, read_mstatus_ms(), read_vstart(), 0u};
  }
}

// =============================================================================
// Subtest 3: Cross-TEW Tile Punning (TE=32) + Explicit RVV Masking (v0.t)
// =============================================================================
VME_SUBTEST(subtest_punning_and_mask) {
  // ---- Part A: 256-PE (TE=32) Cross-TEW Tile Punning ----
  // in_buf[0..4095] is populated by Python (or fallback below).
  // out_buf layout (10240 bytes):
  //   [0..2047]    : mt0 vtse16 rows  (32 x 64B)
  //   [2048..4095] : mt0 vtse16 cols  (32 x 64B)
  //   [4096..8191] : mt0 vtse32 rows  (32 x 128B)
  //   [8192..10239]: mt4 partial vtzero (tm=21, tn=19, tk=0) at EEW=16 rows (32 x 64B)
  vme_configure_dim(/*tm=*/kTe, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/0u, /*tn=*/kTe);
  for (uint32_t t = 0; t < 4u; ++t) {
    vtle8_slices(t, /*pattern=*/0u, in_buf + t * (kTe * kTe));
  }

  vme_configure_dim(/*tm=*/kTe, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/1u, /*tn=*/kTe);
  vtse16_slices(/*tile=*/0u, /*pattern=*/0u, out_buf);
  vtse16_slices(/*tile=*/0u, /*pattern=*/1u, out_buf + 2048u);

  vme_configure_dim(/*tm=*/kTe, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/2u, /*tn=*/kTe);
  vtse32_slices(/*tile=*/0u, /*pattern=*/0u, out_buf + 4096u);

  // Partial vtzero (tm=21, tn=19, tk=0) crossing TE/2=16 boundary at EEW=16 on mt4 (mt4..mt5).
  vme_configure_dim(/*tm=*/kTe, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/1u, /*tn=*/kTe);
  vtle16_slices(/*tile=*/4u, /*pattern=*/0u, in_buf);
  vme_configure_dim(/*tm=*/21u, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/1u, /*tn=*/19u);
  asm volatile(".word %0\n" : : "i"(ZvtVtzeroWord(4)) : "memory");
  vme_configure_dim(/*tm=*/kTe, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/1u, /*tn=*/kTe);
  vtse16_slices(/*tile=*/4u, /*pattern=*/0u, out_buf + 8192u);

  // ---- Part B: Explicit RVV Masking (v0.t) on VLEN=256 ----

  // B1: Masked vadd.vv at SEW=8, LMUL=1 (32 lanes), mu, v0 = 0xA55A3CC3
  {
    alignas(64) uint8_t m_bits[4] = {0xC3u, 0x3Cu, 0x5Au, 0xA5u};
    alignas(64) uint8_t a_e8[32];
    alignas(64) uint8_t b_e8[32];
    alignas(64) uint8_t d_e8[32];
    for (uint32_t i = 0; i < 32u; ++i) {
      a_e8[i] = static_cast<uint8_t>(10u + i);
      b_e8[i] = static_cast<uint8_t>(100u + 2u * i);
      d_e8[i] = static_cast<uint8_t>(0xE0u ^ i);
    }
    asm volatile(
        "vsetivli zero, 4, e8, m1, ta, ma\n"
        "vle8.v v0, (%[m])\n"
        "li t0, 32\n"
        "vsetvli zero, t0, e8, m1, ta, mu\n"
        "vle8.v v4, (%[d])\n"
        "vle8.v v8, (%[a])\n"
        "vle8.v v12, (%[b])\n"
        "vadd.vv v4, v8, v12, v0.t\n"
        "vse8.v v4, (%[out])\n"
        :
        : [m] "r"(m_bits), [d] "r"(d_e8), [a] "r"(a_e8), [b] "r"(b_e8), [out] "r"(mask_vadd_e8_out)
        : "t0", "v0", "v4", "v8", "v12", "vl", "vtype", "memory");
  }

  // B2 & B3: Masked vle32.v & vse32.v at SEW=32, LMUL=4 (32 lanes = 128B = 4x256b lines),
  //          mu, v0 = 0x5A3CC3A5, then feed masked v4..v7 into Zvt tile mt8 row 19.
  {
    alignas(64) uint8_t m_bits[4] = {0xA5u, 0xC3u, 0x3Cu, 0x5Au};
    alignas(64) uint32_t src_e32[32];
    alignas(64) uint32_t init_e32[32];
    for (uint32_t i = 0; i < 32u; ++i) {
      src_e32[i]      = 0x10000000u + (i * 0x010101u) + 7u;
      init_e32[i]     = 0xDEAD0000u | i;
      mask_vse32_out[i] = 0xA5A5A5A5u;
    }
    asm volatile(
        "vsetivli zero, 4, e8, m1, ta, ma\n"
        "vle8.v v0, (%[m])\n"
        "li t0, 32\n"
        "vsetvli zero, t0, e32, m4, ta, mu\n"
        "vle32.v v4, (%[init])\n"
        "vle32.v v4, (%[src]), v0.t\n"
        "vse32.v v4, (%[vle_out])\n"
        "vse32.v v4, (%[vse_out]), v0.t\n"
        :
        : [m] "r"(m_bits), [init] "r"(init_e32), [src] "r"(src_e32),
          [vle_out] "r"(mask_vle32_out), [vse_out] "r"(mask_vse32_out)
        : "t0", "v0", "v4", "v5", "v6", "v7", "vl", "vtype", "memory");

    // Feed masked-loaded row into Zvt tile mt8 row 19 (crosses TE/2=16) and read back.
    vtmv_tv_e32_row(8u, 19u, mask_vle32_out);
    vme_configure_dim(/*tm=*/kTe, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/2u, /*tn=*/kTe);
    uint32_t tss = make_tss(8u, 0u, 19u);
    asm volatile(".insn r 0b0100111, 0b111, 0b0101001, zero, %[dst], %[tss]\n"  // vtse32
                 : "=m"(*(uint32_t(*)[kTe])mask_zvt_vtmv_out)
                 : [dst] "r"(mask_zvt_vtmv_out), [tss] "r"(tss));
  }

  // B4: Masked vfadd.vv at SEW=32, LMUL=2 (16 FP32 lanes), mu, v0 = 0xA55A
  {
    alignas(64) uint8_t m_bits[2] = {0x5Au, 0xA5u};
    alignas(64) float a_f[16];
    alignas(64) float b_f[16];
    alignas(64) float d_f[16];
    for (uint32_t i = 0; i < 16u; ++i) {
      a_f[i] = static_cast<float>(i + 1u);
      b_f[i] = static_cast<float>((i + 1u) * 0.25f);
      d_f[i] = -100.0f - static_cast<float>(i);
    }
    asm volatile(
        "vsetivli zero, 2, e8, m1, ta, ma\n"
        "vle8.v v0, (%[m])\n"
        "vsetivli zero, 16, e32, m2, ta, mu\n"
        "vle32.v v4, (%[d])\n"
        "vle32.v v8, (%[a])\n"
        "vle32.v v12, (%[b])\n"
        "vfadd.vv v4, v8, v12, v0.t\n"
        "vse32.v v4, (%[out])\n"
        :
        : [m] "r"(m_bits), [d] "r"(d_f), [a] "r"(a_f), [b] "r"(b_f), [out] "r"(mask_vfadd_f32_out)
        : "v0", "v4", "v5", "v8", "v9", "v12", "v13", "vl", "vtype", "memory");
  }

  // B5: Masked Zvt vtle8 (vm=0) must trap as illegal instruction (mcause=2)
  {
    vme_configure_dim(/*tm=*/kTe, /*tk=*/0u, /*mtwiden=*/1u, /*sew_code=*/0u, /*tn=*/kTe);
    uint32_t tss  = make_tss(0u, 0u, 0u);
    uint32_t prev = trap_count;
    last_mcause   = 0u;
    last_mtval    = 0u;
    asm volatile(".insn r 0b0000111, 0b111, 0b0001000, zero, %[ptr], %[tss]\n"  // vtle8 vm=0
                 :
                 : [ptr] "r"(in_buf), [tss] "r"(tss)
                 : "memory");
    mask_vtle8_vm0_rec = {trap_count - prev, last_mcause, last_mtval, 0u, 0u, 0u};
  }
}

// =============================================================================
// Subtest 4: Misaligned Scalar, Vector, and Zvt Tile Loads/Stores on 256-PE
// =============================================================================
static inline void record_misalign_check(uint32_t id, bool ok) {
  misalign_checks_run = misalign_checks_run + 1u;
  if (!ok) {
    if (misalign_fail_first == 0xFFFFFFFFu) {
      misalign_fail_first = id;
    }
    misalign_fail_mask = misalign_fail_mask | (1u << (id & 31u));
  }
}

static void init_misalign_bufs(void) {
  for (uint32_t i = 0; i < 512u; ++i) {
    in_buf[i]  = static_cast<uint8_t>((i * 13u + 0x17u) & 0xFFu);
    out_buf[i] = 0xA5u;
  }
}

VME_SUBTEST(subtest_misaligned) {
  misalign_fail_mask    = 0u;
  misalign_fail_first   = 0xFFFFFFFFu;
  misalign_checks_run   = 0u;
  misalign_tile_traps   = 0u;
  misalign_scalar_traps = 0u;
  misalign_vec_traps    = 0u;

  // ---- Part 1: Misaligned SCALAR lh/lhu/lw/sh/sw (including 32-byte line cross!) ----
  {
    init_misalign_bufs();
    uint32_t prev = trap_count;
    const uint32_t offsets[] = {1u, 2u, 3u, 29u, 30u, 31u};
    bool ok                  = true;

    for (uint32_t k = 0; k < 6u; ++k) {
      uint32_t off   = offsets[k];
      uintptr_t addr = reinterpret_cast<uintptr_t>(in_buf) + off;
      uint32_t exp16 = static_cast<uint32_t>(in_buf[off]) |
                       (static_cast<uint32_t>(in_buf[off + 1u]) << 8);
      int32_t exp16_s = static_cast<int16_t>(exp16);
      uint32_t exp32  = static_cast<uint32_t>(in_buf[off]) |
                        (static_cast<uint32_t>(in_buf[off + 1u]) << 8) |
                        (static_cast<uint32_t>(in_buf[off + 2u]) << 16) |
                        (static_cast<uint32_t>(in_buf[off + 3u]) << 24);
      uint32_t got_lhu = 0u, got_lw = 0u;
      int32_t got_lh = 0;
      asm volatile(
          "lhu %[lhu], 0(%[a])\n"
          "lh  %[lh],  0(%[a])\n"
          "lw  %[lw],  0(%[a])\n"
          : [lhu] "=&r"(got_lhu), [lh] "=&r"(got_lh), [lw] "=&r"(got_lw)
          : [a] "r"(addr)
          : "memory");
      if (got_lhu != exp16 || got_lh != exp16_s || got_lw != exp32) {
        ok = false;
      }

      // Misaligned sh & sw across 32-byte bus line boundary into out_buf + off
      init_misalign_bufs();
      uintptr_t dst_h = reinterpret_cast<uintptr_t>(out_buf) + off;
      uintptr_t dst_w = reinterpret_cast<uintptr_t>(out_buf) + 64u + off;
      uint32_t val_h  = 0xBEEFu ^ (off * 0x111u);
      uint32_t val_w  = 0xCAFEBABEu ^ (off * 0x01020304u);
      asm volatile(
          "sh %[vh], 0(%[dh])\n"
          "sw %[vw], 0(%[dw])\n"
          :
          : [vh] "r"(val_h), [dh] "r"(dst_h), [vw] "r"(val_w), [dw] "r"(dst_w)
          : "memory");
      if (out_buf[off - 1u] != 0xA5u || out_buf[off] != (val_h & 0xFFu) ||
          out_buf[off + 1u] != ((val_h >> 8) & 0xFFu) || out_buf[off + 2u] != 0xA5u) {
        ok = false;
      }
      if (out_buf[64u + off - 1u] != 0xA5u || out_buf[64u + off + 4u] != 0xA5u) {
        ok = false;
      }
      for (uint32_t b = 0; b < 4u; ++b) {
        if (out_buf[64u + off + b] != ((val_w >> (8u * b)) & 0xFFu)) {
          ok = false;
        }
      }
    }
    misalign_scalar_traps = trap_count - prev;
    if (misalign_scalar_traps != 0u) {
      ok = false;
    }
    record_misalign_check(0u, ok);
  }

  // ---- Part 2: Misaligned VECTOR vle16/vse16 & vle32/vse32 (+ masked) on VLEN=256 ----
  {
    uint32_t prev = trap_count;

    // 2a (id 1): vle16/vse16 at +1 and +31 (crossing 32-byte line boundary), 32 elements (64B)
    {
      bool ok                  = true;
      const uint32_t offsets[] = {1u, 31u};
      for (uint32_t k = 0; k < 2u; ++k) {
        init_misalign_bufs();
        uint32_t off   = offsets[k];
        uintptr_t src  = reinterpret_cast<uintptr_t>(in_buf) + off;
        uintptr_t dst  = reinterpret_cast<uintptr_t>(out_buf) + off;
        asm volatile(
            "li t0, 32\n"
            "vsetvli zero, t0, e16, m2, ta, ma\n"
            "vle16.v v8, (%[s])\n"
            "vse16.v v8, (%[d])\n"
            :
            : [s] "r"(src), [d] "r"(dst)
            : "t0", "v8", "v9", "vl", "vtype", "memory");
        if (out_buf[off - 1u] != 0xA5u || out_buf[off + 64u] != 0xA5u) {
          ok = false;
        }
        for (uint32_t i = 0; i < 64u; ++i) {
          if (out_buf[off + i] != in_buf[off + i]) {
            ok = false;
          }
        }
      }
      record_misalign_check(1u, ok && (trap_count == prev));
    }

    // 2b (id 2): vle32/vse32 at +1, +2, +3, +31 (32 elements = 128B across 5x256b lines)
    {
      bool ok                  = true;
      const uint32_t offsets[] = {1u, 2u, 3u, 31u};
      for (uint32_t k = 0; k < 4u; ++k) {
        init_misalign_bufs();
        uint32_t off  = offsets[k];
        uintptr_t src = reinterpret_cast<uintptr_t>(in_buf) + off;
        uintptr_t dst = reinterpret_cast<uintptr_t>(out_buf) + off;
        asm volatile(
            "li t0, 32\n"
            "vsetvli zero, t0, e32, m4, ta, ma\n"
            "vle32.v v8, (%[s])\n"
            "vse32.v v8, (%[d])\n"
            :
            : [s] "r"(src), [d] "r"(dst)
            : "t0", "v8", "v9", "v10", "v11", "vl", "vtype", "memory");
        if (out_buf[off - 1u] != 0xA5u || out_buf[off + 128u] != 0xA5u) {
          ok = false;
        }
        for (uint32_t i = 0; i < 128u; ++i) {
          if (out_buf[off + i] != in_buf[off + i]) {
            ok = false;
          }
        }
      }
      record_misalign_check(2u, ok && (trap_count == prev));
    }

    // 2c (id 3): Masked misaligned vle32.v/vse32.v at +31 with v0 = 0x5A3CC3A5
    {
      init_misalign_bufs();
      alignas(64) uint8_t m_bits[4] = {0xA5u, 0xC3u, 0x3Cu, 0x5Au};
      const uint32_t mask_u32       = 0x5A3CC3A5u;
      uintptr_t src                 = reinterpret_cast<uintptr_t>(in_buf) + 31u;
      uintptr_t dst                 = reinterpret_cast<uintptr_t>(out_buf) + 31u;
      asm volatile(
          "vsetivli zero, 4, e8, m1, ta, ma\n"
          "vle8.v v0, (%[m])\n"
          "li t0, 32\n"
          "vsetvli zero, t0, e32, m4, ta, mu\n"
          "vmv.v.i v8, -1\n"
          "vle32.v v8, (%[s]), v0.t\n"
          "vse32.v v8, (%[d]), v0.t\n"
          :
          : [m] "r"(m_bits), [s] "r"(src), [d] "r"(dst)
          : "t0", "v0", "v8", "v9", "v10", "v11", "vl", "vtype", "memory");
      bool ok = (out_buf[30u] == 0xA5u) && (out_buf[31u + 128u] == 0xA5u);
      for (uint32_t e = 0; e < 32u; ++e) {
        bool active = ((mask_u32 >> e) & 1u) != 0u;
        for (uint32_t b = 0; b < 4u; ++b) {
          uint8_t exp = active ? in_buf[31u + e * 4u + b] : 0xA5u;
          if (out_buf[31u + e * 4u + b] != exp) {
            ok = false;
          }
        }
      }
      record_misalign_check(3u, ok && (trap_count == prev));
    }

    misalign_vec_traps = trap_count - prev;
  }

  // ---- Part 3: Misaligned Zvt TILE loads/stores (vtle*/vtse*) on TE=32 ----
  uint32_t tile_trap_start = trap_count;

  // 3a (id 4, 5): Misaligned vtle16 (row & col) at +1 -> mcause=4, mtval=addr, tile untouched,
  //               then aligned vtle16 recovers cleanly.
  {
    uint32_t mtype = MtypeValue(kTe, 0u, 2u);
    uint32_t vtype = kVtypeSew16Lmul2;
    for (uint32_t col = 0; col <= 1u; ++col) {
      init_misalign_bufs();
      uint32_t tss = make_tss(0u, col, 0u);
      size_t vl    = __riscv_vsetvl_e16m2(kTe);
      register vuint16m2_t v_sent asm("v8") = __riscv_vmv_v_x_u16m2(0x55AAu, vl);
      asm volatile(
          ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
          ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn], x0\n"
          ".insn r 0b1010111, 0b110, 0b0101111, x0, %[tss], x8\n"
          :
          : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn] "r"(kTe), [tss] "r"(tss), "vr"(v_sent)
          : "vl", "vtype");

      uintptr_t bad_addr = reinterpret_cast<uintptr_t>(in_buf) + 1u;
      uint32_t prev      = trap_count;
      last_mcause        = 0u;
      last_mtval         = 0u;
      asm volatile(".insn r 0b0000111, 0b111, 0b0011001, zero, %[addr], %[tss]\n"
                   :
                   : [addr] "r"(bad_addr), [tss] "r"(tss)
                   : "memory");

      register vuint16m2_t v_chk asm("v12");
      asm volatile(".insn r 0b1010111, 0b110, 0b0100001, x12, %[tss], x31\n"
                   : "=vr"(v_chk)
                   : [tss] "r"(tss));
      uint16_t check_words[kTe];
      __riscv_vse16_v_u16m2(check_words, v_chk, vl);

      bool ok = (trap_count == prev + 1u) && (last_mcause == 4u) &&
                (last_mtval == static_cast<uint32_t>(bad_addr));
      for (uint32_t i = 0; i < kTe; ++i) {
        if (check_words[i] != 0x55AAu) {
          ok = false;
        }
      }

      // Aligned vtle16 recovery
      uintptr_t good_addr = reinterpret_cast<uintptr_t>(in_buf) + 2u;
      uint32_t prev2      = trap_count;
      asm volatile(
          ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
          ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn], x0\n"
          ".insn r 0b0000111, 0b111, 0b0011001, zero, %[addr], %[tss]\n"
          ".insn r 0b1010111, 0b110, 0b0100001, x12, %[tss], x31\n"
          : "=vr"(v_chk)
          : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn] "r"(kTe), [addr] "r"(good_addr),
            [tss] "r"(tss)
          : "vl", "vtype", "memory");
      __riscv_vse16_v_u16m2(check_words, v_chk, __riscv_vsetvl_e16m2(kTe));
      if (trap_count != prev2) {
        ok = false;
      }
      const uint16_t *exp = reinterpret_cast<const uint16_t *>(in_buf + 2u);
      for (uint32_t i = 0; i < kTe; ++i) {
        if (check_words[i] != exp[i]) {
          ok = false;
        }
      }
      record_misalign_check(4u + col, ok);
    }
  }

  // 3b (id 6, 7, 8): Misaligned vtle32 at +1, +2, +3 -> mcause=4, mtval=addr, tile untouched
  {
    uint32_t mtype = MtypeValue(kTe, 0u, 1u);
    uint32_t vtype = kVtypeSew32Lmul4;
    for (uint32_t off = 1u; off <= 3u; ++off) {
      init_misalign_bufs();
      uint32_t tss = make_tss(0u, (off == 2u) ? 1u : 0u, 0u);
      size_t vl    = __riscv_vsetvl_e32m4(kTe);
      register vuint32m4_t v_sent asm("v8") = __riscv_vmv_v_x_u32m4(0xCAFEBABEu, vl);
      asm volatile(
          ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
          ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn], x0\n"
          ".insn r 0b1010111, 0b110, 0b0101111, x0, %[tss], x8\n"
          :
          : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn] "r"(kTe), [tss] "r"(tss), "vr"(v_sent)
          : "vl", "vtype");

      uintptr_t bad_addr = reinterpret_cast<uintptr_t>(in_buf) + off;
      uint32_t prev      = trap_count;
      last_mcause        = 0u;
      last_mtval         = 0u;
      asm volatile(".insn r 0b0000111, 0b111, 0b0101001, zero, %[addr], %[tss]\n"
                   :
                   : [addr] "r"(bad_addr), [tss] "r"(tss)
                   : "memory");

      register vuint32m4_t v_chk asm("v12");
      asm volatile(".insn r 0b1010111, 0b110, 0b0100001, x12, %[tss], x31\n"
                   : "=vr"(v_chk)
                   : [tss] "r"(tss));
      uint32_t check_words[kTe];
      __riscv_vse32_v_u32m4(check_words, v_chk, vl);

      bool ok = (trap_count == prev + 1u) && (last_mcause == 4u) &&
                (last_mtval == static_cast<uint32_t>(bad_addr));
      for (uint32_t i = 0; i < kTe; ++i) {
        if (check_words[i] != 0xCAFEBABEu) {
          ok = false;
        }
      }
      record_misalign_check(5u + off, ok);
    }
  }

  // 3c (id 9, 10, 11): Misaligned vtse16 (+1) and vtse32 (+1, +3) -> mcause=6, mtval=addr,
  //                    memory untouched, subsequent aligned store succeeds cleanly.
  {
    // vtse16 at +1 (id 9)
    {
      init_misalign_bufs();
      uint32_t mtype = MtypeValue(kTe, 0u, 2u);
      uint32_t vtype = kVtypeSew16Lmul2;
      uint32_t tss   = make_tss(0u, 0u, 0u);
      size_t vl      = __riscv_vsetvl_e16m2(kTe);
      register vuint16m2_t v_in asm("v8") =
          __riscv_vle16_v_u16m2(reinterpret_cast<const uint16_t *>(in_buf), vl);
      uintptr_t bad_addr = reinterpret_cast<uintptr_t>(out_buf) + 1u;
      uint32_t prev      = trap_count;
      last_mcause        = 0u;
      last_mtval         = 0u;
      asm volatile(
          ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
          ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn], x0\n"
          ".insn r 0b1010111, 0b110, 0b0101111, x0, %[tss], x8\n"
          ".insn r 0b0100111, 0b111, 0b0011001, zero, %[addr], %[tss]\n"
          :
          : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn] "r"(kTe), [addr] "r"(bad_addr),
            [tss] "r"(tss), "vr"(v_in)
          : "vl", "vtype", "memory");
      bool ok = (trap_count == prev + 1u) && (last_mcause == 6u) &&
                (last_mtval == static_cast<uint32_t>(bad_addr));
      for (uint32_t i = 0; i < 128u; ++i) {
        if (out_buf[i] != 0xA5u) {
          ok = false;
        }
      }
      uintptr_t good_addr = reinterpret_cast<uintptr_t>(out_buf) + 4u;
      uint32_t prev2      = trap_count;
      asm volatile(".insn r 0b0100111, 0b111, 0b0011001, zero, %[addr], %[tss]\n"
                   :
                   : [addr] "r"(good_addr), [tss] "r"(tss)
                   : "memory");
      if (trap_count != prev2) {
        ok = false;
      }
      for (uint32_t i = 0; i < 64u; ++i) {
        if (out_buf[4u + i] != in_buf[i]) {
          ok = false;
        }
      }
      record_misalign_check(9u, ok);
    }

    // vtse32 at +1 and +3 (id 10, 11)
    for (uint32_t k = 0; k < 2u; ++k) {
      init_misalign_bufs();
      uint32_t off   = (k == 0u) ? 1u : 3u;
      uint32_t mtype = MtypeValue(kTe, 0u, 1u);
      uint32_t vtype = kVtypeSew32Lmul4;
      uint32_t tss   = make_tss(0u, k, 0u);
      size_t vl      = __riscv_vsetvl_e32m4(kTe);
      register vuint32m4_t v_in asm("v8") =
          __riscv_vle32_v_u32m4(reinterpret_cast<const uint32_t *>(in_buf), vl);
      uintptr_t bad_addr = reinterpret_cast<uintptr_t>(out_buf) + off;
      uint32_t prev      = trap_count;
      last_mcause        = 0u;
      last_mtval         = 0u;
      asm volatile(
          ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
          ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn], x0\n"
          ".insn r 0b1010111, 0b110, 0b0101111, x0, %[tss], x8\n"
          ".insn r 0b0100111, 0b111, 0b0101001, zero, %[addr], %[tss]\n"
          :
          : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn] "r"(kTe), [addr] "r"(bad_addr),
            [tss] "r"(tss), "vr"(v_in)
          : "vl", "vtype", "memory");
      bool ok = (trap_count == prev + 1u) && (last_mcause == 6u) &&
                (last_mtval == static_cast<uint32_t>(bad_addr));
      for (uint32_t i = 0; i < 160u; ++i) {
        if (out_buf[i] != 0xA5u) {
          ok = false;
        }
      }
      uintptr_t good_addr = reinterpret_cast<uintptr_t>(out_buf) + 8u;
      uint32_t prev2      = trap_count;
      asm volatile(".insn r 0b0100111, 0b111, 0b0101001, zero, %[addr], %[tss]\n"
                   :
                   : [addr] "r"(good_addr), [tss] "r"(tss)
                   : "memory");
      if (trap_count != prev2) {
        ok = false;
      }
      for (uint32_t i = 0; i < 128u; ++i) {
        if (out_buf[8u + i] != in_buf[i]) {
          ok = false;
        }
      }
      record_misalign_check(10u + k, ok);
    }
  }

  // 3d (id 12): vtle8 & vtse8 at odd addresses (+1, +31) MUST NOT trap and transfer 32 bytes!
  {
    init_misalign_bufs();
    uint32_t mtype    = MtypeValue(kTe, 0u, 3u);
    uint32_t vtype    = kVtypeSew8Lmul1;
    uint32_t tss      = make_tss(0u, 0u, 0u);
    uintptr_t odd_in  = reinterpret_cast<uintptr_t>(in_buf) + 1u;
    uintptr_t odd_out = reinterpret_cast<uintptr_t>(out_buf) + 31u;
    uint32_t prev     = trap_count;
    asm volatile(
        ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
        ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn], x0\n"
        ".insn r 0b0000111, 0b111, 0b0001001, zero, %[in_p], %[tss]\n"
        ".insn r 0b0100111, 0b111, 0b0001001, zero, %[out_p], %[tss]\n"
        :
        : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn] "r"(kTe), [in_p] "r"(odd_in),
          [out_p] "r"(odd_out), [tss] "r"(tss)
        : "vl", "vtype", "memory");
    bool ok = (trap_count == prev) && (out_buf[30u] == 0xA5u) && (out_buf[63u] == 0xA5u);
    for (uint32_t i = 0; i < kTe; ++i) {
      if (out_buf[31u + i] != in_buf[1u + i]) {
        ok = false;
      }
    }
    record_misalign_check(12u, ok);
  }

  // 3e (id 13): vl == 0 and vstart >= tn (tn=20, vstart=20 & 25) misaligned vtle/vtse MUST NOT trap
  {
    init_misalign_bufs();
    uint32_t mtype    = MtypeValue(kTe, 0u, 1u);
    uint32_t vtype    = kVtypeSew32Lmul4;
    uint32_t tss      = make_tss(0u, 0u, 0u);
    uintptr_t bad_in  = reinterpret_cast<uintptr_t>(in_buf) + 1u;
    uintptr_t bad_out = reinterpret_cast<uintptr_t>(out_buf) + 2u;
    uint32_t prev     = trap_count;
    uint32_t post_vs1 = 99u, post_vs2 = 99u;
    asm volatile(
        ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
        ".insn r 0b1010111, 0b111, 0b1000100, x0, zero, x0\n"  // vl = 0
        ".insn r 0b0000111, 0b111, 0b0011001, zero, %[in_p], %[tss]\n"
        ".insn r 0b0100111, 0b111, 0b0101001, zero, %[out_p], %[tss]\n"
        ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn20], x0\n"  // vl = 20
        "csrw vstart, %[vs20]\n"
        ".insn r 0b0000111, 0b111, 0b0011001, zero, %[in_p], %[tss]\n"
        "csrr %[pvs1], vstart\n"
        "csrw vstart, %[vs25]\n"
        ".insn r 0b0100111, 0b111, 0b0101001, zero, %[out_p], %[tss]\n"
        "csrr %[pvs2], vstart\n"
        : [pvs1] "=r"(post_vs1), [pvs2] "=r"(post_vs2)
        : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn20] "r"(20u), [vs20] "r"(20u), [vs25] "r"(25u),
          [in_p] "r"(bad_in), [out_p] "r"(bad_out), [tss] "r"(tss)
        : "vl", "vtype", "memory");
    bool ok = (trap_count == prev) && (post_vs1 == 0u) && (post_vs2 == 0u);
    record_misalign_check(13u, ok);
  }

  // 3f (id 14): 0 < vstart < tn (tn=25, vstart=19 crossing TE/2=16) misaligned vtle16 & vtse32
  //             MUST trap with mtval == base + vstart * elem_bytes!
  {
    init_misalign_bufs();
    uint32_t mtype    = MtypeValue(kTe, 0u, 1u);
    uint32_t vtype    = kVtypeSew32Lmul4;
    uint32_t tss      = make_tss(0u, 0u, 0u);
    uintptr_t bad_in  = reinterpret_cast<uintptr_t>(in_buf) + 1u;
    uintptr_t bad_out = reinterpret_cast<uintptr_t>(out_buf) + 3u;

    uint32_t prev1 = trap_count;
    last_mcause    = 0u;
    last_mtval     = 0u;
    asm volatile(
        ".insn r 0b1010111, 0b111, 0b1000010, x0, %[mtype], %[vtype]\n"
        ".insn r 0b1010111, 0b111, 0b1000100, x0, %[tn25], x0\n"
        "csrw vstart, %[vs19]\n"
        ".insn r 0b0000111, 0b111, 0b0011001, zero, %[in_p], %[tss]\n"
        :
        : [mtype] "r"(mtype), [vtype] "r"(vtype), [tn25] "r"(25u), [vs19] "r"(19u),
          [in_p] "r"(bad_in), [tss] "r"(tss)
        : "vl", "vtype", "memory");
    bool ok1 = (trap_count == prev1 + 1u) && (last_mcause == 4u) &&
               (last_mtval == static_cast<uint32_t>(bad_in + 19u * 2u));

    uint32_t prev2 = trap_count;
    last_mcause    = 0u;
    last_mtval     = 0u;
    asm volatile(
        "csrw vstart, %[vs19]\n"
        ".insn r 0b0100111, 0b111, 0b0101001, zero, %[out_p], %[tss]\n"
        :
        : [vs19] "r"(19u), [out_p] "r"(bad_out), [tss] "r"(tss)
        : "memory");
    write_vstart(0u);
    bool ok2 = (trap_count == prev2 + 1u) && (last_mcause == 6u) &&
               (last_mtval == static_cast<uint32_t>(bad_out + 19u * 4u));
    record_misalign_check(14u, ok1 && ok2);
  }

  misalign_tile_traps = trap_count - tile_trap_start;
}

int main(void) {
  asm volatile("csrw mtvec, %[isr]" : : [isr] "r"(reinterpret_cast<uintptr_t>(&isr_handler)));
  trap_count  = 0u;
  last_mcause = 0u;
  last_mtval  = 0u;
  last_mepc   = 0u;
  last_vstart = 0u;

  if (test_fn != nullptr) {
    test_fn();
  } else {
    for (uint32_t i = 0; i < 4096u; ++i) {
      in_buf[i] = static_cast<uint8_t>(((i * 37u + 13u) ^ (i >> 2)) | 1u);
    }
    subtest_bf16_fflags();
    subtest_zvt_exceptions();
    subtest_punning_and_mask();
    subtest_misaligned();
  }
  return 0;
}

}  // extern "C"
