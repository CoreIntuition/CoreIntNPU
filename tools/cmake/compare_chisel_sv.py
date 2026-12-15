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
"""Verifies byte-for-byte SHA256 identity between Mill and Bazel Chisel SV outputs."""

import argparse
import difflib
import hashlib
import os
import sys


def sha256_file(path: str) -> tuple[str, int]:
  h = hashlib.sha256()
  size = 0
  with open(path, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
      h.update(chunk)
      size += len(chunk)
  return h.hexdigest(), size


def main() -> None:
  parser = argparse.ArgumentParser()
  parser.add_argument(
      "--pair",
      action="append",
      required=True,
      help="Pair of paths in format <mill_sv>:<bazel_sv>",
  )
  args = parser.parse_args()

  failed = False
  for pair in args.pair:
    mill_path, bazel_path = pair.split(":", 1)
    name = os.path.basename(mill_path)
    if not os.path.isfile(mill_path):
      print(f"[FAIL] {name}: missing Mill output {mill_path}", file=sys.stderr)
      failed = True
      continue
    if not os.path.isfile(bazel_path):
      print(f"[FAIL] {name}: missing Bazel output {bazel_path}", file=sys.stderr)
      failed = True
      continue

    m_sha, m_sz = sha256_file(mill_path)
    b_sha, b_sz = sha256_file(bazel_path)
    if m_sha == b_sha:
      print(f"[PASS] {name}: byte-identical ({m_sz:,} bytes, sha256={m_sha})")
    else:
      failed = True
      print(
          f"[FAIL] {name}: MISMATCH!\n"
          f"  Mill : {m_sz:,} bytes sha256={m_sha} ({mill_path})\n"
          f"  Bazel: {b_sz:,} bytes sha256={b_sha} ({bazel_path})",
          file=sys.stderr,
      )
      with open(bazel_path, "r", errors="replace") as fb, open(mill_path, "r", errors="replace") as fm:
        diff = list(difflib.unified_diff(
            fb.readlines(), fm.readlines(),
            fromfile=bazel_path, tofile=mill_path, n=2
        ))
      for line in diff[:40]:
        sys.stderr.write(line)
      if len(diff) > 40:
        sys.stderr.write(f"... ({len(diff) - 40} more diff lines)\n")

  sys.exit(1 if failed else 0)


if __name__ == "__main__":
  main()
