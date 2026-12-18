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

# Builds pinned Verilator v5.052 from source into a shared cache prefix (never
# relies on older host /usr/bin/verilator) and exposes:
#   - COREINTNPU_VERILATOR_BIN / COREINTNPU_VERILATOR_ROOT
#   - coreintnpu::verilator_lib     (with SystemC + FST + -latomic -llz4 -lz)
#   - coreintnpu::verilator_runtime (C++20 without SystemC + -latomic -llz4 -lz)

include(ExternalProject)
include(ProcessorCount)
include("${CMAKE_CURRENT_LIST_DIR}/FetchSystemC.cmake")

function(coreintnpu_fetch_verilator)
  cmake_parse_arguments(_ARG "" "COREINTNPU_HW_DIR;CACHE_DIR;OUT_PREFIX_VAR" "" ${ARGN})

  if(NOT _ARG_COREINTNPU_HW_DIR)
    get_filename_component(_ARG_COREINTNPU_HW_DIR "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../.." ABSOLUTE)
  endif()
  if(NOT _ARG_CACHE_DIR)
    if(DEFINED COREINTNPU_DEPS_CACHE_DIR)
      set(_ARG_CACHE_DIR "${COREINTNPU_DEPS_CACHE_DIR}")
    else()
      set(_ARG_CACHE_DIR "$ENV{HOME}/.cache/coreint-cmake-deps")
    endif()
  endif()

  coreintnpu_fetch_systemc(CACHE_DIR "${_ARG_CACHE_DIR}")

  set(_VLT_VER "5.052")
  set(_VLT_SHA256 "8c8d2e11e6ad32f641dd250742a94195ddecb912e2e2dabe2f42ddbbb99c1092")
  set(_VLT_URL "https://github.com/verilator/verilator/archive/refs/tags/v${_VLT_VER}.tar.gz")
  set(_VLT_PATCH "${_ARG_COREINTNPU_HW_DIR}/third_party/verilator/0001-Remove-autodetect-of-VERILATOR_ROOT.patch")

  file(SHA256 "${_VLT_PATCH}" _patch_hash)
  string(SHA256 _fp_hash "${_VLT_VER}|${CMAKE_CXX_COMPILER}|${_patch_hash}")
  string(SUBSTRING "${_fp_hash}" 0 8 _fp_short)

  set(_PREFIX "${_ARG_CACHE_DIR}/verilator-${_VLT_VER}-${_fp_short}")
  set(_INSTALL_DIR "${_PREFIX}/install")
  set(_VLT_ROOT "${_INSTALL_DIR}/share/verilator")
  set(_VLT_BIN "${_INSTALL_DIR}/bin/verilator_bin")
  set(_VLT_WRAPPER "${_INSTALL_DIR}/bin/verilator")
  set(_VLT_INC "${_VLT_ROOT}/include")
  set(_VLT_LIB_SC "${_INSTALL_DIR}/lib/libcoreintnpu_verilator_lib.a")
  set(_VLT_LIB_RT "${_INSTALL_DIR}/lib/libcoreintnpu_verilator_runtime.a")
  file(MAKE_DIRECTORY "${_VLT_INC}/vltstd" "${_INSTALL_DIR}/lib")

  ProcessorCount(_NPROC)
  if(_NPROC EQUAL 0)
    set(_NPROC 4)
  endif()

  find_package(Python3 COMPONENTS Interpreter REQUIRED)
  set(_PATCH_SCRIPT "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/patch_and_prepare.py")

  # Script invoked at install step to build the two static runtime libraries
  # matching third_party/verilator/verilator.BUILD.bazel (verilator_lib with
  # SystemC and verilator_runtime without SystemC).
  set(_BUILD_RT_SCRIPT "${_PREFIX}/build_verilator_libs.sh")
  file(MAKE_DIRECTORY "${_PREFIX}")
  file(WRITE "${_BUILD_RT_SCRIPT}"
"#!/usr/bin/env bash
set -euo pipefail
INC='${_VLT_INC}'
SC_INC='${COREINTNPU_SYSTEMC_INCLUDE_DIR}'
OUT_LIB='${_INSTALL_DIR}/lib'
OBJ_DIR='${_PREFIX}/rt_objs'
CXX='${CMAKE_CXX_COMPILER}'
mkdir -p \"\${OBJ_DIR}/sc\" \"\${OBJ_DIR}/rt\" \"\${OUT_LIB}\"

# 1. verilator_lib (with SystemC, C++17, FST + VCD + VPI)
SC_SRCS=(
  verilated.cpp
  verilated_fst_c.cpp
  verilated_fst_sc.cpp
  verilated_threads.cpp
  verilated_vcd_c.cpp
  verilated_vcd_sc.cpp
  verilated_vpi.cpp
)
SC_OBJS=()
for s in \"\${SC_SRCS[@]}\"; do
  o=\"\${OBJ_DIR}/sc/\${s}.o\"
  SC_OBJS+=(\"\${o}\")
  \"\${CXX}\" -O3 -fPIC -std=c++17 -ffp-contract=off -DVM_SC -w \
    -I\"\${INC}\" -I\"\${INC}/vltstd\" -I\"\${SC_INC}\" \
    -c \"\${INC}/\${s}\" -o \"\${o}\" &
done
wait
rm -f \"\${OUT_LIB}/libcoreintnpu_verilator_lib.a\"
ar rcs \"\${OUT_LIB}/libcoreintnpu_verilator_lib.a\" \"\${SC_OBJS[@]}\"

# 2. verilator_runtime (without SystemC, C++20, DPI + VPI + FST + timing)
RT_SRCS=(
  verilated.cpp
  verilated_dpi.cpp
  verilated_fst_c.cpp
  verilated_random.cpp
  verilated_threads.cpp
  verilated_timing.cpp
  verilated_vpi.cpp
)
RT_OBJS=()
for s in \"\${RT_SRCS[@]}\"; do
  o=\"\${OBJ_DIR}/rt/\${s}.o\"
  RT_OBJS+=(\"\${o}\")
  \"\${CXX}\" -O3 -fPIC -std=c++20 -ffp-contract=off -faligned-new -w \
    -DVL_TIME_CONTEXT -DVM_TIMING=1 -DVM_VPI=1 -DVM_COVERAGE=0 -DVM_SC=0 -DVM_TRACE=0 \
    -I\"\${INC}\" -I\"\${INC}/vltstd\" \
    -c \"\${INC}/\${s}\" -o \"\${o}\" &
done
wait
rm -f \"\${OUT_LIB}/libcoreintnpu_verilator_runtime.a\"
ar rcs \"\${OUT_LIB}/libcoreintnpu_verilator_runtime.a\" \"\${RT_OBJS[@]}\"
")
  file(CHMOD "${_BUILD_RT_SCRIPT}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

  if(NOT TARGET coreintnpu_verilator_external)
    if(EXISTS "${_VLT_BIN}" AND EXISTS "${_VLT_WRAPPER}" AND EXISTS "${_VLT_LIB_SC}" AND EXISTS "${_VLT_LIB_RT}" AND EXISTS "${_VLT_INC}/verilated.h")
      message(STATUS "[CoreIntNPU Verilator] Using cached install at ${_INSTALL_DIR}")
      add_custom_target(coreintnpu_verilator_external DEPENDS coreintnpu_systemc_external)
    else()
      set(_DL_DIR "${_ARG_CACHE_DIR}/downloads")
      file(MAKE_DIRECTORY "${_DL_DIR}")
      set(_ARCHIVE "${_DL_DIR}/verilator-${_VLT_VER}.tar.gz")
      if(NOT EXISTS "${_ARCHIVE}")
        message(STATUS "[CoreIntNPU Verilator] Downloading verilator-${_VLT_VER}.tar.gz...")
        file(DOWNLOAD "${_VLT_URL}" "${_ARCHIVE}"
          EXPECTED_HASH "SHA256=${_VLT_SHA256}"
          SHOW_PROGRESS
          STATUS _st
        )
        list(GET _st 0 _code)
        if(NOT _code EQUAL 0)
          file(REMOVE "${_ARCHIVE}")
          message(FATAL_ERROR "[CoreIntNPU Verilator] Failed to download Verilator: ${_st}")
        endif()
      endif()

      ExternalProject_Add(coreintnpu_verilator_external
        DEPENDS coreintnpu_systemc_external
        PREFIX "${_PREFIX}"
        URL "${_ARCHIVE}"
        URL_HASH "SHA256=${_VLT_SHA256}"
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
        SOURCE_DIR "${_PREFIX}/source"
        STAMP_DIR "${_PREFIX}/stamp"
        BUILD_IN_SOURCE TRUE
        INSTALL_DIR "${_INSTALL_DIR}"
        PATCH_COMMAND
          "${Python3_EXECUTABLE}" "${_PATCH_SCRIPT}"
            --src-dir "<SOURCE_DIR>"
            --patches "${_VLT_PATCH}"
        CONFIGURE_COMMAND
          sh -c "autoconf && CC='${CMAKE_C_COMPILER}' CXX='${CMAKE_CXX_COMPILER}' ./configure --prefix='${_INSTALL_DIR}'"
        BUILD_COMMAND
          make -j${_NPROC} verilator_exe
        INSTALL_COMMAND
          sh -c "make installbin installdata && '${_BUILD_RT_SCRIPT}'"
        BUILD_BYPRODUCTS
          "${_VLT_BIN}"
          "${_VLT_WRAPPER}"
          "${_VLT_LIB_SC}"
          "${_VLT_LIB_RT}"
        USES_TERMINAL_BUILD TRUE
      )
    endif()
  endif()

  if(NOT TARGET coreintnpu::verilator_lib)
    add_library(coreintnpu::verilator_lib STATIC IMPORTED GLOBAL)
    set_target_properties(coreintnpu::verilator_lib PROPERTIES
      IMPORTED_LOCATION "${_VLT_LIB_SC}"
      INTERFACE_INCLUDE_DIRECTORIES "${_VLT_INC};${_VLT_INC}/vltstd"
      INTERFACE_COMPILE_DEFINITIONS "VM_SC"
      INTERFACE_LINK_LIBRARIES "coreintnpu::systemc;z;lz4;atomic;pthread;dl"
    )
    add_dependencies(coreintnpu::verilator_lib coreintnpu_verilator_external)
  endif()

  if(NOT TARGET coreintnpu::verilator_runtime)
    add_library(coreintnpu::verilator_runtime STATIC IMPORTED GLOBAL)
    set_target_properties(coreintnpu::verilator_runtime PROPERTIES
      IMPORTED_LOCATION "${_VLT_LIB_RT}"
      INTERFACE_INCLUDE_DIRECTORIES "${_VLT_INC};${_VLT_INC}/vltstd"
      INTERFACE_LINK_LIBRARIES "z;lz4;atomic;pthread;dl"
    )
    add_dependencies(coreintnpu::verilator_runtime coreintnpu_verilator_external)
  endif()

  set(COREINTNPU_VERILATOR_BIN "${_VLT_BIN}" CACHE FILEPATH "Pinned Verilator v5.052 binary" FORCE)
  set(COREINTNPU_VERILATOR_WRAPPER "${_VLT_WRAPPER}" CACHE FILEPATH "Pinned Verilator v5.052 wrapper" FORCE)
  set(COREINTNPU_VERILATOR_ROOT "${_VLT_ROOT}" CACHE PATH "Pinned Verilator v5.052 root" FORCE)
  if(_ARG_OUT_PREFIX_VAR)
    set(${_ARG_OUT_PREFIX_VAR} "${_INSTALL_DIR}" PARENT_SCOPE)
  endif()
endfunction()
