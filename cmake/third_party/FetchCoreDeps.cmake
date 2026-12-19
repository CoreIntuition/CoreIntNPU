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

# Pinned C++ core dependencies for CoreIntNPU (versions match MODULE.bazel).

include(FetchContent)

function(_coreintnpu_download_dep url filename sha256 out_var)
  set(_dl_dir "${COREINTNPU_DEPS_CACHE_DIR}/downloads")
  file(MAKE_DIRECTORY "${_dl_dir}")
  set(_dest "${_dl_dir}/${filename}")
  if(NOT EXISTS "${_dest}")
    message(STATUS "[CoreIntNPU Deps] Downloading ${filename}...")
    if(sha256)
      file(DOWNLOAD "${url}" "${_dest}"
        EXPECTED_HASH "SHA256=${sha256}"
        SHOW_PROGRESS
        STATUS _st
      )
    else()
      file(DOWNLOAD "${url}" "${_dest}"
        SHOW_PROGRESS
        STATUS _st
      )
    endif()
    list(GET _st 0 _code)
    if(NOT _code EQUAL 0)
      file(REMOVE "${_dest}")
      message(FATAL_ERROR "[CoreIntNPU Deps] Failed to download ${url}: ${_st}")
    endif()
  endif()
  set(${out_var} "${_dest}" PARENT_SCOPE)
endfunction()

_coreintnpu_download_dep(
  "https://github.com/abseil/abseil-cpp/releases/download/20250814.1/abseil-cpp-20250814.1.tar.gz"
  "abseil-cpp-20250814.1.tar.gz"
  "1692f77d1739bacf3f94337188b78583cf09bab7e420d2dc6c5605a4f86785a1"
  _COREINT_ABSL_ARCHIVE
)
_coreintnpu_download_dep(
  "https://github.com/google/re2/releases/download/2024-07-02/re2-2024-07-02.tar.gz"
  "re2-2024-07-02.tar.gz"
  "eb2df807c781601c14a260a507a5bb4509be1ee626024cb45acbd57cb9d4032b"
  _COREINT_RE2_ARCHIVE
)
_coreintnpu_download_dep(
  "https://github.com/google/googletest/releases/download/v1.17.0/googletest-1.17.0.tar.gz"
  "googletest-1.17.0.tar.gz"
  "65fab701d9829d38cb77c14acdc431d2108bfdbf8979e40eb8ae567edf10b27c"
  _COREINT_GTEST_ARCHIVE
)

set(ABSL_PROPAGATE_CXX_STD ON CACHE BOOL "" FORCE)
set(ABSL_BUILD_TESTING OFF CACHE BOOL "" FORCE)
set(ABSL_ENABLE_INSTALL ON CACHE BOOL "" FORCE)
set(BUILD_TESTING OFF CACHE BOOL "" FORCE)
FetchContent_Declare(absl URL "${_COREINT_ABSL_ARCHIVE}" DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
FetchContent_MakeAvailable(absl)

set(RE2_BUILD_TESTING OFF CACHE BOOL "" FORCE)
FetchContent_Declare(re2 URL "${_COREINT_RE2_ARCHIVE}" DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
FetchContent_MakeAvailable(re2)

set(INSTALL_GTEST OFF CACHE BOOL "" FORCE)
set(BUILD_GMOCK ON CACHE BOOL "" FORCE)
FetchContent_Declare(googletest URL "${_COREINT_GTEST_ARCHIVE}" DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
FetchContent_MakeAvailable(googletest)
