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
"""Verilates Verilog/SV sources and compiles generated C++ into a static archive.

Mirrors rules/verilator.bzl (_VERILATOR_COMPILE_SCRIPT + _verilator_cc_library_impl).
"""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
import shutil
import subprocess
import sys


def parse_active_units(gen_dir: str) -> set[str]:
  active = set()
  prefixes = ("VM_CLASSES_", "VM_SUPPORT_", "VM_GLOBAL_")
  for entry in os.scandir(gen_dir):
    if entry.is_file() and entry.name.endswith("_classes.mk"):
      with open(entry.path, "r", errors="replace") as f:
        in_target = False
        for line in f:
          line = line.strip()
          if "#" in line:
            line = line[:line.index("#")].strip()
          if not line:
            continue
          if "=" in line:
            in_target = any(line.startswith(p) for p in prefixes)
            line = line.split("=", 1)[1].strip()
          if in_target:
            for tok in line.replace("\\", " ").split():
              tok = tok.strip()
              if tok and tok != "\\":
                active.add(tok)
  return active


def main() -> None:
  parser = argparse.ArgumentParser()
  parser.add_argument("--verilator-bin", required=True)
  parser.add_argument("--verilator-root", required=True)
  parser.add_argument("--cxx", required=True)
  parser.add_argument("--ar", default="ar")
  parser.add_argument("--module-top", required=True)
  parser.add_argument("--prefix", required=True)
  parser.add_argument("--gen-dir", required=True)
  parser.add_argument("--out-lib", required=True)
  parser.add_argument("--repo-root", required=True)
  parser.add_argument("--systemc", action="store_true")
  parser.add_argument("--systemc-inc", default="")
  parser.add_argument("--trace", action="store_true")
  parser.add_argument("--jobs", type=int, default=max(1, min(os.cpu_count() or 4, 16)))
  parser.add_argument("--vopt", action="append", default=[])
  parser.add_argument("--copt", action="append", default=[])
  parser.add_argument("--src", action="append", required=True)
  args = parser.parse_args()

  # Clean generated dir to avoid stale .cpp/.o files across regenerations
  if os.path.isdir(args.gen_dir):
    shutil.rmtree(args.gen_dir)
  os.makedirs(args.gen_dir, exist_ok=True)
  obj_dir = os.path.join(args.gen_dir, "_objs")
  os.makedirs(obj_dir, exist_ok=True)

  vlt_cmd = [
      args.verilator_bin,
      "-j", str(min(args.jobs, 8)),
      "--no-std",
      "--output-groups", str(min(args.jobs, 32)),
      "--sc" if args.systemc else "--cc",
      "--top-module", args.module_top,
      "--prefix", args.prefix,
      "-Mdir", args.gen_dir,
  ]
  if args.trace:
    vlt_cmd.append("--trace-fst")
  vlt_cmd.extend(args.vopt)
  vlt_cmd.extend(args.src)

  env = os.environ.copy()
  env["VERILATOR_ROOT"] = args.verilator_root
  if args.systemc and args.systemc_inc:
    env["SYSTEMC_INCLUDE"] = args.systemc_inc
    env["SYSTEMC_LIBDIR"] = os.path.join(
        os.path.dirname(os.path.abspath(args.systemc_inc)), "lib"
    )

  res = subprocess.run(vlt_cmd, cwd=args.repo_root, env=env)
  if res.returncode != 0:
    print(f"[verilator] verilator_bin failed ({res.returncode}): {' '.join(vlt_cmd)}", file=sys.stderr)
    sys.exit(res.returncode)

  active_units = parse_active_units(args.gen_dir)
  cpp_files = []
  for entry in sorted(os.scandir(args.gen_dir), key=lambda e: e.name):
    if entry.is_file() and entry.name.endswith((".cpp", ".cc", ".cxx")):
      base = entry.name.rsplit(".", 1)[0]
      if not active_units or base in active_units:
        cpp_files.append(entry.path)

  if not cpp_files:
    print(f"[verilator] No generated C++ files found in {args.gen_dir}", file=sys.stderr)
    sys.exit(1)

  vlt_inc = os.path.join(args.verilator_root, "include")
  base_flags = [
      args.cxx,
      "-fPIC",
      "-O2",
      "-std=c++17",
      "-ffp-contract=off",
      "-Wno-sign-compare",
      "-Wno-unused-variable",
      "-Wno-unused-parameter",
      "-Wno-unused-but-set-variable",
      "-Wno-bool-operation",
      "-Wno-tautological-compare",
      f"-I{args.gen_dir}",
      f"-I{vlt_inc}",
      f"-I{os.path.join(vlt_inc, 'vltstd')}",
  ]
  if args.systemc:
    base_flags.append("-DVM_SC")
    if args.systemc_inc:
      base_flags.append(f"-I{args.systemc_inc}")
  if args.trace:
    base_flags.append("-DVM_TRACE")
    base_flags.append("-DVM_TRACE_FST")
  base_flags.extend(args.copt)

  def compile_one(cpp_path: str) -> str:
    obj_path = os.path.join(obj_dir, os.path.basename(cpp_path) + ".o")
    cmd = base_flags + ["-c", cpp_path, "-o", obj_path]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
      raise RuntimeError(f"Compile failed for {cpp_path}:\n{r.stdout}\n{r.stderr}")
    return obj_path

  objs = []
  with ThreadPoolExecutor(max_workers=args.jobs) as ex:
    futs = {ex.submit(compile_one, cp): cp for cp in cpp_files}
    for fut in as_completed(futs):
      objs.append(fut.result())
  objs.sort()

  os.makedirs(os.path.dirname(os.path.abspath(args.out_lib)), exist_ok=True)
  tmp_lib = args.out_lib + ".tmp"
  if os.path.exists(tmp_lib):
    os.remove(tmp_lib)
  ar_res = subprocess.run([args.ar, "rcs", tmp_lib] + objs)
  if ar_res.returncode != 0:
    sys.exit(ar_res.returncode)
  os.replace(tmp_lib, args.out_lib)


if __name__ == "__main__":
  main()
