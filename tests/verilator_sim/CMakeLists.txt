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

if(NOT COREINTNPU_ENABLE_VERILATOR OR NOT COREINTNPU_ENABLE_CHISEL)
  return()
endif()

coreintnpu_add_firmware_binary(
  NAME htif_semihosting_test
  SRCS coreintnpu/htif_semihosting_test.cc
  ITCM_KB 1024
  DTCM_KB 1024
  SEMIHOSTING
)

add_library(verilator_sim_elf STATIC
  elf.cc
  elf.h
)
target_include_directories(verilator_sim_elf PUBLIC "${CMAKE_SOURCE_DIR}")

set(_CORE_MINI_AXI_VOPTS
  -DUSE_GENERIC
  -Wno-ASCRANGE
  -Wno-WIDTHEXPAND
  -Wno-WIDTHTRUNC
  -Wno-UNSIGNED
  -Wno-BLKANDNBLK
  -Wno-BLKSEQ
  --pins-bv
  2
)

coreintnpu_add_verilator_library(
  NAME core_mini_axi_cc_library
  MODULE_TOP CoreMiniAxi
  SYSTEMC
  TRACE
  SRCS "${COREINTNPU_CORE_MINI_AXI_SIM_DIR}/CoreMiniAxi.sv"
  DEPENDS core_mini_axi_sim_sv
  VOPTS ${_CORE_MINI_AXI_VOPTS}
)

add_library(core_mini_axi_tb STATIC
  coreintnpu/core_mini_axi_tb.cc
  coreintnpu/core_mini_axi_tb.h
)
target_compile_definitions(core_mini_axi_tb PUBLIC
  "VERILATOR_MODEL=VCoreMiniAxi"
)
target_include_directories(core_mini_axi_tb PUBLIC
  "${CMAKE_SOURCE_DIR}"
  "${COREINTNPU_CORE_MINI_AXI_SIM_INC_ROOT}"
  "${COREINTNPU_LIBSYSTEMCTLM_SOC_DIR}"
  "${COREINTNPU_LIBSYSTEMCTLM_SOC_DIR}/tests"
)
target_link_libraries(core_mini_axi_tb PUBLIC
  core_mini_axi_cc_library
  verilator_sim_elf
  sram_backdoor
  systemc_xbar
  instruction_trace
  coreintnpu::systemc
  absl::log
  absl::check
  absl::log_initialize
  absl::status
  absl::synchronization
)

add_executable(core_mini_axi_sim
  coreintnpu/core_mini_axi_sim.cc
)
target_include_directories(core_mini_axi_sim PRIVATE "${CMAKE_SOURCE_DIR}")
target_link_libraries(core_mini_axi_sim PRIVATE
  core_mini_axi_tb
  absl::flags
  absl::flags_parse
  absl::flags_usage
  absl::log
  absl::check
)

if(COREINTNPU_BUILD_TESTS)
  add_executable(core_mini_axi_non_incr_tests
    coreintnpu/core_mini_axi_non_incr_tests.cc
  )
  target_include_directories(core_mini_axi_non_incr_tests PRIVATE "${CMAKE_SOURCE_DIR}")
  target_link_libraries(core_mini_axi_non_incr_tests PRIVATE
    core_mini_axi_tb
    absl::flags_parse
    absl::log_initialize
  )
  add_test(
    NAME "tests/verilator_sim/core_mini_axi_non_incr_tests"
    COMMAND $<TARGET_FILE:core_mini_axi_non_incr_tests>
  )
  set_tests_properties("tests/verilator_sim/core_mini_axi_non_incr_tests" PROPERTIES
    LABELS "ci;verilator;tests/verilator_sim"
    TIMEOUT 120
  )

  add_executable(backdoor_load_test
    coreintnpu/backdoor_load_test.cc
  )
  target_include_directories(backdoor_load_test PRIVATE "${CMAKE_SOURCE_DIR}")
  target_link_libraries(backdoor_load_test PRIVATE
    core_mini_axi_tb
    absl::flags_parse
    absl::log_initialize
  )
  # backdoor_load_test.cc and core_mini_axi_tb.cc both include Xilinx
  # libsystemctlm-soc's non-inline tests/test-modules/utils.h inside
  # namespace internal.
  target_link_options(backdoor_load_test PRIVATE -Wl,--allow-multiple-definition)
  add_test(
    NAME "tests/verilator_sim/backdoor_load_test"
    COMMAND $<TARGET_FILE:backdoor_load_test>
  )
  set_tests_properties("tests/verilator_sim/backdoor_load_test" PROPERTIES
    LABELS "ci;verilator;tests/verilator_sim"
    TIMEOUT 120
  )
endif()
