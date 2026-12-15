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

if(COREINTNPU_BUILD_TESTS)
  # Pure-Python unit test for coreintnpu_dv testbench utilities (runs without Verilator/Cocotb).
  add_test(
    NAME "tests/cocotb/coreintnpu_dv/tb_unit_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tb_unit_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("tests/cocotb/coreintnpu_dv/tb_unit_test" PROPERTIES
    LABELS "ci;python;cocotb_dv"
    ENVIRONMENT "PYTHONPATH=${CMAKE_CURRENT_SOURCE_DIR}:${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims"
    TIMEOUT 120
  )
endif()

if(NOT COREINTNPU_ENABLE_COCOTB OR NOT COREINTNPU_ENABLE_CHISEL OR NOT COREINTNPU_ENABLE_VERILATOR)
  return()
endif()

# Firmware program exercised by coreintnpu_dv tests
coreintnpu_add_firmware_binary(
  NAME vwmul
  SRCS "${CMAKE_CURRENT_SOURCE_DIR}/programs/vwmul.cc"
  OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}"
)

# Verification core Verilator+Cocotb VPI model (mirroring tests/cocotb/coreintnpu_dv/BUILD)
set(_DV_VERILATOR_OPTS
  "-Wno-WIDTH"
  "-Wno-CASEINCOMPLETE"
  "-Wno-LATCH"
  "-Wno-SIDEEFFECT"
  "-Wno-MULTIDRIVEN"
  "-Wno-SPLITVAR"
  "-Wno-BLKANDNBLK"
  "-Wno-CASEX"
  "-Wno-ASCRANGE"
  "-Wno-WIDTHEXPAND"
  "-Wno-WIDTHTRUNC"
  "-Wno-UNSIGNED"
  "-Wno-PINMISSING"
  "-DUSE_GENERIC="
  "-DTB_SUPPORT"
  "-DZVE32F_ON"
  "-DVLEN_128"
  "-DZVT_ON"
  "-DZVTBF16FMM_ON"
)

coreintnpu_add_cocotb_verilator_model(
  NAME vme_core_mini_verification_axi_cocotb_model
  HDL_TOPLEVEL VmeCoreMiniVerificationAxi
  VERILOG_SRCS "${COREINTNPU_VME_CORE_MINI_VERIFICATION_AXI_SIM_DIR}/VmeCoreMiniVerificationAxi.sv"
  VLT_TPL "${CMAKE_CURRENT_SOURCE_DIR}/rvvi.vlt.tpl"
  VOPTS ${_DV_VERILATOR_OPTS}
  DEPENDS vme_core_mini_verification_axi_sim_sv
)

coreintnpu_add_cocotb_test(
  NAME "tests/cocotb/coreintnpu_dv/smoke_test"
  MODEL vme_core_mini_verification_axi_cocotb_model
  TEST_MODULE smoke_test
  TESTCASE smoke_vwmul
  SEED 42
  LABELS "cocotb_dv"
  TIMEOUT 300
)

coreintnpu_add_cocotb_test(
  NAME "tests/cocotb/coreintnpu_dv/axi_agent_test"
  MODEL vme_core_mini_verification_axi_cocotb_model
  TEST_MODULE axi_agent_test
  TESTCASE axi_write_read_back
  SEED 42
  LABELS "cocotb_dv"
  TIMEOUT 300
)

if(COREINTNPU_ENABLE_SIMULATORS)
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/coreintnpu_dv/cosim_test"
    MODEL vme_core_mini_verification_axi_cocotb_model
    TEST_MODULE cosim_test
    SEED 42
    PYTHONPATH
      "${COREINTNPU_V2_SIM_PYBIND_DIR}"
      "${CMAKE_SOURCE_DIR}/sw/coreintnpu_sim"
    LABELS "cocotb_dv;sim;mpact"
    TIMEOUT 300
  )
endif()
