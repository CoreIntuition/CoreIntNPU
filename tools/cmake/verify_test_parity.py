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


def main() -> int:
  parser = argparse.ArgumentParser()
  parser.add_argument("--preset", default="dev")
  args = parser.parse_args()

  res = subprocess.run(
      ["ctest", "--preset", args.preset, "-L", "ci", "-N"],
      capture_output=True,
      text=True,
      check=True,
  )
  tests = []
  for line in res.stdout.splitlines():
    m = re.match(r"^\s*Test\s+#\d+:\s+(\S+)\s*$", line)
    if m:
      tests.append(m.group(1))

  # Match longest prefix first so rules/chisel_hermeticity is counted separately
  # from top-level rules/*.
  ordered_prefixes = sorted(REQUIRED_SUITES.keys(), key=len, reverse=True)
  counts: Counter[str] = Counter()
  for t in tests:
    for prefix in ordered_prefixes:
      if t.startswith(prefix + "/"):
        counts[prefix] += 1
        break

  failed = False
  print(f"Total CTest -L ci tests discovered: {len(tests)}")
  for suite, min_cnt in sorted(REQUIRED_SUITES.items()):
    actual = counts[suite]
    status = "PASS" if actual >= min_cnt else "FAIL"
    print(f"  [{status}] {suite:32s}: {actual:3d} (expected >= {min_cnt})")
    if actual < min_cnt:
      failed = True

  if failed:
    return 1
  print("CoreIntNPU CTest CI parity check PASSED.")
  return 0


if __name__ == "__main__":
  sys.exit(main())
