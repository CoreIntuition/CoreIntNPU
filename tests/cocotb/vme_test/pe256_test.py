# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
"""Run an IREE-generated Zvt kernel on RTL or MPACT against the same oracle."""
import hashlib
import os
from pathlib import Path

import numpy as np
from coreintnpu_test_utils.coreintflow.runner import coreintflow_main, coreintflow_test


@coreintflow_test(semihost_htif=False)
async def pe256_gemm(fixture):
    elf = Path(os.environ["PE256_ELF"])
    _, kind, shape = elf.stem.split("_")
    fp = kind == "bf16"
    m, n, k = map(int, shape.split("x"))
    rng = np.random.default_rng(123)
    # Small integers give exact products and partial sums in FP32 as well.
    lhs = rng.integers(-7, 8, (m, k), dtype=np.int32)
    rhs = rng.integers(-7, 8, (k, n), dtype=np.int32)
    expected = lhs @ rhs
    if fp:
        expected = expected.astype(np.float32)
    print(elf, hashlib.sha256(elf.read_bytes()).hexdigest(), flush=True)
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
        "output", np.full(expected.nbytes, 0xa5, dtype=np.uint8)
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


if __name__ == "__main__":
    coreintflow_main()
