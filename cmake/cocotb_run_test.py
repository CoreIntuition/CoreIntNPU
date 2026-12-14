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
"""Runs a Cocotb test against a pre-built Verilator VPI model binary."""

from __future__ import annotations

import argparse
import os
import sys
import tempfile
from pathlib import Path

import cocotb_tools.config as cocotb_cfg
from cocotb_tools.check_results import get_results
from cocotb_tools.runner import get_runner


def main() -> int:
  parser = argparse.ArgumentParser()
  parser.add_argument("--model-dir", required=True)
  parser.add_argument("--hdl-toplevel", required=True)
  parser.add_argument("--test-module", required=True)
  parser.add_argument("--testcase", default="")
  parser.add_argument("--seed", default="")
  parser.add_argument("--verilator-root", required=True)
  parser.add_argument("--pythonpath", action="append", default=[])
  parser.add_argument("--runfiles-root", action="append", default=[])
  parser.add_argument("--waves", action="store_true")
  args = parser.parse_args()

  # cocotb_tools.runner builds child PYTHONPATH from sys.path, so update both.
  for p in reversed(args.pythonpath):
    if p and p not in sys.path:
      sys.path.insert(0, p)

  existing_pp = os.environ.get("PYTHONPATH", "")
  pp_parts = [p for p in args.pythonpath if p]
  if existing_pp:
    pp_parts.append(existing_pp)
  os.environ["PYTHONPATH"] = os.pathsep.join(pp_parts)

  cocotb_libs_dir = str(Path(cocotb_cfg.libs_dir).resolve())
  cur_ld = os.environ.get("LD_LIBRARY_PATH", "")
  ld_library_path = f"{cocotb_libs_dir}:{cur_ld}" if cur_ld else cocotb_libs_dir
  os.environ["LD_LIBRARY_PATH"] = ld_library_path
  os.environ["VERILATOR_ROOT"] = args.verilator_root

  extra_env: dict[str, str] = {
      "LD_LIBRARY_PATH": ld_library_path,
      "VERILATOR_ROOT": args.verilator_root,
  }
  if args.runfiles_root:
    rf_roots = os.pathsep.join(args.runfiles_root)
    os.environ["COREINTNPU_RUNFILES_ROOTS"] = rf_roots
    extra_env["COREINTNPU_RUNFILES_ROOTS"] = rf_roots

  runner = get_runner("verilator")
  with tempfile.TemporaryDirectory(prefix="coreintnpu_cocotb_") as tmpdir:
    results_xml = os.path.join(tmpdir, "results.xml")
    test_kwargs = {
        "hdl_toplevel": args.hdl_toplevel,
        "hdl_toplevel_lang": "verilog",
        "test_module": args.test_module,
        "build_dir": str(Path(args.model_dir).resolve()),
        "test_dir": tmpdir,
        "results_xml": results_xml,
        "extra_env": extra_env,
        "waves": args.waves,
    }
    if args.testcase:
      test_kwargs["testcase"] = args.testcase
    if args.seed:
      test_kwargs["seed"] = args.seed

    out_xml = runner.test(**test_kwargs)
    num_tests, num_failed = get_results(out_xml)
    if num_tests == 0 or num_failed > 0:
      return 1
  return 0


if __name__ == "__main__":
  sys.exit(main())
