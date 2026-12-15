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

set(COREINTNPU_VERILATOR_THREADS "1" CACHE STRING "Verilator thread count for hw_sim VME models")

set(_VME_MODEL_VOPTS
  -DUSE_GENERIC
  -DTB_SUPPORT
  -DVLEN_128
  -DZVE32F_ON
  -DZVT_ON
  -DZVTBF16FMM_ON
  -DZVTI16I32MM_ON
  -Wno-WIDTH
  -Wno-CASEINCOMPLETE
  -Wno-LATCH
  -Wno-SIDEEFFECT
  -Wno-MULTIDRIVEN
  -Wno-BLKANDNBLK
  -Wno-CASEX
  -Wno-ASCRANGE
  -Wno-WIDTHEXPAND
  -Wno-WIDTHTRUNC
  -Wno-UNSIGNED
  -Wno-WIDTHCONCAT
  -Wno-UNOPTTHREADS
  -Ihdl/verilog/rvv/design/FPnew/common_cells/inc
  --threads
  "${COREINTNPU_VERILATOR_THREADS}"
)

coreintnpu_add_verilator_library(
  NAME vme_core_mini_axi_model
  MODULE_TOP VmeCoreMiniAxi
  SRCS "${COREINTNPU_VME_CORE_MINI_AXI_SIM_DIR}/VmeCoreMiniAxi.sv"
  DEPENDS vme_core_mini_axi_sim_sv
  VOPTS ${_VME_MODEL_VOPTS}
)

coreintnpu_add_verilator_library(
  NAME vme_core_mini_highmem_axi_model
  MODULE_TOP VmeCoreMiniHighmemAxi
  SRCS "${COREINTNPU_VME_CORE_MINI_HIGHMEM_AXI_SIM_DIR}/VmeCoreMiniHighmemAxi.sv"
  DEPENDS vme_core_mini_highmem_axi_sim_sv
  VOPTS ${_VME_MODEL_VOPTS}
)

add_library(hw_primitives STATIC
  hw_primitives.cc
  hw_primitives.h
)
target_include_directories(hw_primitives PUBLIC
  "${CMAKE_SOURCE_DIR}"
  "${COREINTNPU_VERILATOR_ROOT}/include"
  "${COREINTNPU_VERILATOR_ROOT}/include/vltstd"
)
target_link_libraries(hw_primitives PUBLIC
  absl::span
  coreintnpu::verilator_runtime
)
add_dependencies(hw_primitives coreintnpu_verilator_external)

add_library(coreintnpu_simulator_vme SHARED
  core_mini_axi_simulator.cc
  core_mini_axi_wrapper.h
  coreintnpu_simulator.h
  mailbox.h
)
set_target_properties(coreintnpu_simulator_vme PROPERTIES
  OUTPUT_NAME "coreintnpu_simulator_vme"
)
target_compile_definitions(coreintnpu_simulator_vme PRIVATE
  "COREINTNPU_VERILATOR_THREADS=${COREINTNPU_VERILATOR_THREADS}"
)
target_include_directories(coreintnpu_simulator_vme PRIVATE
  "${CMAKE_SOURCE_DIR}"
)
target_link_libraries(coreintnpu_simulator_vme PRIVATE
  vme_core_mini_axi_model
  vme_core_mini_highmem_axi_model
  hw_primitives
  sram_backdoor
  coreintnpu::verilator_runtime
  absl::span
)
