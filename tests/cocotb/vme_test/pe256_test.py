# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
"""Run an IREE-generated Zvt kernel on RTL (256-PE or 512-PE) or MPACT against the same oracle."""
import hashlib
import os
from pathlib import Path

import numpy as np
from coreintnpu_test_utils.coreintflow.runner import coreintflow_main, coreintflow_test


def _tosa_apply_scale_double_round(
    value: np.ndarray, multiplier: np.ndarray, shift: np.ndarray
) -> np.ndarray:
    """Pure-integer TOSA 1.0 apply_scale (DOUBLE_ROUND) reference matching RVV vsmul+vssra."""
    v = value.astype(np.int64)
    m = multiplier.astype(np.int64)
    s = shift.astype(np.int64)
    prod = v * m
    # TOSA shifts are total right shifts. Only s > 31 has a sign correction.
    rnd = np.left_shift(np.int64(1), s - 1)
    dr_mask = s > 31
    extra = np.where(v >= 0, np.int64(1 << 30), np.int64(-(1 << 30)))
    rnd = np.where(dr_mask, rnd + extra, rnd)
    return ((prod + rnd) >> s).astype(np.int32)


def _bf16_from_f32(x: np.ndarray) -> np.ndarray:
    u = x.astype(np.float32).view(np.uint32)
    # Round to nearest even (IEEE RNE) to BF16
    rounding_bias = ((u >> 16) & np.uint32(1)) + np.uint32(0x7FFF)
    return ((u + rounding_bias) >> 16).astype(np.uint16)


def _f32_from_bf16(b: np.ndarray) -> np.ndarray:
    return (b.astype(np.uint32) << 16).view(np.float32)


