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

## Pre-12 nm Physical Risk Remediations (Resolved in RTL)

1. **`P-A1` — `zvt_mt.sv` Conflict-Free Banked ASIC Architecture**: Replaced the
   flat all-to-all behavioral crossbar in the non-`FPGA_XILINX` branch of
   `zvt_mt.sv` with a 0-cycle-read XOR-folding banked register-file array
   (`zvt_mt_bank`: 16 banks × 16×128b for 64 PE, 64 banks × 16×128b for 256 PE,
   128 banks × 8×128b for 512 PE) with port-localized PE steering (4:1 for
   64/256 PE, 2:1 for 512 PE), dedicated block-0 `mvlsu` read/write steering,
   and zero-data `vtzero` pruning. Flat ASAP7 7.5T RVT TT synthesis now
   completes cleanly without blackboxing: **0.1028 mm²** (256 PE, `131,072` FFs
   = `0.0497 mm²` + `0.0531 mm²` steering, `writeData -> FF` 6 stages /
   `670 ps` MET @ 800 MHz) and **0.1112 mm²** (512 PE, 1.08× vs 256 PE), ~50×
   smaller than the >5 mm² unbanked crossbar.
2. **`P-A2` — `TB_SUPPORT` / `RVVI_ON` Synthesis Hygiene**: Guarded the
   `TB_SUPPORT -> RVVI_ON` auto-define in `rvv_backend_define.svh` with
   `` `ifndef SYNTHESIS ``, added an elaboration-time `$fatal` guard in `zvt.sv`
   if `SYNTHESIS` and `RVVI_ON` are simultaneously defined, gated `+define+TB_SUPPORT`
   in `Core.scala` on `p.enableVerification`, and passed `-DSYNTHESIS=1` (with
   `-DTB_SUPPORT=1` omitted) in both `synthesis/{rvv,vme}_core_mini/asap7/config.mk`.
3. **`P-A3` — PR #27 Aligned 256-bit LSU Forwarding (`LsuSuperSlot`)**:
   Replaced the 256-bit `busRespMask === writebacks` equality tree with a
   compact 3-bit aligned beat tag (`fullGroupBeat`) stored per `txid`, and
   factored late `writebackFire` out of the 256-input `allCellsDone` AND tree
   and `nextWriteback` OR tree. ASAP7 OpenSTA logic depth drops from **15 → 8
   stages** on `txid -> vectorWriteback_valid` (−47%), **17 → 10 stages** on
   `vectorWriteback_ready -> LsuCell` (−41%, 6 stages to `uop_ready`), and
   **27 → 23 stages** worst-case module-wide `txid -> reg` (PR #27 forwarding
   branch ~13 stages; data mux remains **2 stages**).
4. **Commercial 12 nm Synthesis Note**: Enable register retiming (e.g., DC
   `compile_ultra -retime`) on `zvt_pe_mulbulk` and `zvt_pe_adder`
   (`NUM_PIPE_REGS=3`) during commercial 12 nm synthesis.

## 256 PE vs 512 PE Relative Proxy Scaling (ASAP7 7.5T RVT TT, Proxy / Non-Signoff)

- Standard-cell + FakeRAM area (including flat-synthesized banked `zvt_mt`):
  **0.709 mm²** (256 PE) vs **1.069 mm²** (512 PE, **1.51×**).
- Verilator VCD-annotated INT8 64³ GEMM power @ 800 MHz TT: **643.7 mW**
  (256 PE) vs **803.5 mW** (512 PE single-port iso-workload, **1.25×**;
  **1.24× worse** energy per 64³ GEMM due to 2× PE clock/leakage with only
  1.005× speedup).
