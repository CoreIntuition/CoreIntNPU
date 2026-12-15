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

if(NOT COREINTNPU_ENABLE_SIMULATORS)
  return()
endif()

include(FetchMPACT)
include(FetchSpike)

# ==============================================================================
# 1. Spike Simulator + DPI + Unit Test
# ==============================================================================
coreintnpu_fetch_spike(COREINTNPU_HW_DIR "${CMAKE_SOURCE_DIR}")

add_library(spike_simulator STATIC
  spike_simulator.cc
  spike_simulator.h
)
target_include_directories(spike_simulator PUBLIC
  "${CMAKE_SOURCE_DIR}"
  "${COREINTNPU_SPIKE_INCLUDE_DIR}"
)
target_link_libraries(spike_simulator PUBLIC
  coreintnpu::spike_riscv
  coreintnpu::spike_softfloat
  coreintnpu::spike_disasm
  coreintnpu::spike_fesvr
  coreintnpu::spike_fdt
  dl
)

add_library(spike_cosim_dpi STATIC
  spike_cosim_dpi.cc
  spike_cosim_dpi.h
)
target_include_directories(spike_cosim_dpi PUBLIC
  "${CMAKE_SOURCE_DIR}"
  "${COREINTNPU_VERILATOR_ROOT}/include/vltstd"
)
target_link_libraries(spike_cosim_dpi PUBLIC spike_simulator)
if(TARGET coreintnpu_verilator_external)
  add_dependencies(spike_cosim_dpi coreintnpu_verilator_external)
endif()

# ==============================================================================
# 2. MPACT Simulator pybind11 Extension (coreintnpu_v2_sim_pybind.so)
# ==============================================================================
coreintnpu_fetch_mpact(
  MPACT_SIM_COMMIT "11dfe5a8e841358b41e012bab1fc2fe18a229728"
  MPACT_RISCV_COMMIT "3351913edacf2d1d0255190b00b9902a9552debe"
  COREINTNPU_MPACT_COMMIT "c78da7a8511dd2e1578673a548fbe6ab40558e4a"
  MPACT_SIM_PATCHES
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_sim_isa_includes.patch"
  MPACT_RISCV_PATCHES
    "${CMAKE_SOURCE_DIR}/third_party/mpact-riscv-openat.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_mepc_mask.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_mstatus_vs.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_rvv_lsu_legality.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_vector_csr.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_vstart_trap.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_widening_reduction.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_zvt_alignment.patch"
    "${CMAKE_SOURCE_DIR}/third_party/patches/mpact_riscv_vslide_unsigned_offset.patch"
  COREINTNPU_MPACT_PATCHES
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0001-configure-mie-mask.patch"  # coreintnpu-rebrand: keep-upstream
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0003-Hardwire-mtvec-direct-mode.patch"  # coreintnpu-rebrand: keep-upstream
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0004-Fix-mpact-riscv-includes.patch"  # coreintnpu-rebrand: keep-upstream
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0006-Fix-svdpi-includes.patch"  # coreintnpu-rebrand: keep-upstream
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0007-Add-matrix-tile-DPI-accessors.patch"  # coreintnpu-rebrand: keep-upstream
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0008-CoralNPU-M4-alignment.patch"  # coreintnpu-rebrand: keep-upstream
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0009-Validate-rvv-lsu-legality.patch"  # coreintnpu-rebrand: keep-upstream
    "${CMAKE_SOURCE_DIR}/third_party/coralnpu_mpact/0010-Add-memory-transaction-DPI-accessors.patch"  # coreintnpu-rebrand: keep-upstream
  PYBIND_SRC "${CMAKE_CURRENT_SOURCE_DIR}/coreintnpu_v2_sim_pybind.cc"
  OUT_PYBIND_SO_VAR _BUILT_PYBIND_SO
)

set(_STAGED_PYBIND_SO "${CMAKE_CURRENT_BINARY_DIR}/coreintnpu_v2_sim_pybind.so")
add_custom_command(
  OUTPUT "${_STAGED_PYBIND_SO}"
  COMMAND ${CMAKE_COMMAND} -E copy "${_BUILT_PYBIND_SO}" "${_STAGED_PYBIND_SO}"
  DEPENDS coreintnpu_mpact_external "${_BUILT_PYBIND_SO}"
  COMMENT "Staging coreintnpu_v2_sim_pybind.so"
)
add_custom_target(coreintnpu_v2_sim_pybind ALL DEPENDS "${_STAGED_PYBIND_SO}")
set(COREINTNPU_V2_SIM_PYBIND_DIR "${CMAKE_CURRENT_BINARY_DIR}" CACHE INTERNAL "")

