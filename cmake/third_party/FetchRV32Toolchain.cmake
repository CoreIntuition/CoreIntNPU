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

# Downloads (from CoreIntuition/CoreIntNPU GitHub Releases) and caches the
# self-built CoreIntNPU V2 bare-metal RV32/RV64 GCC+LLVM toolchain.

include_guard(GLOBAL)

function(coreintnpu_fetch_rv32_toolchain)
  set(_RELEASE_REPO "CoreIntuition/CoreIntNPU")
  set(_RELEASE_TAG "toolchain-v2-2026-06-29")
  set(_ASSET_NAME "toolchain_coreintnpu_v2-2026-06-29.tar.xz")
  set(_SHA256 "16dab7f29d4db2a6927114c4a9f1c0fff8613785e07370a945662bd22e07b09b")
  set(_FALLBACK_URL "https://github.com/${_RELEASE_REPO}/releases/download/${_RELEASE_TAG}/${_ASSET_NAME}")

  set(COREINTNPU_RV32_TOOLCHAIN_ARCHIVE "" CACHE FILEPATH
      "Optional local path to pre-downloaded ${_ASSET_NAME}")

  set(_DL_DIR "${COREINTNPU_DEPS_CACHE_DIR}/downloads")
  set(_ARCHIVE "${_DL_DIR}/${_ASSET_NAME}")
  if(COREINTNPU_RV32_TOOLCHAIN_ARCHIVE AND EXISTS "${COREINTNPU_RV32_TOOLCHAIN_ARCHIVE}")
    set(_ARCHIVE "${COREINTNPU_RV32_TOOLCHAIN_ARCHIVE}")
  endif()
  set(_INSTALL_DIR "${COREINTNPU_DEPS_CACHE_DIR}/toolchain_coreintnpu_v2-2026-06-29")
  set(_STAMP "${_INSTALL_DIR}/.coreintnpu_ready")

  set(_NEED_EXTRACT TRUE)
  if(EXISTS "${_STAMP}")
    file(READ "${_STAMP}" _EXISTING_SHA)
    string(STRIP "${_EXISTING_SHA}" _EXISTING_SHA)
    if("${_EXISTING_SHA}" STREQUAL "${_SHA256}")
      set(_NEED_EXTRACT FALSE)
    endif()
  endif()

  if(_NEED_EXTRACT)
    file(MAKE_DIRECTORY "${_DL_DIR}")
    if(NOT EXISTS "${_ARCHIVE}")
      message(STATUS "[CoreIntNPU RV32 Toolchain] Downloading ${_ASSET_NAME} from ${_RELEASE_REPO}@${_RELEASE_TAG}...")
      find_program(_GH_BIN NAMES gh)
      set(_DOWNLOADED FALSE)
      if(_GH_BIN)
        execute_process(
          COMMAND "${_GH_BIN}" release download "${_RELEASE_TAG}"
            --repo "${_RELEASE_REPO}"
            --pattern "${_ASSET_NAME}"
            --dir "${_DL_DIR}"
            --clobber
          RESULT_VARIABLE _GH_RC
        )
        if(_GH_RC EQUAL 0 AND EXISTS "${_ARCHIVE}")
          set(_DOWNLOADED TRUE)
        endif()
      endif()

      if(NOT _DOWNLOADED)
        set(_DL_ARGS "")
        if(DEFINED ENV{GH_TOKEN} AND NOT "$ENV{GH_TOKEN}" STREQUAL "")
          list(APPEND _DL_ARGS HTTPHEADER "Authorization: Bearer $ENV{GH_TOKEN}")
        elseif(DEFINED ENV{GITHUB_TOKEN} AND NOT "$ENV{GITHUB_TOKEN}" STREQUAL "")
          list(APPEND _DL_ARGS HTTPHEADER "Authorization: Bearer $ENV{GITHUB_TOKEN}")
        endif()
        file(DOWNLOAD "${_FALLBACK_URL}" "${_ARCHIVE}"
          EXPECTED_HASH "SHA256=${_SHA256}"
          SHOW_PROGRESS
          ${_DL_ARGS}
          STATUS _ST
        )
        list(GET _ST 0 _CODE)
        if(NOT _CODE EQUAL 0)
          file(REMOVE "${_ARCHIVE}")
          message(FATAL_ERROR
            "[CoreIntNPU RV32 Toolchain] Download failed (${_ST}). "
            "For private GitHub Releases, authenticate `gh auth login` or set GH_TOKEN / COREINTNPU_RV32_TOOLCHAIN_ARCHIVE.")
        endif()
      endif()
    endif()

    file(SHA256 "${_ARCHIVE}" _ACTUAL_SHA)
    if(NOT "${_ACTUAL_SHA}" STREQUAL "${_SHA256}")
      if("${_ARCHIVE}" STREQUAL "${_DL_DIR}/${_ASSET_NAME}")
        file(REMOVE "${_ARCHIVE}")
      endif()
      message(FATAL_ERROR
        "[CoreIntNPU RV32 Toolchain] SHA256 mismatch for ${_ARCHIVE}: got ${_ACTUAL_SHA}, expected ${_SHA256}")
    endif()

    set(_TMP_DIR "${_INSTALL_DIR}.tmp")
    file(REMOVE_RECURSE "${_TMP_DIR}")
    file(MAKE_DIRECTORY "${_TMP_DIR}")
    message(STATUS "[CoreIntNPU RV32 Toolchain] Extracting ${_ASSET_NAME}...")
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
