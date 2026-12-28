# VmeCoreMiniAxi ASAP7 7.5T Predictive Proxy Flow (256 PE vs 512 PE)

> **STRICTLY PROXY / NON-SIGNOFF**: This directory provides an open-source
> OpenROAD ORFS + ASAP7 7.5T (predictive 7 nm FinFET) + FakeRAM proxy synthesis
> and OpenSTA power/timing characterization setup for `VmeCoreMiniAxi`
> (`VLEN=256`, `TE=32`, 256 PE vs 512 PE). Results are for **relative
> architectural comparison and pre-12 nm RTL bottleneck discovery only** and
> MUST NOT be extrapolated to or substituted for commercial 12 nm sign-off
> (`P1/P2`).

## Files

- `config.mk` — ORFS ASAP7 RVT configuration supporting `PE_CONFIG=256`
  (`-DZVT_MAXCOMPUTING=1`) and `PE_CONFIG=512` (`-DZVT_PE512=1`). Deliberately
  omits `-DTB_SUPPORT=1` so `RVVI_ON` verification FIFOs are excluded from
  production synthesis.
- `constraint.sdc` — Functional timing constraints parameterized by
  `CLK_PERIOD_PS` (`1250` ps = 800 MHz default, `1000` ps = 1 GHz).
- `fakeram_256x128_bb.sv` — Blackbox wrapper for ORFS `fakeram_256x128` used by
  `hdl/verilog/Sram.v` (`USE_ASAP7`) as an area/power proxy for 256-bit-fetch
  8 KiB ITCM banks (`4 × 128×128-bit`). DTCM (`32 KiB`) uses ORFS's native
  `fakeram_512x128` (`4 × 512×128-bit`).

## Key Physical Findings (2026-12-28 Proxy Run)

1. **`zvt_mt.sv` ASIC Banking Prerequisite**: The non-FPGA branch of `zvt_mt.sv`
   implements a flat all-to-all behavioral crossbar (`64R/64W` for 256 PE,
   `128R/128W` for 512 PE across `1,024 × 128-bit` subtiles). Partitioned proxy
   synthesis isolates `zvt_mt` as a blackbox and models `zvt_mt_reg` storage
   separately; ASIC production synthesis requires extending `zvt_mt_fpga.sv`'s
   conflict-free banked architecture to ASIC before 12 nm sign-off.
2. **`TB_SUPPORT` / `RVVI_ON` Synthesis Hygiene**: Passing `-DTB_SUPPORT=1`
   implicitly enables `RVVI_ON` in `rvv_backend_define.svh`, inflating `zvt.sv`
   from `1,215` FFs (`781 µm²`) to `329,723` FFs (`221,194 µm²`). Production
   configs must keep `TB_SUPPORT` and `RVVI_ON` undefined.
3. **256 PE vs 512 PE Relative Proxy Scaling (800 MHz TT, excl. unbanked `zvt_mt` xbar)**:
   - Standard-cell + FakeRAM area: **0.679 mm²** (256 PE) vs **1.030 mm²** (512 PE, **1.52×**).
   - Verilator VCD-annotated INT8 64³ GEMM power: **643.7 mW** (256 PE) vs
     **803.5 mW** (512 PE single-port iso-workload, **1.25×**; **1.24× worse**
     energy per 64³ GEMM due to 2× PE clock/leakage with only 1.005× speedup).
4. **PR #27 Aligned 256-bit LSU Load-Response Forwarding (`LsuSuperSlot`)**:
   Data mux (`busResp_bits_rdata -> vectorWriteback_bits_data`) is **2 logic
   stages** (`135.9 ps` TT); control bypass (`busResp_bits_txid -> forward ->
   vectorWriteback`) is **12 stages**; `forwarded` state update into `LsuCell`
   is **27 stages** (`vectorWriteback_ready -> LsuCell` **17 stages**), flagging
   1 GHz (`1,000 ps`) closure on `LsuSuperSlot` as a primary 12 nm STA target.
