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
"""CMake compatibility shim for bazel_tools.tools.python.runfiles."""

import os
from pathlib import Path


class _CMakeRunfiles:
  """Resolves Bazel-style runfile paths against CMake source/binary trees."""

  def __init__(self) -> None:
    roots = []
    for env_var in ("COREINTNPU_BUILD_DIR", "COREINTNPU_SOURCE_DIR"):
      val = os.environ.get(env_var)
      if val:
        roots.append(Path(val))
    extra = os.environ.get("COREINTNPU_RUNFILES_ROOTS", "")
    for part in extra.split(os.pathsep):
      if part:
        roots.append(Path(part))
    roots.append(Path.cwd())
    self._roots = roots

  def Rlocation(self, path: str, source_repo: str = "") -> str | None:  # noqa: N802
    del source_repo
    candidates = [path]
    if "/" in path:
      first, rest = path.split("/", 1)
      if first in {"coreintnpu_hw", "_main", "coreintnpu"}:
        candidates.append(rest)
    for root in self._roots:
      for cand in candidates:
        p = root / cand
        if p.exists():
          return str(p)
    return None

  def EnvVars(self) -> dict[str, str]:  # noqa: N802
    return {}


class _DirectoryBasedRunfiles:
  """Directory-based runfiles compatible with Bazel's CreateDirectoryBased."""

  def __init__(self, runfiles_dir: str) -> None:
    self._dir = os.path.abspath(runfiles_dir)

  def Rlocation(self, path: str, source_repo: str = "") -> str | None:  # noqa: N802
    del source_repo
    if not path:
      return None
    if os.path.isabs(path):
      return path
    return os.path.join(self._dir, path)

  def EnvVars(self) -> dict[str, str]:  # noqa: N802
    return {"RUNFILES_DIR": self._dir}


class _ManifestBasedRunfiles:
  """Manifest-based runfiles compatible with Bazel's CreateManifestBased."""

  def __init__(self, manifest_path: str) -> None:
    self._manifest_path = os.path.abspath(manifest_path)
    self._entries: dict[str, str] = {}
    with open(self._manifest_path, "r", encoding="utf-8") as f:
      for line in f:
        line = line.rstrip("\r\n")
        if not line:
          continue
        parts = line.split(" ", 1)
        if len(parts) == 2:
          self._entries[parts[0]] = parts[1]

  def Rlocation(self, path: str, source_repo: str = "") -> str | None:  # noqa: N802
    del source_repo
    if not path:
      return None
    if os.path.isabs(path):
      return path
    if path in self._entries:
      return self._entries[path]
    # Also support prefix lookup for directories inside manifest entries.
    prefix = path.rstrip("/") + "/"
    for k, v in self._entries.items():
      if k.startswith(prefix):
        rel = k[len(prefix) :]
        if v.endswith(rel):
          return v[: len(v) - len(rel)].rstrip("/")
    return None

  def EnvVars(self) -> dict[str, str]:  # noqa: N802
    return {"RUNFILES_MANIFEST_FILE": self._manifest_path}


def CreateDirectoryBased(runfiles_dir: str) -> _DirectoryBasedRunfiles:  # noqa: N802
  return _DirectoryBasedRunfiles(runfiles_dir)


def CreateManifestBased(manifest_path: str) -> _ManifestBasedRunfiles:  # noqa: N802
  return _ManifestBasedRunfiles(manifest_path)


def Create(env: dict[str, str] | None = None):  # noqa: N802
  env = env if env is not None else os.environ
  manifest = env.get("RUNFILES_MANIFEST_FILE")
  if manifest and os.path.isfile(manifest):
    return CreateManifestBased(manifest)
  rf_dir = env.get("RUNFILES_DIR")
  if rf_dir and os.path.isdir(rf_dir):
    return CreateDirectoryBased(rf_dir)
  return _CMakeRunfiles()
