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

# Downloads and caches the pinned CoreIntNPU V2 bare-metal RV32 GCC toolchain.

include_guard(GLOBAL)

function(coreintnpu_fetch_rv32_toolchain)
  set(_URL "https://storage.googleapis.com/shodan-public-artifacts/toolchain_coralnpu_v2-2026-06-29.tar.xz")  # coreintnpu-rebrand: keep-upstream
  set(_SHA256 "de06690c2da5cd783d76b2998208bd4db4dcdc22dec146c7b0a5ee1af40d3db7")

  set(_DL_DIR "${COREINTNPU_DEPS_CACHE_DIR}/downloads")
  set(_ARCHIVE "${_DL_DIR}/toolchain_coralnpu_v2-2026-06-29.tar.xz")  # coreintnpu-rebrand: keep-upstream
  set(_INSTALL_DIR "${COREINTNPU_DEPS_CACHE_DIR}/toolchain_coralnpu_v2-2026-06-29")  # coreintnpu-rebrand: keep-upstream
  set(_STAMP "${_INSTALL_DIR}/.coreintnpu_ready")

  if(NOT EXISTS "${_STAMP}")
    file(MAKE_DIRECTORY "${_DL_DIR}")
    if(NOT EXISTS "${_ARCHIVE}")
      message(STATUS "[CoreIntNPU RV32 Toolchain] Downloading toolchain_coreintnpu_v2-2026-06-29.tar.xz...")
      file(DOWNLOAD "${_URL}" "${_ARCHIVE}"
        EXPECTED_HASH "SHA256=${_SHA256}"
        SHOW_PROGRESS
        STATUS _ST
      )
      list(GET _ST 0 _CODE)
      if(NOT _CODE EQUAL 0)
        file(REMOVE "${_ARCHIVE}")
        message(FATAL_ERROR "[CoreIntNPU RV32 Toolchain] Download failed: ${_ST}")
      endif()
    endif()

    set(_TMP_DIR "${_INSTALL_DIR}.tmp")
    file(REMOVE_RECURSE "${_TMP_DIR}")
    file(MAKE_DIRECTORY "${_TMP_DIR}")
    message(STATUS "[CoreIntNPU RV32 Toolchain] Extracting toolchain_coreintnpu_v2...")
    execute_process(
      COMMAND tar -xJf "${_ARCHIVE}" --strip-components=1 -C "${_TMP_DIR}"
      RESULT_VARIABLE _TAR_RC
    )
    if(NOT _TAR_RC EQUAL 0)
      file(REMOVE_RECURSE "${_TMP_DIR}")
      message(FATAL_ERROR "[CoreIntNPU RV32 Toolchain] tar extraction failed (${_TAR_RC})")
    endif()
    file(WRITE "${_TMP_DIR}/.coreintnpu_ready" "${_SHA256}\n")
    file(REMOVE_RECURSE "${_INSTALL_DIR}")
    file(RENAME "${_TMP_DIR}" "${_INSTALL_DIR}")
  endif()

  if(EXISTS "${_INSTALL_DIR}/bin/riscv64-unknown-elf-gcc")
    set(_PREFIX "riscv64-unknown-elf")
  else()
    set(_PREFIX "riscv32-unknown-elf")
  endif()

  set(COREINTNPU_RV32_TOOLCHAIN_DIR "${_INSTALL_DIR}" CACHE PATH "RV32 bare-metal toolchain root" FORCE)
  set(COREINTNPU_RV32_PREFIX "${_PREFIX}" CACHE STRING "RV32 toolchain triple prefix" FORCE)
  set(COREINTNPU_RV32_GCC "${_INSTALL_DIR}/bin/${_PREFIX}-gcc" CACHE FILEPATH "RV32 GCC" FORCE)
  set(COREINTNPU_RV32_GXX "${_INSTALL_DIR}/bin/${_PREFIX}-g++" CACHE FILEPATH "RV32 G++" FORCE)
  set(COREINTNPU_RV32_AR "${_INSTALL_DIR}/bin/${_PREFIX}-ar" CACHE FILEPATH "RV32 AR" FORCE)
  set(COREINTNPU_RV32_OBJCOPY "${_INSTALL_DIR}/bin/${_PREFIX}-objcopy" CACHE FILEPATH "RV32 OBJCOPY" FORCE)
endfunction()
