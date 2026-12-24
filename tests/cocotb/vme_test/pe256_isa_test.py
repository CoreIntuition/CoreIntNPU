# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
"""256-PE (VLEN=256, TE=32) full-core ISA exception, fflags, punning, mask, and misaligned suite.

Runs the exact same bare-metal ELF (`pe256_isa_test.elf`) on both 256-PE RTL
(`vme_pe256_cocotb_model`) and 256-PE MPACT (`coreintnpu_v2_sim_pybind`).
"""
import os
from pathlib import Path
import struct

import numpy as np
from coreintnpu_test_utils.coreintflow.runner import coreintflow_main, coreintflow_test

TE = 32


def _elf_path() -> str:
    elf = Path(os.environ["PE256_ISA_ELF"])
    if not elf.exists():
        raise FileNotFoundError(f"PE256_ISA_ELF not found: {elf}")
    return str(elf)


def _zvt_punning_byte_offset(tile: int, row: int, col: int, tew_bytes: int, te: int = TE) -> int:
    """Reference Zvt byte offset in the 16*TE*TE physical tile array."""
    if tew_bytes == 1:
        ptile = tile
        minor = (2 * (row // (te // 2)) + (row % 2)) * 4 + (col % 4)
        major = ((row // 2) % (te // 4)) * (te // 4) + (col // 4)
    elif tew_bytes == 2:
        ptile = tile + (row // (te // 2))
        minor = (row % 2) * 4 + (col % 2) * 2 + ((col // 2) % 2) * 8
        major = ((row // 2) % (te // 4)) * (te // 4) + (col // 4)
    elif tew_bytes == 4:
        ptile = tile + 2 * (row // (te // 2)) + ((col & 2) >> 1)
        minor = (row % 2) * 8 + (col % 2) * 4
        major = ((row // 2) % (te // 4)) * (te // 4) + (col // 4)
    else:
        raise ValueError(f"Unsupported tew_bytes={tew_bytes}")
    return ptile * te * te + major * 16 + minor


def _zvt_write_slice(tiles_mem, tile, pattern, slice_idx, data, tew_bytes, te=TE):
    for elem in range(te):
        r, c = (slice_idx, elem) if pattern == 0 else (elem, slice_idx)
        off = _zvt_punning_byte_offset(tile, r, c, tew_bytes, te)
        tiles_mem[off:off + tew_bytes] = data[elem * tew_bytes:(elem + 1) * tew_bytes]


def _zvt_read_slice(tiles_mem, tile, pattern, slice_idx, tew_bytes, te=TE):
    out = bytearray(te * tew_bytes)
    for elem in range(te):
        r, c = (slice_idx, elem) if pattern == 0 else (elem, slice_idx)
        off = _zvt_punning_byte_offset(tile, r, c, tew_bytes, te)
        out[elem * tew_bytes:(elem + 1) * tew_bytes] = tiles_mem[off:off + tew_bytes]
    return bytes(out)


@coreintflow_test(semihost_htif=False)
async def pe256_isa_bf16_fflags(fixture):
    """Verify BF16 ROD overflow (-> +/-Inf), dot overflow, 0*Inf, fflags/fcsr preservation, and FP32 RTZ."""
    await fixture.load_elf_and_lookup_symbols(
        _elf_path(), ["test_fn", "subtest_bf16_fflags", "bf16_records", "trap_count"]
    )
    await fixture.write_ptr("test_fn", "subtest_bf16_fflags")
    await fixture.run_to_halt(timeout_cycles=200000)
    assert not fixture.fault()
    assert await fixture.read_word("trap_count") == 0

    raw = await fixture.read("bf16_records", 8 * 4 * 4)
    recs = np.frombuffer(raw, dtype=np.uint32).reshape(8, 4)

    expected = [
        # (name, result_00, result_17_19, fflags, fcsr)
        ("overflow_acc_pos", 0x7F800000, 0x7F800000, 0x04, 0x04),
        ("overflow_acc_neg", 0xFF800000, 0xFF800000, 0x04, 0x04),
        ("overflow_dot", 0x7F800000, 0x7F800000, 0x04, 0x04),
        ("zero_times_inf", 0x7FC00000, 0x7FC00000, 0x10, 0x10),
        ("preserve_nx_uf_dz_normal", 0x3F800001, 0x3F800001, 0x0B, 0x0B),
        ("preserve_nx_uf_dz_with_of", 0x7F800000, 0x7F800000, 0x0F, 0x4F),
        ("preserve_nx_uf_dz_with_nv", 0x7FC00000, 0x7FC00000, 0x1F, 0x5F),
        ("fp32_rtz_non_rod_overflow", 0x7F7FFFFF, 0x7F7FFFFF, 0x04, 0x24),
    ]
    for i, (name, exp00, exp1719, exp_ff, exp_fc) in enumerate(expected):
        r00, r1719, ff, fc = [int(x) for x in recs[i]]
        print(
            f"[BF16_FFLAGS] {name}: [0,0]=0x{r00:08x} [17,19]=0x{r1719:08x} "
            f"fflags=0x{ff:02x} fcsr=0x{fc:02x}",
            flush=True,
        )
        assert r00 == exp00, f"{name} [0,0]: got 0x{r00:08x}, expected 0x{exp00:08x}"
        assert r1719 == exp1719, f"{name} [17,19]: got 0x{r1719:08x}, expected 0x{exp1719:08x}"
        assert ff == exp_ff, f"{name} fflags: got 0x{ff:02x}, expected 0x{exp_ff:02x}"
        assert fc == exp_fc, f"{name} fcsr: got 0x{fc:02x}, expected 0x{exp_fc:02x}"


@coreintflow_test(semihost_htif=False)
async def pe256_isa_exceptions(fixture):
    """Verify Zvt v0.5 spec exceptions + project-specific vtdiscard vstart != 0 constraint."""
    await fixture.load_elf_and_lookup_symbols(
        _elf_path(), ["test_fn", "subtest_zvt_exceptions", "exc_records", "trap_count"]
    )
    await fixture.write_ptr("test_fn", "subtest_zvt_exceptions")
    await fixture.run_to_halt(timeout_cycles=200000)
    assert not fixture.fault()

    raw = await fixture.read("exc_records", 12 * 6 * 4)
    recs = np.frombuffer(raw, dtype=np.uint32).reshape(12, 6)

    def _row(i):
        return tuple(int(x) for x in recs[i])

    # --- Zvt v0.5 spec checks ---
    # [0] SEW=8, TWIDEN=2 via msetmtype -> vill=1, mtype=0, vl=0, no trap
    traps, _, _, vtype, mtype, vl = _row(0)
    print(f"[SPEC] sew8_twiden2_msetmtype: traps={traps} vtype=0x{vtype:08x} mtype=0x{mtype:08x} vl={vl}", flush=True)
    assert (traps, vtype, mtype, vl) == (0, 0x80000000, 0, 0)

    # [1] SEW=8, TWIDEN=2 via msetmtypei -> vill=1, mtype=0, vl=0, no trap
    traps, _, _, vtype, mtype, vl = _row(1)
    print(f"[SPEC] sew8_twiden2_msetmtypei: traps={traps} vtype=0x{vtype:08x} mtype=0x{mtype:08x} vl={vl}", flush=True)
    assert (traps, vtype, mtype, vl) == (0, 0x80000000, 0, 0)

    # [2..5] vstart != 0 on vtmms / vtfmm.alt / vtfmm / vtzero
    vstart_cases = [
        (2, "vstart_nz_vtmms", 0xF28800F7),
        (3, "vstart_nz_vtfmm_bf16", 0xF28810F7),
        (4, "vstart_nz_vtfmm_fp32", 0xF2881077),
        (5, "vstart_nz_vtzero", 0x43E06057),
    ]
    for idx, name, exp_mtval in vstart_cases:
        traps, mcause, mtval, tile_after, vs_trap, _ = _row(idx)
        print(
            f"[SPEC] {name}: traps={traps} mcause={mcause} mtval=0x{mtval:08x} "
            f"tile=0x{tile_after:08x} vstart_at_trap={vs_trap}",
            flush=True,
        )
        assert traps == 1 and mcause == 2, f"{name}: traps={traps} mcause={mcause}"
        assert mtval == exp_mtval, f"{name}: mtval=0x{mtval:08x} != 0x{exp_mtval:08x}"
        assert tile_after == 0x12345678, f"{name}: tile corrupted to 0x{tile_after:08x}"
        assert vs_trap == 1, f"{name}: vstart_at_trap={vs_trap}"

    # [6] vtdiscard traps on MS=Off
    traps, mcause, mtval, ms_after, _, _ = _row(6)
    print(f"[SPEC] vtdiscard_ms_off: traps={traps} mcause={mcause} mtval=0x{mtval:08x} ms_after={ms_after}", flush=True)
    assert (traps, mcause, mtval, ms_after) == (1, 2, 0x43C06057, 0)

    # [7] vtdiscard traps on vill=1
    traps, mcause, mtval, ms_after, vtype, _ = _row(7)
    print(
        f"[SPEC] vtdiscard_vill1: traps={traps} mcause={mcause} mtval=0x{mtval:08x} "
        f"ms_after={ms_after} vtype=0x{vtype:08x}",
        flush=True,
    )
    assert (traps, mcause, mtval, ms_after, vtype) == (1, 2, 0x43C06057, 3, 0x80000000)

    # [8] vtdiscard succeeds on mtwiden=0 (MS Dirty -> Initial)
    traps, _, _, ms_before, ms_after, mt_before = _row(8)
    print(
        f"[SPEC] vtdiscard_mtwiden0_legal: traps={traps} ms={ms_before}->{ms_after} mtype=0x{mt_before:08x}",
        flush=True,
    )
    assert (traps, ms_before, ms_after, mt_before) == (0, 3, 1, 0)

    # --- Project-specific constraint (distinct from Zvt v0.5 spec) ---
    # [9] vtdiscard with vstart != 0 traps (mcause=2) without mutating MS=Dirty
    traps, mcause, mtval, ms_before, ms_after, vs_trap = _row(9)
    print(
        f"[PROJECT-SPECIFIC] vtdiscard_vstart_nz: traps={traps} mcause={mcause} "
        f"mtval=0x{mtval:08x} ms={ms_before}->{ms_after} vstart_at_trap={vs_trap}",
        flush=True,
    )
    assert (traps, mcause, mtval, ms_before, ms_after, vs_trap) == (
        1, 2, 0x43C06057, 3, 3, 1
    )

    # [10] Recovery after clearing vstart=0: vtdiscard succeeds, MS Dirty -> Initial
    traps, _, _, ms_after, vs_after, _ = _row(10)
    print(
        f"[PROJECT-SPECIFIC] vtdiscard_vstart_recovery: traps={traps} ms_after={ms_after} vstart_after={vs_after}",
        flush=True,
    )
    assert (traps, ms_after, vs_after) == (0, 1, 0)

    total_traps = await fixture.read_word("trap_count")
    assert total_traps == 7, f"Expected 7 total traps, got {total_traps}"


@coreintflow_test(semihost_htif=False)
async def pe256_isa_punning_mask(fixture):
    """Verify 256-PE (TE=32) cross-TEW tile punning and explicit RVV v0.t masking."""
    await fixture.load_elf_and_lookup_symbols(
        _elf_path(),
        [
            "test_fn",
            "subtest_punning_and_mask",
            "in_buf",
            "out_buf",
            "mask_vadd_e8_out",
            "mask_vle32_out",
            "mask_vse32_out",
            "mask_vfadd_f32_out",
            "mask_zvt_vtmv_out",
            "mask_vtle8_vm0_rec",
            "trap_count",
        ],
    )

    in_bytes = np.array(
        [(((i * 37 + 13) ^ (i >> 2)) | 1) & 0xFF for i in range(4096)],
        dtype=np.uint8,
    )
    await fixture.write("in_buf", in_bytes)
    await fixture.write("out_buf", np.zeros(10240, dtype=np.uint8))
    await fixture.write_ptr("test_fn", "subtest_punning_and_mask")
    await fixture.run_to_halt(timeout_cycles=400000)
    assert not fixture.fault()

    # --- Verify TE=32 cross-TEW tile punning ---
    tiles = bytearray(16 * TE * TE)
    raw_in = in_bytes.tobytes()
    for t in range(4):
        for row in range(TE):
            off = t * TE * TE + row * TE
            _zvt_write_slice(tiles, t, 0, row, raw_in[off:off + TE], 1, te=TE)

    exp_out = bytearray(10240)
    for row in range(TE):
        exp_out[row * 64:(row + 1) * 64] = _zvt_read_slice(tiles, 0, 0, row, 2, te=TE)
    for col in range(TE):
        exp_out[2048 + col * 64:2048 + (col + 1) * 64] = _zvt_read_slice(tiles, 0, 1, col, 2, te=TE)
    for row in range(TE):
        exp_out[4096 + row * 128:4096 + (row + 1) * 128] = _zvt_read_slice(tiles, 0, 0, row, 4, te=TE)

    # Partial vtzero (tm=21, tn=19, tk=0) on mt4 at EEW=16
    for row in range(TE):
        _zvt_write_slice(tiles, 4, 0, row, raw_in[row * 64:(row + 1) * 64], 2, te=TE)
    for row in range(21):
        for col in range(19):
            off = _zvt_punning_byte_offset(4, row, col, 2, te=TE)
            tiles[off:off + 2] = b"\x00\x00"
    for row in range(TE):
        exp_out[8192 + row * 64:8192 + (row + 1) * 64] = _zvt_read_slice(tiles, 4, 0, row, 2, te=TE)

    actual_out = np.frombuffer(await fixture.read("out_buf", 10240), dtype=np.uint8)
    expected_out = np.frombuffer(exp_out, dtype=np.uint8)
    mism = np.where(actual_out != expected_out)[0]
    assert len(mism) == 0, (
        f"TE=32 punning mismatch at byte {mism[0]}: "
        f"got 0x{actual_out[mism[0]]:02x}, expected 0x{expected_out[mism[0]]:02x} "
        f"({len(mism)} total mismatches)"
    )

    # --- Verify explicit RVV masking (v0.t) across all VLEN=256 lanes ---
    # B1: vadd.vv e8m1 (32 lanes), v0 = 0xA55A3CC3
    mask_e8 = 0xA55A3CC3
    exp_vadd = np.array(
        [
            ((10 + i + 100 + 2 * i) & 0xFF) if ((mask_e8 >> i) & 1) else (0xE0 ^ i)
            for i in range(32)
        ],
        dtype=np.uint8,
    )
    act_vadd = np.frombuffer(await fixture.read("mask_vadd_e8_out", 32), dtype=np.uint8)
    np.testing.assert_array_equal(act_vadd, exp_vadd)

    # B2 & B3: vle32.v / vse32.v e32m4 (32 lanes = 128B), v0 = 0x5A3CC3A5
    mask_e32 = 0x5A3CC3A5
    exp_vle = np.array(
        [
            (0x10000000 + i * 0x010101 + 7) if ((mask_e32 >> i) & 1) else (0xDEAD0000 | i)
            for i in range(32)
        ],
        dtype=np.uint32,
    )
    exp_vse = np.array(
        [
            (0x10000000 + i * 0x010101 + 7) if ((mask_e32 >> i) & 1) else 0xA5A5A5A5
            for i in range(32)
        ],
        dtype=np.uint32,
    )
    act_vle = np.frombuffer(await fixture.read("mask_vle32_out", 128), dtype=np.uint32)
    act_vse = np.frombuffer(await fixture.read("mask_vse32_out", 128), dtype=np.uint32)
    act_zvt = np.frombuffer(await fixture.read("mask_zvt_vtmv_out", 128), dtype=np.uint32)
    np.testing.assert_array_equal(act_vle, exp_vle)
    np.testing.assert_array_equal(act_vse, exp_vse)
    np.testing.assert_array_equal(act_zvt, exp_vle)

    # B4: vfadd.vv e32m2 (16 FP32 lanes), v0 = 0xA55A
    mask_f32 = 0xA55A
    exp_vfadd = np.array(
        [
            struct.unpack("<I", struct.pack("<f", (i + 1) + (i + 1) * 0.25))[0]
            if ((mask_f32 >> i) & 1)
            else struct.unpack("<I", struct.pack("<f", -100.0 - i))[0]
            for i in range(16)
        ],
        dtype=np.uint32,
    )
    act_vfadd = np.frombuffer(await fixture.read("mask_vfadd_f32_out", 64), dtype=np.uint32)
    np.testing.assert_array_equal(act_vfadd, exp_vfadd)

    # B5: vtle8 with vm=0 trapped (mcause=2)
    vm0_rec = np.frombuffer(await fixture.read("mask_vtle8_vm0_rec", 24), dtype=np.uint32)
    assert int(vm0_rec[0]) == 1 and int(vm0_rec[1]) == 2, f"vtle8 vm=0 rec={vm0_rec}"
    assert await fixture.read_word("trap_count") == 1
    print("PASS pe256_isa_punning_mask (10240B TE=32 punning + 256b v0.t masks + vm=0 trap)", flush=True)


@coreintflow_test(semihost_htif=False)
async def pe256_isa_misaligned(fixture):
    """Verify misaligned scalar, vector (including masked), and Zvt tile loads/stores on 256-PE."""
    await fixture.load_elf_and_lookup_symbols(
        _elf_path(),
        [
            "test_fn",
            "subtest_misaligned",
            "misalign_fail_mask",
            "misalign_fail_first",
            "misalign_checks_run",
            "misalign_tile_traps",
            "misalign_scalar_traps",
            "misalign_vec_traps",
            "trap_count",
        ],
    )
    await fixture.write_ptr("test_fn", "subtest_misaligned")
    await fixture.run_to_halt(timeout_cycles=300000)
    assert not fixture.fault()

    checks_run = await fixture.read_word("misalign_checks_run")
    fail_mask = await fixture.read_word("misalign_fail_mask")
    fail_first = await fixture.read_word("misalign_fail_first")
    scalar_traps = await fixture.read_word("misalign_scalar_traps")
    vec_traps = await fixture.read_word("misalign_vec_traps")
    tile_traps = await fixture.read_word("misalign_tile_traps")
    total_traps = await fixture.read_word("trap_count")

    print(
        f"[MISALIGNED] checks={checks_run} fail_mask=0x{fail_mask:08x} "
        f"scalar_traps={scalar_traps} vec_traps={vec_traps} tile_traps={tile_traps}",
        flush=True,
    )
    assert checks_run == 15, f"Expected 15 misaligned checks, got {checks_run}"
    assert fail_mask == 0 and fail_first == 0xFFFFFFFF, (
        f"Misaligned check failed: first_id={fail_first}, fail_mask=0x{fail_mask:08x}"
    )
    assert scalar_traps == 0, f"Unexpected scalar misaligned traps: {scalar_traps}"
    assert vec_traps == 0, f"Unexpected vector misaligned traps: {vec_traps}"
    # 2 (vtle16 row/col) + 3 (vtle32 +1/+2/+3) + 1 (vtse16) + 2 (vtse32) + 2 (vstart=19 vtle16/vtse32) = 10
    assert tile_traps == 10 and total_traps == 10, (
        f"Expected 10 Zvt tile misaligned traps, got tile={tile_traps} total={total_traps}"
    )


if __name__ == "__main__":
    coreintflow_main()