# ==============================================================================
# 3. Simulator Unit Tests (RVV test ELFs + coreintnpu_v2_sim_test + spike_simulator_test)
# ==============================================================================
if(COREINTNPU_BUILD_TESTS)
  # Expand template_add_int8_m1.cc for rvv_add_int8_m1.elf
  set(_RVV_ADD_CC "${CMAKE_BINARY_DIR}/tests/cocotb/rvv/arithmetics/template_add_int8_m1.cc")
  file(READ "${CMAKE_SOURCE_DIR}/tests/cocotb/rvv/arithmetics/rvv_arithmetic_template.cc" _TPL)
  string(REPLACE "{SCALAR_TYPE}" "int8_t" _TPL "${_TPL}")
  string(REPLACE "{SCALAR_TYPE_V2}" "int8_t" _TPL "${_TPL}")
  string(REPLACE "{VEC_TYPE}" "vint8m1_t" _TPL "${_TPL}")
  string(REPLACE "{VEC_TYPE_V2}" "vint8m1_t" _TPL "${_TPL}")
  string(REPLACE "{OP_SUFFIX}" "i8m1" _TPL "${_TPL}")
  string(REPLACE "{OP_SUFFIX_V2}" "i8m1" _TPL "${_TPL}")
  string(REPLACE "{DTYPE}" "int8" _TPL "${_TPL}")
  string(REPLACE "{IN_DATA_SIZE}" "16" _TPL "${_TPL}")
  string(REPLACE "{OUT_DATA_SIZE}" "16" _TPL "${_TPL}")
  string(REPLACE "{MATH_OP}" "add" _TPL "${_TPL}")
  string(REPLACE "{NUM_OPERANDS}" "16" _TPL "${_TPL}")
  string(REPLACE "{SEW}" "8" _TPL "${_TPL}")
  string(REPLACE "{SIGN}" "i" _TPL "${_TPL}")
  string(REPLACE "{EXTRA_ARGS}" "" _TPL "${_TPL}")
  string(REPLACE "{DEFINES}" "" _TPL "${_TPL}")
  file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/tests/cocotb/rvv/arithmetics")
  file(WRITE "${_RVV_ADD_CC}" "${_TPL}")

  coreintnpu_add_firmware_binary(
    NAME rvv_add_int8_m1
    SRCS "${_RVV_ADD_CC}"
    OUT_DIR "${CMAKE_BINARY_DIR}/tests/cocotb/rvv/arithmetics"
  )

  coreintnpu_add_firmware_binary(
    NAME vrgather_test
    SRCS "${CMAKE_SOURCE_DIR}/tests/cocotb/rvv/vrgather_test.cc"
    OUT_DIR "${CMAKE_BINARY_DIR}/tests/cocotb/rvv"
  )

  add_executable(spike_simulator_test spike_simulator_test.cc)
  target_include_directories(spike_simulator_test PRIVATE
    "${CMAKE_SOURCE_DIR}"
    "${CMAKE_SOURCE_DIR}/cmake/cpp_shims"
  )
  target_link_libraries(spike_simulator_test PRIVATE
    spike_cosim_dpi
    spike_simulator
    GTest::gtest_main
  )
  add_dependencies(spike_simulator_test rvv_add_int8_m1_fw)

  add_test(
    NAME "sw/coreintnpu_sim/spike_simulator_test"
    COMMAND $<TARGET_FILE:spike_simulator_test>
  )
  set_tests_properties("sw/coreintnpu_sim/spike_simulator_test" PROPERTIES
    LABELS "ci;sim;spike;sw/coreintnpu_sim"
    ENVIRONMENT "COREINTNPU_RUNFILES_ROOTS=${CMAKE_BINARY_DIR}:${CMAKE_SOURCE_DIR};TEST_SRCDIR=${CMAKE_BINARY_DIR}"
    TIMEOUT 120
  )

  add_test(
    NAME "sw/coreintnpu_sim/coreintnpu_v2_sim_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/coreintnpu_v2_sim_test.py"
  )
  set_tests_properties("sw/coreintnpu_sim/coreintnpu_v2_sim_test" PROPERTIES
    LABELS "ci;sim;mpact;sw/coreintnpu_sim"
    ENVIRONMENT
      "PYTHONPATH=${CMAKE_CURRENT_BINARY_DIR}:${CMAKE_CURRENT_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims:${CMAKE_SOURCE_DIR};COREINTNPU_RUNFILES_ROOTS=${CMAKE_BINARY_DIR}:${CMAKE_SOURCE_DIR}"
    TIMEOUT 180
  )
endif()
