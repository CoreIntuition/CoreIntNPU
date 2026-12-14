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
"""Fetches, verifies, patches, and caches external RTL & Chisel dependencies.

Exact commits, URLs, SHA256s, and patches mirror rules/repos.bzl & rules/repo_defs.bzl.
"""

import argparse
import hashlib
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import urllib.request
import zipfile


DEPS = {
    "llvm_firtool": {
        "url": "https://repo1.maven.org/maven2/org/chipsalliance/llvm-firtool/1.114.0/llvm-firtool-1.114.0.jar",
        "sha256": "f93a831e6b5696df2e3327626df3cc183e223bf0c9c0fddf9ae9e51f502d0492",
        "filename": "llvm-firtool-1.114.0.jar",
        "strip_prefix": "",
        "patches": [],
    },
    "common_cells": {
        "url": "https://github.com/pulp-platform/common_cells/archive/6aeee85d0a34fedc06c14f04fd6363c9f7b4eeea.zip",
        "sha256": "4d27dfb483e856556812bac7760308ea1b576adc4bd172d08f7421cea488e5ab",
        "filename": "common_cells-6aeee85d.zip",
        "strip_prefix": "common_cells-6aeee85d0a34fedc06c14f04fd6363c9f7b4eeea",
        "patches": [],
    },
    "cvfpu": {
        "url": "https://github.com/openhwgroup/cvfpu/archive/bb65bdedd07711dfd41c621382f940a5cbb93046.zip",
        "sha256": "0723e6a6feb8e033679d2f9145f99ee4fb26c80e67b3662a8eec9b61bd30f6cc",
        "filename": "cvfpu-bb65bded.zip",
        "strip_prefix": "cvfpu-bb65bdedd07711dfd41c621382f940a5cbb93046",
        "patches": [
            "third_party/cvfpu/0001-Fix-max_num_lanes-issue-in-DC.patch",
            "third_party/cvfpu/0002-Remove-SVH-includes.patch",
            "third_party/cvfpu/0003-Fill-in-unreachable-state-in-fpnew_divsqrt_th_32-fsm.patch",
            "third_party/cvfpu/0004-Remove-ternary-operator-from-pkg-causing-dc-crash.patch",
            "third_party/cvfpu/0005-Fix-fsm-complete.patch",
            "third_party/cvfpu/0006-Fix-syn-tool-compatibility-issues.patch",
            "third_party/cvfpu/0007-Fix-nan-boxing-divsqrt.patch",
            "third_party/cvfpu/0008-Fix-num-lanes-multifmt-slice.patch",
            "third_party/cvfpu/0009-Rebalance-fpnew-fma-pipeline-stages.patch",
            "third_party/cvfpu/0010-Move-LZA-leading-zero-counter-to-norm-stage.patch",
        ],
    },
    "fpu_div_sqrt_mvp": {
        "url": "https://github.com/pulp-platform/fpu_div_sqrt_mvp/archive/86e1f558b3c95e91577c41b2fc452c86b04e85ac.zip",
        "sha256": "27bd475637d51215416acf6fdb78e613569f8de0b90040ccc0e3e4679572d8c4",
        "filename": "fpu_div_sqrt_mvp-86e1f558.zip",
        "strip_prefix": "fpu_div_sqrt_mvp-86e1f558b3c95e91577c41b2fc452c86b04e85ac",
        "patches": [],
    },
    "RVVI": {
        "url": "https://github.com/riscv-verification/RVVI/archive/5786f0d39b84f3fd15ef75b792bdea4281941afe.zip",
        "sha256": "18090eed44752f88e84d7631dc525c130ba6c6a5143d7cc2004dc2ca3641eaa2",
        "filename": "RVVI-5786f0d3.zip",
        "strip_prefix": "RVVI-5786f0d39b84f3fd15ef75b792bdea4281941afe",
        "patches": [
            "third_party/RVVI/0001-Rename-name-queue-to-avoid-conflict.patch",
            "third_party/RVVI/0002-Add-rvviTrace-matrix-tile-interface.patch",
        ],
    },
    "rocket_chip": {
        "url": "https://github.com/chipsalliance/rocket-chip/archive/f517abbf41abb65cea37421d3559f9739efd00a9.zip",
        "sha256": "e77bb13328e919ca43ba83a1c110b5314900841125b9ff22813a4b9fe73672a2",
        "filename": "rocket-chip-f517abbf.zip",
        "strip_prefix": "rocket-chip-f517abbf41abb65cea37421d3559f9739efd00a9",
        "patches": [],
    },
    "diplomacy": {
        "url": "https://github.com/chipsalliance/diplomacy/archive/6590276fa4dac315ae7c7c01371b954c5687a473.zip",
        "sha256": "3f536b2eba360eb71a542d2a201eabe3a45cfa86302f14d1d565def0ed43ee20",
        "filename": "diplomacy-6590276f.zip",
        "strip_prefix": "diplomacy-6590276fa4dac315ae7c7c01371b954c5687a473",
        "patches": [],
    },
    "libsystemctlm_soc": {
        "url": "https://github.com/Xilinx/libsystemctlm-soc/archive/79d624f3c7300a2ead97ca35e683c38f0b6f5021.zip",
        "sha256": "5c9d08bd33eb6738e3b4a0dda81e24a6d30067e8149bada6ae05aedcab5b786c",
        "filename": "libsystemctlm-soc-79d624f3.zip",
        "strip_prefix": "libsystemctlm-soc-79d624f3c7300a2ead97ca35e683c38f0b6f5021",
        "patches": [],
    },
}

