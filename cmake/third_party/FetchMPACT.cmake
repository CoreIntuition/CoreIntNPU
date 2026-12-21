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

# Reusable CMake module to build or locate libcoreintnpu_simulator_mpact.so and
# coreintnpu_v2_sim_pybind.so via the private CoreIntNPU-MPACT submodule
# (zero Bazel dependency, zero target collision with IREE/LLVM's internal
# Abseil/Protobuf/RE2).

include(ExternalProject)

function(coreintnpu_fetch_mpact)
  cmake_parse_arguments(
    _ARG
    ""
    "MPACT_SIM_COMMIT;MPACT_RISCV_COMMIT;COREINTNPU_MPACT_DIR;CACHE_DIR;OUT_SO_VAR;PYBIND_SRC;OUT_PYBIND_SO_VAR"
    "MPACT_SIM_PATCHES;MPACT_RISCV_PATCHES;COREINTNPU_MPACT_PATCHES"
    ${ARGN}
  )

  if(NOT _ARG_CACHE_DIR)
    if(DEFINED COREINTNPU_DEPS_CACHE_DIR)
      set(_ARG_CACHE_DIR "${COREINTNPU_DEPS_CACHE_DIR}")
    else()
      set(_ARG_CACHE_DIR "$ENV{HOME}/.cache/coreint-cmake-deps")
    endif()
  endif()
  if(NOT _ARG_MPACT_SIM_COMMIT)
    set(_ARG_MPACT_SIM_COMMIT "de9982fbec0e116ccd4e9cd88f5dfddc7fcdebb3")
  endif()
  if(NOT _ARG_MPACT_RISCV_COMMIT)
    set(_ARG_MPACT_RISCV_COMMIT "3351913edacf2d1d0255190b00b9902a9552debe")
  endif()
  if(NOT _ARG_COREINTNPU_MPACT_DIR)
    get_filename_component(_ARG_COREINTNPU_MPACT_DIR
      "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../../third_party/coreintnpu_mpact" ABSOLUTE)
  endif()
  if(NOT EXISTS "${_ARG_COREINTNPU_MPACT_DIR}/CMakeLists.txt")
    message(FATAL_ERROR
      "[CoreIntNPU MPACT] Submodule not initialized at ${_ARG_COREINTNPU_MPACT_DIR}. "
      "Run `git submodule update --init --recursive` first.")
  endif()

  # Fingerprint the submodule revision + CMakeLists + upstream commits + patch contents
  # so each unique configuration shares one cached install prefix across checkouts.
  execute_process(
    COMMAND git -C "${_ARG_COREINTNPU_MPACT_DIR}" rev-parse HEAD
    OUTPUT_VARIABLE _mpact_head
    OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE _git_rc
    ERROR_QUIET
  )
  if(NOT _git_rc EQUAL 0 OR "${_mpact_head}" STREQUAL "")
    file(SHA256 "${_ARG_COREINTNPU_MPACT_DIR}/CMakeLists.txt" _mpact_head)
  endif()

  set(_has_pybind "0")
  if(_ARG_PYBIND_SRC)
    set(_has_pybind "1")
  endif()
  set(_has_so "0")
  if(_ARG_OUT_SO_VAR)
    set(_has_so "1")
  endif()
  set(COREINTNPU_MPACT_VLEN "128" CACHE STRING "MPACT vector register width in bits")
  if(NOT COREINTNPU_MPACT_VLEN MATCHES "^(128|256)$")
    message(FATAL_ERROR "COREINTNPU_MPACT_VLEN must be 128 or 256")
  endif()
  set(_fp_data "coreintnpu-mpact=${_mpact_head}|${_ARG_MPACT_SIM_COMMIT}|${_ARG_MPACT_RISCV_COMMIT}|${CMAKE_CXX_COMPILER}|vlen=${COREINTNPU_MPACT_VLEN}|pybind=${_has_pybind}|so=${_has_so}")
  foreach(_p IN LISTS _ARG_MPACT_SIM_PATCHES _ARG_MPACT_RISCV_PATCHES _ARG_COREINTNPU_MPACT_PATCHES)
    if(EXISTS "${_p}")
      file(SHA256 "${_p}" _ph)
      string(APPEND _fp_data "|${_ph}")
    else()
      message(FATAL_ERROR "[CoreIntNPU MPACT] Patch file not found: ${_p}")
    endif()
  endforeach()
  if(_ARG_PYBIND_SRC AND EXISTS "${_ARG_PYBIND_SRC}")
    file(SHA256 "${_ARG_PYBIND_SRC}" _pbh)
    string(APPEND _fp_data "|${_pbh}")
  endif()
  string(SHA256 _fp_hash "${_fp_data}")
  string(SUBSTRING "${_fp_hash}" 0 12 _fp_short)

  set(_mpact_prefix "${_ARG_CACHE_DIR}/mpact-${_fp_short}")
  set(_mpact_so "${_mpact_prefix}/install/lib/libcoreintnpu_simulator_mpact.so")
  set(_pybind_so "${_mpact_prefix}/install/lib/coreintnpu_v2_sim_pybind.so")

  string(REPLACE ";" "|" _sim_patches_esc "${_ARG_MPACT_SIM_PATCHES}")
  string(REPLACE ";" "|" _riscv_patches_esc "${_ARG_MPACT_RISCV_PATCHES}")
  string(REPLACE ";" "|" _coreint_patches_esc "${_ARG_COREINTNPU_MPACT_PATCHES}")

  set(_byproducts "")
  set(_extra_cmake_args "")
  if(_ARG_OUT_SO_VAR)
    list(APPEND _byproducts "${_mpact_so}")
  endif()
  if(_ARG_PYBIND_SRC)
    list(APPEND _byproducts "${_pybind_so}")
    list(APPEND _extra_cmake_args
      "-DCOREINTNPU_PYBIND_SRC=${_ARG_PYBIND_SRC}"
      "-DPython3_EXECUTABLE=${Python3_EXECUTABLE}"
    )
    if(NOT _ARG_OUT_SO_VAR)
      list(APPEND _extra_cmake_args "-DCOREINTNPU_MPACT_BUILD_SHARED=OFF")
    endif()
  endif()

  if(NOT TARGET coreintnpu_mpact_external)
    set(_cache_hit TRUE)
    if(NOT _byproducts)
      set(_cache_hit FALSE)
    endif()
    foreach(_bp IN LISTS _byproducts)
      if(NOT EXISTS "${_bp}")
        set(_cache_hit FALSE)
      endif()
    endforeach()

    if(_cache_hit)
      message(STATUS "[CoreIntNPU MPACT] Using cached install at ${_mpact_prefix}/install")
      add_custom_target(coreintnpu_mpact_external)
    else()
      # Build in a per-workspace binary dir so multiple checkouts sharing
      # COREINTNPU_DEPS_CACHE_DIR never collide on CMakeCache.txt SOURCE_DIR.
      ExternalProject_Add(coreintnpu_mpact_external
        SOURCE_DIR "${_ARG_COREINTNPU_MPACT_DIR}"
        BINARY_DIR "${CMAKE_CURRENT_BINARY_DIR}/coreintnpu_mpact_build_${_fp_short}"
        INSTALL_DIR "${_mpact_prefix}/install"
        LIST_SEPARATOR "|"
        CMAKE_GENERATOR "Ninja"
        CMAKE_ARGS
          -DCMAKE_BUILD_TYPE=Release
          -DCOREINTNPU_MPACT_VLEN=${COREINTNPU_MPACT_VLEN}
          -DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}
          -DCMAKE_CXX_COMPILER=${CMAKE_CXX_COMPILER}
          -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
          -DCOREINTNPU_DEPS_CACHE_DIR=${_ARG_CACHE_DIR}
          -DCOREINTNPU_MPACT_SIM_COMMIT=${_ARG_MPACT_SIM_COMMIT}
          -DCOREINTNPU_MPACT_RISCV_COMMIT=${_ARG_MPACT_RISCV_COMMIT}
          -DCOREINTNPU_MPACT_SIM_PATCHES=${_sim_patches_esc}
          -DCOREINTNPU_MPACT_RISCV_PATCHES=${_riscv_patches_esc}
          -DCOREINTNPU_MPACT_PATCHES=${_coreint_patches_esc}
          ${_extra_cmake_args}
        BUILD_BYPRODUCTS ${_byproducts}
        USES_TERMINAL_BUILD TRUE
      )
    endif()
  endif()

  if(_ARG_OUT_SO_VAR)
    set(${_ARG_OUT_SO_VAR} "${_mpact_so}" PARENT_SCOPE)
  endif()
  if(_ARG_OUT_PYBIND_SO_VAR)
    set(${_ARG_OUT_PYBIND_SO_VAR} "${_pybind_so}" PARENT_SCOPE)
  endif()
endfunction()
