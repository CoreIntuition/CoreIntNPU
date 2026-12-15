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
"""Builds a Verilator + Cocotb VPI simulation executable."""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path

import cocotb_tools.config as cocotb_cfg


def main() -> int:
  parser = argparse.ArgumentParser()
  parser.add_argument("--verilator-bin", required=True)
  parser.add_argument("--verilator-root", required=True)
  parser.add_argument("--cxx", required=True)
  parser.add_argument("--ar", required=True)
  parser.add_argument("--repo-root", required=True)
  parser.add_argument("--hdl-toplevel", required=True)
  parser.add_argument("--outdir", required=True)
  parser.add_argument("--vlt-tpl", required=True)
  parser.add_argument("--jobs", type=int, default=4)
  parser.add_argument("--trace", action="store_true")
  parser.add_argument("--vopt", action="append", default=[])
  parser.add_argument("--dpi-src", action="append", default=[])
  parser.add_argument("--verilog-src", action="append", default=[])
  args = parser.parse_args()

  outdir = Path(args.outdir).resolve()
  outdir.mkdir(parents=True, exist_ok=True)
  repo_root = Path(args.repo_root).resolve()

  cocotb_share_dir = Path(cocotb_cfg.share_dir).resolve()
  cocotb_libs_dir = Path(cocotb_cfg.libs_dir).resolve()
  verilator_cpp = cocotb_share_dir / "lib" / "verilator" / "verilator.cpp"
  vpi_so = cocotb_libs_dir / "libcocotbvpi_verilator.so"

  if not verilator_cpp.is_file():
    raise FileNotFoundError(f"Cocotb verilator.cpp not found at {verilator_cpp}")
  if not vpi_so.is_file():
    raise FileNotFoundError(f"Cocotb VPI library not found at {vpi_so}")

  vlt_tpl_text = Path(args.vlt_tpl).read_text(encoding="utf-8")
  expanded_vlt = outdir / f"{args.hdl_toplevel}.vlt"
  expanded_vlt.write_text(
      vlt_tpl_text.replace("{HDL_TOPLEVEL}", args.hdl_toplevel),
      encoding="utf-8",
  )

  # cocotb 2.0.1's verilator.cpp skips VerilatedVpi::doInertialPuts() when
  # VERILATOR_VERSION_INTEGER >= 5000000, breaking vpiInertialDelay writes on
  # --no-timing Verilator 5.052 models (Bazel's verilator_build_template.py
  # leaves VERILATOR_VERSION_INTEGER undefined so it always took the < 5000000
  # branch). Materialize a local copy with the inertial-put loop always enabled.
  verilator_cpp_src = verilator_cpp.read_text(encoding="utf-8")
  verilator_cpp_patched = verilator_cpp_src.replace(
      "#if VERILATOR_VERSION_INTEGER < 5000000",
      "#if 1  // Force VerilatedVpi::doInertialPuts() loop on Verilator 5.052",
  )
  verilator_main_wrapper = outdir / "cocotb_verilator_main.cpp"
  verilator_main_wrapper.write_text(verilator_cpp_patched, encoding="utf-8")

  ldflags = (
      f"-rdynamic -Wl,-rpath,{cocotb_libs_dir} "
      f"-L{cocotb_libs_dir} -lcocotbvpi_verilator -ldl"
  )

  verilator_cmd = [
      args.verilator_bin,
      "-cc",
      "--exe",
      "-Mdir",
      str(outdir),
      "--top-module",
      args.hdl_toplevel,
      "--vpi",
      "--prefix",
      "Vtop",
      "-o",
      args.hdl_toplevel,
      "-LDFLAGS",
      ldflags,
  ]
  if args.trace:
    verilator_cmd.append("--trace")
  verilator_cmd.extend(args.vopt)
  verilator_cmd.extend([
      f"-I{repo_root}",
      f"-I{repo_root / 'hdl' / 'verilog'}",
      str(verilator_main_wrapper),
      str(expanded_vlt),
  ])
  verilator_cmd.extend(args.dpi_src)
  verilator_cmd.extend(args.verilog_src)

  env = os.environ.copy()
  env["VERILATOR_ROOT"] = args.verilator_root

  subprocess.run(verilator_cmd, check=True, env=env, cwd=str(repo_root))

  make_cmd = [
      "make",
      f"-j{args.jobs}",
      "-C",
      str(outdir),
      "-f",
      "Vtop.mk",
      "OBJCACHE=",
      "OPT_FAST=-O3",
      f"CXX={args.cxx}",
      f"AR={args.ar}",
      f"LINK={args.cxx}",
  ]
  if args.trace:
    make_cmd.append("VM_TRACE=1")

  make_log = outdir / "make.log"
  proc = subprocess.run(
      make_cmd,
      env=env,
      stdout=subprocess.PIPE,
      stderr=subprocess.STDOUT,
      text=True,
  )
  make_log.write_text(proc.stdout or "", encoding="utf-8")
  if proc.returncode != 0:
    sys.stderr.write(proc.stdout or "")
    return proc.returncode

  out_bin = outdir / args.hdl_toplevel
  if not out_bin.is_file():
    raise FileNotFoundError(f"Expected Verilator cocotb binary not found: {out_bin}")
  return 0


if __name__ == "__main__":
  sys.exit(main())
