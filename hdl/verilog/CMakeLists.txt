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

if(NOT COREINTNPU_ENABLE_VERILATOR)
  return()
endif()

add_library(sram_backdoor STATIC
  sram_backdoor.cc
  sram_backdoor.h
)
target_include_directories(sram_backdoor PUBLIC
  "${CMAKE_SOURCE_DIR}"
  "${COREINTNPU_VERILATOR_ROOT}/include/vltstd"
)
add_dependencies(sram_backdoor coreintnpu_verilator_external)

if(COREINTNPU_BUILD_TESTS)
  if(COREINTNPU_ENABLE_CHISEL)
    # Elaborate both VLEN=256 controllers even when co-verification firmware
    # is disabled. Multiple continuous drivers must fail the default CI suite.
    foreach(mode IN ITEMS ZVT_MAXCOMPUTING ZVT_PE512)
      set(test_name "hdl/verilog/rvv/zvt_ctrl_lint_${mode}")
      add_test(NAME "${test_name}"
        COMMAND "${COREINTNPU_VERILATOR_BIN}" --lint-only --top-module zvt_ctrl
          -Wno-fatal -Werror-MULTIDRIVEN -Wno-WIDTH -Wno-CASEINCOMPLETE
          -DUSE_GENERIC -DVLEN_256 -DDISPATCH3 -DZVE32F_ON -DZVT_ON "-D${mode}"
          -DZVTBF16FMM_ON -DZVTI16I32MM_ON -Iinc "-I${COREINTNPU_COMMON_CELLS_DIR}/include"
          -y common -y design/Zvt -y "${COREINTNPU_COMMON_CELLS_DIR}/src" -y "${COREINTNPU_CVFPU_DIR}/src"
          "${COREINTNPU_COMMON_CELLS_DIR}/src/cf_math_pkg.sv"
          "${COREINTNPU_CVFPU_DIR}/src/fpnew_pkg.sv" design/Zvt/zvt_ctrl.sv
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/rvv")
      set_tests_properties("${test_name}" PROPERTIES LABELS "ci;lint" TIMEOUT 60)
    endforeach()
  endif()

  coreintnpu_add_verilator_library(
    NAME sram_test_harness_verilator
    MODULE_TOP SramTestHarness
    SRCS
      "${CMAKE_CURRENT_SOURCE_DIR}/Sram.v"
      "${CMAKE_CURRENT_SOURCE_DIR}/ClockGate.sv"
      "${CMAKE_CURRENT_SOURCE_DIR}/SramTestHarness.sv"
    VOPTS
      -Wall
      -Wno-UNUSEDPARAM
  )

  add_executable(sram_test sram_test.cc)
  target_include_directories(sram_test PRIVATE "${CMAKE_SOURCE_DIR}")
  target_link_libraries(sram_test PRIVATE
    sram_test_harness_verilator
    sram_backdoor
    GTest::gtest
  )

  add_test(NAME "hdl/verilog/sram_test" COMMAND $<TARGET_FILE:sram_test>)
  set_tests_properties("hdl/verilog/sram_test" PROPERTIES
    LABELS "ci;verilator;hdl/verilog"
    TIMEOUT 60
  )
endif()