ASYNCQUEUE_ROCKET_FILES = [
    "src/main/scala/util/AsyncQueue.scala",
    "src/main/scala/util/AsyncResetReg.scala",
    "src/main/scala/util/Counters.scala",
    "src/main/scala/util/Crossing.scala",
    "src/main/scala/util/ShiftReg.scala",
    "src/main/scala/util/SynchronizerReg.scala",
    "src/main/scala/util/package.scala",
]
ASYNCQUEUE_DIPLOMACY_FILE = "diplomacy/src/diplomacy/nodes/HeterogeneousBag.scala"


def sha256_file(path: str) -> str:
  h = hashlib.sha256()
  with open(path, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
      h.update(chunk)
  return h.hexdigest()


def ensure_download(downloads_dir: str, spec: dict) -> str:
  os.makedirs(downloads_dir, exist_ok=True)
  dst = os.path.join(downloads_dir, spec["filename"])
  if os.path.isfile(dst) and sha256_file(dst) == spec["sha256"]:
    return dst
  tmp = dst + f".tmp.{os.getpid()}"
  print(f"[rtl-deps] Downloading {spec['url']}...", file=sys.stderr, flush=True)
  urllib.request.urlretrieve(spec["url"], tmp)
  actual = sha256_file(tmp)
  if actual != spec["sha256"]:
    os.remove(tmp)
    raise RuntimeError(f"SHA256 mismatch for {spec['filename']}: expected {spec['sha256']}, got {actual}")
  os.replace(tmp, dst)
  return dst


def ensure_unpacked(repo_root: str, downloads_dir: str, unpacked_dir: str, name: str, spec: dict) -> str:
  patch_hash = hashlib.sha256()
  patch_hash.update(spec["sha256"].encode())
  for rel_patch in spec["patches"]:
    p = os.path.join(repo_root, rel_patch)
    with open(p, "rb") as f:
      patch_hash.update(f.read())
  digest = patch_hash.hexdigest()[:12]
  target_dir = os.path.join(unpacked_dir, f"{name}-{digest}")
  stamp = os.path.join(target_dir, ".coreintnpu_ready")
  if os.path.isfile(stamp):
    return target_dir

  archive = ensure_download(downloads_dir, spec)
  os.makedirs(unpacked_dir, exist_ok=True)
  tmp_dir = tempfile.mkdtemp(prefix=f"{name}_tmp_", dir=unpacked_dir)
  try:
    with zipfile.ZipFile(archive, "r") as zf:
      prefix = spec["strip_prefix"] + "/" if spec["strip_prefix"] else ""
      for info in zf.infolist():
        if info.is_dir():
          continue
        rel = info.filename
        if prefix:
          if not rel.startswith(prefix):
            continue
          rel = rel[len(prefix):]
        if not rel:
          continue
        out_path = os.path.join(tmp_dir, rel)
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with zf.open(info, "r") as src, open(out_path, "wb") as dst:
          shutil.copyfileobj(src, dst)
        perm = (info.external_attr >> 16) & 0o777
        if perm:
          os.chmod(out_path, perm)

    for rel_patch in spec["patches"]:
      p = os.path.join(repo_root, rel_patch)
      res = subprocess.run(["patch", "-p1", "-i", p], cwd=tmp_dir, capture_output=True, text=True)
      if res.returncode != 0:
        # Some upstream patches have hand-edited hunk line counts that Bazel's
        # built-in patcher accepts; fall back to `git apply --recount`.
        res2 = subprocess.run(
            ["git", "apply", "--recount", "-p1", p],
            cwd=tmp_dir, capture_output=True, text=True,
        )
        if res2.returncode != 0:
          raise RuntimeError(
              f"Failed applying patch {rel_patch} to {name}:\n"
              f"patch: {res.stdout}\n{res.stderr}\n"
              f"git apply: {res2.stdout}\n{res2.stderr}"
          )

    with open(os.path.join(tmp_dir, ".coreintnpu_ready"), "w") as f:
      f.write(digest + "\n")
    if os.path.exists(target_dir):
      shutil.rmtree(target_dir)
    os.replace(tmp_dir, target_dir)
  except Exception:
    shutil.rmtree(tmp_dir, ignore_errors=True)
    raise
  return target_dir


def force_symlink(src: str, dst: str) -> None:
  os.makedirs(os.path.dirname(dst), exist_ok=True)
  if os.path.lexists(dst):
    if os.path.islink(dst) and os.readlink(dst) == src:
      return
    if os.path.isdir(dst) and not os.path.islink(dst):
      shutil.rmtree(dst)
    else:
      os.unlink(dst)
  os.symlink(src, dst)


def main() -> None:
  parser = argparse.ArgumentParser()
  parser.add_argument("--repo-root", required=True)
  parser.add_argument("--cache-dir", required=True)
  parser.add_argument("--resources-dir", required=True)
  parser.add_argument("--out-cmake-vars", required=True)
  args = parser.parse_args()

  downloads_dir = os.path.join(args.cache_dir, "downloads")
  unpacked_dir = os.path.join(args.cache_dir, "rtl-deps")

  dirs = {}
  for name, spec in DEPS.items():
    dirs[name] = ensure_unpacked(args.repo_root, downloads_dir, unpacked_dir, name, spec)

  # Ensure firtool binary is executable and install deterministic wrapper matching firtool.sh
  real_firtool = os.path.join(dirs["llvm_firtool"], "org.chipsalliance/llvm-firtool/linux-x64/bin/firtool")
  if not os.path.isfile(real_firtool):
    raise FileNotFoundError(f"Expected firtool binary at {real_firtool}")
  os.chmod(real_firtool, os.stat(real_firtool).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

  firtool_wrap_dir = os.path.join(dirs["llvm_firtool"], "wrapper_bin")
  os.makedirs(firtool_wrap_dir, exist_ok=True)
  firtool_wrapper = os.path.join(firtool_wrap_dir, "firtool")
  with open(firtool_wrapper, "w", encoding="utf-8") as f:
    f.write(
        "#!/usr/bin/env bash\n"
        "set -euo pipefail\n"
        "extra_args=()\n"
        'if [[ "${FIRTOOL_ENABLE_THREADING:-0}" != "1" ]]; then\n'
        "  has_disable=0\n"
        '  for arg in "$@"; do\n'
        '    if [[ "$arg" == "--mlir-disable-threading" ]]; then\n'
        "      has_disable=1\n"
        "      break\n"
        "    fi\n"
        "  done\n"
        '  if [[ "$has_disable" -eq 0 ]]; then\n'
        '    extra_args+=("--mlir-disable-threading")\n'
        "  fi\n"
        "fi\n"
        f'exec "{real_firtool}" "${{extra_args[@]}}" "$@"\n'
    )
  os.chmod(firtool_wrapper, 0o755)

  # Stage the 8 asyncqueue Scala source files into one clean directory
  asyncqueue_dir = os.path.join(unpacked_dir, "asyncqueue_src")
  os.makedirs(asyncqueue_dir, exist_ok=True)
  for rel in ASYNCQUEUE_ROCKET_FILES:
    force_symlink(os.path.join(dirs["rocket_chip"], rel), os.path.join(asyncqueue_dir, os.path.basename(rel)))
  force_symlink(
      os.path.join(dirs["diplomacy"], ASYNCQUEUE_DIPLOMACY_FILE),
      os.path.join(asyncqueue_dir, os.path.basename(ASYNCQUEUE_DIPLOMACY_FILE)),
  )

  # Stage Chisel classpath resources (stripped hdl/verilog + hdl/verilog/rvv + external/*)
  res = args.resources_dir
  os.makedirs(res, exist_ok=True)
  for stripped in ("ClockGate.sv", "RstSync.sv", "Sram.v"):
    force_symlink(os.path.join(args.repo_root, "hdl/verilog", stripped), os.path.join(res, stripped))
  force_symlink(os.path.join(args.repo_root, "hdl/verilog/rvv"), os.path.join(res, "hdl/verilog/rvv"))
  for ext_name in ("common_cells", "cvfpu", "fpu_div_sqrt_mvp", "RVVI"):
    force_symlink(dirs[ext_name], os.path.join(res, "external", ext_name))

  os.makedirs(os.path.dirname(os.path.abspath(args.out_cmake_vars)), exist_ok=True)
  with open(args.out_cmake_vars, "w", encoding="utf-8") as f:
    f.write(f'set(COREINTNPU_FIRTOOL_DIR "{firtool_wrap_dir}")\n')
    f.write(f'set(COREINTNPU_FIRTOOL_BIN "{firtool_wrapper}")\n')
    f.write(f'set(COREINTNPU_FIRTOOL_REAL_BIN "{real_firtool}")\n')
    f.write(f'set(COREINTNPU_COMMON_CELLS_DIR "{dirs["common_cells"]}")\n')
    f.write(f'set(COREINTNPU_CVFPU_DIR "{dirs["cvfpu"]}")\n')
    f.write(f'set(COREINTNPU_FPU_DIV_SQRT_MVP_DIR "{dirs["fpu_div_sqrt_mvp"]}")\n')
    f.write(f'set(COREINTNPU_RVVI_DIR "{dirs["RVVI"]}")\n')
    f.write(f'set(COREINTNPU_ASYNCQUEUE_SRC_DIR "{asyncqueue_dir}")\n')
    f.write(f'set(COREINTNPU_CHISEL_RESOURCES_DIR "{res}")\n')
    f.write(f'set(COREINTNPU_LIBSYSTEMCTLM_SOC_DIR "{dirs["libsystemctlm_soc"]}")\n')


if __name__ == "__main__":
  main()