@coreintflow_test(semihost_htif=False)
async def pe256_gemm(fixture):
    elf = Path(os.environ["PE256_ELF"])
    _, kind, shape = elf.stem.split("_")
    m, n, k = map(int, shape.split("x"))
    rng = np.random.default_rng(123)
    print(elf, hashlib.sha256(elf.read_bytes()).hexdigest(), flush=True)

    if kind in ("i8", "bf16"):
        fp = kind == "bf16"
        lhs = rng.integers(-7, 8, (m, k), dtype=np.int32)
        rhs = rng.integers(-7, 8, (k, n), dtype=np.int32)
        expected = lhs @ rhs
        if fp:
            expected = expected.astype(np.float32)
        await fixture.load_elf_and_lookup_symbols(
            str(elf), ["lhs", "rhs", "output", "status"]
        )
        for name, mat in (("lhs", lhs), ("rhs", rhs)):
            if fp:
                mat = (mat.astype(np.float32).view(np.uint32) >> 16).astype(
                    np.uint16
                )
            else:
                mat = mat.astype(np.int8)
            await fixture.write(name, mat.flatten().view(np.uint8))
        await fixture.write(
            "output", np.full(expected.nbytes, 0xA5, dtype=np.uint8)
        )
        await fixture.run_to_halt(timeout_cycles=200000)
        assert not fixture.fault()
        assert await fixture.read_word("status") == 0
        data = await fixture.read("output", expected.nbytes)
        actual = np.frombuffer(data, dtype=expected.dtype).reshape(m, n)
        np.testing.assert_array_equal(
            actual.view(np.uint32), expected.view(np.uint32)
        )
        print(
            "PASS",
            elf.stem,
            actual.size,
            hashlib.sha256(data).hexdigest(),
            flush=True
        )
        return

    if kind == "i8requant":
        lhs = rng.integers(-12, 13, (m, k), dtype=np.int8)
        rhs = rng.integers(-12, 13, (k, n), dtype=np.int8)
        bias = rng.integers(-200, 201, (n, ), dtype=np.int32)
        mul = rng.integers(1 << 30, (1 << 31) - 1, (n, ), dtype=np.int32)
        # Mix both paths in every tile. Anchor two unsaturated lanes so a
        # small shift accidentally treated as a large shift cannot pass.
        shift = np.resize(
            np.array([29, 30, *range(31, 39), 2, 62], np.int8), n
        )
        rhs[:, :2] = 0
        bias[:2] = 2
        mul[:2] = 1 << 30
        acc = lhs.astype(np.int32) @ rhs.astype(np.int32) + bias[None, :]
        scaled = _tosa_apply_scale_double_round(
            acc, mul[None, :], shift[None, :]
        )
        expected = np.clip(scaled - 26, -26, 63).astype(np.int8)

        await fixture.load_elf_and_lookup_symbols(
            str(elf),
            ["lhs", "rhs", "bias", "mul", "shift", "output", "status"]
        )
        await fixture.write("lhs", lhs.flatten().view(np.uint8))
        await fixture.write("rhs", rhs.flatten().view(np.uint8))
        await fixture.write("bias", bias.flatten().view(np.uint8))
        await fixture.write("mul", mul.flatten().view(np.uint8))
        await fixture.write("shift", shift.flatten().view(np.uint8))
        await fixture.write(
            "output", np.full(expected.nbytes, 0xA5, dtype=np.uint8)
        )
        await fixture.run_to_halt(timeout_cycles=200000)
        assert not fixture.fault()
        assert await fixture.read_word("status") == 0
        data = await fixture.read("output", expected.nbytes)
        actual = np.frombuffer(data, dtype=np.int8).reshape(m, n)
        np.testing.assert_array_equal(actual, expected)
        print(
            "PASS",
            elf.stem,
            actual.size,
            hashlib.sha256(data).hexdigest(),
            flush=True
        )
        return

    if kind == "i8conv3x3":
        ih, iw = m + 2, m + 2
        inp = rng.integers(-7, 8, (1, ih, iw, k), dtype=np.int8)
        w = rng.integers(-7, 8, (3, 3, k, n), dtype=np.int8)
        bias = rng.integers(-64, 65, (n, ), dtype=np.int32)
        acc = np.zeros((1, m, m, n), dtype=np.int32)
        for kh in range(3):
            for kw in range(3):
                acc += np.einsum(
                    "bhwc,co->bhwo",
                    inp[:, kh:kh + m, kw:kw + m, :].astype(np.int32),
                    w[kh, kw].astype(np.int32),
                )
        expected = np.clip((acc + bias[None, None, None, :]) >> 3, -128,
                           127).astype(np.int8)

        await fixture.load_elf_and_lookup_symbols(
            str(elf), ["lhs", "rhs", "bias", "output", "status"]
        )
        await fixture.write("lhs", inp.flatten().view(np.uint8))
        await fixture.write("rhs", w.flatten().view(np.uint8))
        await fixture.write("bias", bias.flatten().view(np.uint8))
        await fixture.write(
            "output", np.full(expected.nbytes, 0xA5, dtype=np.uint8)
        )
        await fixture.run_to_halt(timeout_cycles=300000)
        assert not fixture.fault()
        assert await fixture.read_word("status") == 0
        data = await fixture.read("output", expected.nbytes)
        actual = np.frombuffer(data, dtype=np.int8).reshape(1, m, m, n)
        np.testing.assert_array_equal(actual, expected)
        print(
            "PASS",
            elf.stem,
            actual.size,
            hashlib.sha256(data).hexdigest(),
            flush=True
        )
        return

    if kind == "bf16sigmoid":
        # Small scaled values so dot product lands cleanly in [-4, 4] sigmoid dynamic range
        lhs_f = (rng.integers(-4, 5,
                              (m, k)).astype(np.float32)) * np.float32(0.125)
        rhs_f = (rng.integers(-4, 5,
                              (k, n)).astype(np.float32)) * np.float32(0.125)
        lhs_b = _bf16_from_f32(lhs_f)
        rhs_b = _bf16_from_f32(rhs_f)
        mm_f64 = _f32_from_bf16(lhs_b).astype(
            np.float64
        ) @ _f32_from_bf16(rhs_b).astype(np.float64)
        sig_f64 = 1.0 / (1.0 + np.exp(-mm_f64))
        expected_b = _bf16_from_f32(sig_f64.astype(np.float32))

        await fixture.load_elf_and_lookup_symbols(
            str(elf), ["lhs", "rhs", "output", "status"]
        )
        await fixture.write("lhs", lhs_b.flatten().view(np.uint8))
        await fixture.write("rhs", rhs_b.flatten().view(np.uint8))
        await fixture.write(
            "output", np.full(expected_b.nbytes, 0xA5, dtype=np.uint8)
        )
        await fixture.run_to_halt(timeout_cycles=300000)
        assert not fixture.fault()
        assert await fixture.read_word("status") == 0
        data = await fixture.read("output", expected_b.nbytes)
        actual_b = np.frombuffer(data, dtype=np.uint16).reshape(m, n)
        ulp_diff = np.abs(
            actual_b.astype(np.int32) - expected_b.astype(np.int32)
        )
        assert int(
            np.max(ulp_diff)
        ) <= 1, f"bf16sigmoid max ULP diff {int(np.max(ulp_diff))} > 1"
        print(
            "PASS",
            elf.stem,
            actual_b.size,
            hashlib.sha256(data).hexdigest(),
            flush=True
        )
        return

    raise ValueError(f"Unsupported kernel kind: {kind}")


if __name__ == "__main__":
    coreintflow_main()
