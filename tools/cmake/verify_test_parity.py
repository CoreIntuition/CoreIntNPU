#!/usr/bin/env python3
# Copyright 2026 CoreIntuition
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Verifies CoreIntNPU CTest CI suite coverage parity against Bazel baseline."""

from __future__ import annotations

import argparse
from collections import Counter
import re
import subprocess
import sys

# Required CI test packages and minimum expected test counts matching the
# Phase 2 Bazel baseline across RTL, Verilator, simulators, tools, ISG, FPGA,
# synthesis, and Cocotb DV.
REQUIRED_SUITES = {
    "rules/chisel_hermeticity": 1,
    "rules/chisel_lint": 1,
    "hdl/chisel/src/bus": 7,
    "hdl/chisel/src/common": 14,
    "hdl/chisel/src/coreintnpu": 18,
    "hdl/chisel/src/peripherals": 1,
    "hdl/verilog": 1,
    "tests/verilator_sim": 2,
    "examples": 1,
    "sw/coreintnpu_sim": 2,
    "sw/opt/litert-micro/test": 2,
    "sw/utils/nexus_loader": 1,
    "utils": 4,
    "rules": 2,
    "tests/isg": 14,
    "coreintnpu_test_utils": 3,
    "fpga": 4,
    "synthesis/rvv_core_mini/asap7": 2,
    "tests/cocotb/coreintnpu_dv": 4,
}

# Required nightly Cocotb RTL suites (checked when --require-nightly is passed).
REQUIRED_NIGHTLY_SUITES = {
    "tests/cocotb": 9,
    "tests/cocotb/csr_test": 3,
    "tests/cocotb/dma": 9,
    "tests/cocotb/vme_test": 10,
}


def _discover_tests(preset: str, label: str) -> list[str]:
    res = subprocess.run(
        ["ctest", "--preset", preset, "-L", label, "-N"],
        capture_output=True,
        text=True,
        check=True,
    )
    tests = []
    for line in res.stdout.splitlines():
        m = re.match(r"^\s*Test\s+#\d+:\s+(\S+)\s*$", line)
        if m:
            tests.append(m.group(1))
    return tests


def _check_suites(
    tests: list[str], required: dict[str, int], label: str
) -> bool:
    # Match longest prefix first so nested suites (e.g. rules/chisel_lint,
    # tests/cocotb/vme_test) are counted separately from parent prefixes.
    ordered_prefixes = sorted(required.keys(), key=len, reverse=True)
    counts: Counter[str] = Counter()
    for t in tests:
        for prefix in ordered_prefixes:
            if t.startswith(prefix + "/"):
                counts[prefix] += 1
                break

    failed = False
    print(f"Total CTest -L {label} tests discovered: {len(tests)}")
    for suite, min_cnt in sorted(required.items()):
        actual = counts[suite]
        status = "PASS" if actual >= min_cnt else "FAIL"
        print(f"  [{status}] {suite:32s}: {actual:3d} (expected >= {min_cnt})")
        if actual < min_cnt:
            failed = True
    return not failed


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--preset", default="dev")
    parser.add_argument(
        "--require-nightly",
        action="store_true",
        help="Also verify nightly Cocotb RTL suite registration (-L nightly).",
    )
    args = parser.parse_args()

    ci_tests = _discover_tests(args.preset, "ci")
    ok = _check_suites(ci_tests, REQUIRED_SUITES, "ci")

    if args.require_nightly:
        nightly_tests = _discover_tests(args.preset, "nightly")
        # Ensure nightly tests are strictly excluded from -L ci.
        overlap = sorted(set(ci_tests) & set(nightly_tests))
        if overlap:
            print(
                f"FAIL: nightly tests unexpectedly carry 'ci' label: {overlap}"
            )
            ok = False
        ok = _check_suites(
            nightly_tests, REQUIRED_NIGHTLY_SUITES, "nightly"
        ) and ok

    if not ok:
        return 1
    print("CoreIntNPU CTest parity check PASSED.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
