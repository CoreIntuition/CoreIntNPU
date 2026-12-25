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

# PR CI Cocotb DV suite (always enabled; default build includes its verification model)
add_subdirectory(coreintnpu_dv)

if(NOT COREINTNPU_ENABLE_COCOTB OR NOT COREINTNPU_ENABLE_CHISEL OR NOT COREINTNPU_ENABLE_VERILATOR)
  return()
endif()

# ==============================================================================
# Nightly Cocotb Verilator Models (EXCLUDE_FROM_ALL so PR CI build stays fast)
# Build on demand with: cmake --build <dir> --target coreintnpu_nightly_cocotb_deps
# ==============================================================================
set(_COCOTB_COMMON_VERILATOR_OPTS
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
)

set(_VME_VERILATOR_OPTS
  ${_COCOTB_COMMON_VERILATOR_OPTS}
  "-DTB_SUPPORT"
  "-DZVE32F_ON"
  "-DVLEN_128"
  "-DZVT_ON"
  "-DZVTBF16FMM_ON"
)

coreintnpu_add_cocotb_verilator_model(
  NAME core_mini_axi_cocotb_model
  HDL_TOPLEVEL CoreMiniAxi
  VERILOG_SRCS "${COREINTNPU_CORE_MINI_AXI_SIM_DIR}/CoreMiniAxi.sv"
  VLT_TPL "${CMAKE_SOURCE_DIR}/rules/default.vlt.tpl"
  VOPTS ${_COCOTB_COMMON_VERILATOR_OPTS}
  DEPENDS core_mini_axi_sim_sv
  EXCLUDE_FROM_ALL
)

coreintnpu_add_cocotb_verilator_model(
  NAME vme_core_mini_axi_cocotb_model
  HDL_TOPLEVEL VmeCoreMiniAxi
  VERILOG_SRCS "${COREINTNPU_VME_CORE_MINI_AXI_SIM_DIR}/VmeCoreMiniAxi.sv"
  VLT_TPL "${CMAKE_SOURCE_DIR}/rules/default.vlt.tpl"
  VOPTS ${_VME_VERILATOR_OPTS}
  DEPENDS vme_core_mini_axi_sim_sv
  EXCLUDE_FROM_ALL
)

coreintnpu_add_cocotb_verilator_model(
  NAME vme_pe256_cocotb_model
  HDL_TOPLEVEL VmeCoreMiniAxi
  VERILOG_SRCS "${COREINTNPU_VME_PE256_DIR}/VmeCoreMiniAxi.sv"
  VLT_TPL "${CMAKE_SOURCE_DIR}/rules/default.vlt.tpl"
  VOPTS ${_COCOTB_COMMON_VERILATOR_OPTS} -DTB_SUPPORT -DZVE32F_ON
        -DVLEN_256 -DZVT_ON -DZVT_MAXCOMPUTING -DZVTBF16FMM_ON -DZVTI16I32MM_ON
        -Wno-WIDTHCONCAT
  DEPENDS vme_pe256_sim_sv
  EXCLUDE_FROM_ALL
)

coreintnpu_add_cocotb_verilator_model(
  NAME vme_pe512_cocotb_model
  HDL_TOPLEVEL VmeCoreMiniAxi
  VERILOG_SRCS "${COREINTNPU_VME_PE256_DIR}/VmeCoreMiniAxi.sv"
  VLT_TPL "${CMAKE_SOURCE_DIR}/rules/default.vlt.tpl"
  VOPTS ${_COCOTB_COMMON_VERILATOR_OPTS} -DTB_SUPPORT -DZVE32F_ON
        -DVLEN_256 -DZVT_ON -DZVT_PE512 -DZVTBF16FMM_ON -DZVTI16I32MM_ON
        -Wno-WIDTHCONCAT
  DEPENDS vme_pe256_sim_sv
  EXCLUDE_FROM_ALL
)

coreintnpu_add_chisel_verilog(
  NAME dma_core_sim_sv
  EMIT_CLASS dma.DmaCoreEmitter
  OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/dma"
  OUTPUTS DmaCore.sv
)

coreintnpu_add_cocotb_verilator_model(
  NAME dma_core_cocotb_model
  HDL_TOPLEVEL DmaCore
  VERILOG_SRCS "${CMAKE_CURRENT_BINARY_DIR}/dma/DmaCore.sv"
  VOPTS ${_COCOTB_COMMON_VERILATOR_OPTS}
  DEPENDS dma_core_sim_sv
  EXCLUDE_FROM_ALL
)

coreintnpu_add_chisel_verilog(
  NAME dma_core_256_sim_sv
  EMIT_CLASS dma.DmaCore256Emitter
  OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/dma256"
  OUTPUTS DmaCore.sv
)

coreintnpu_add_cocotb_verilator_model(
  NAME dma_core_256_cocotb_model
  HDL_TOPLEVEL DmaCore
  VERILOG_SRCS "${CMAKE_CURRENT_BINARY_DIR}/dma256/DmaCore.sv"
  VOPTS ${_COCOTB_COMMON_VERILATOR_OPTS}
  DEPENDS dma_core_256_sim_sv
  EXCLUDE_FROM_ALL
)

coreintnpu_add_chisel_verilog(
  NAME transpose_buffer_sim_sv
  EMIT_CLASS dma.TransposeBufferEmitter
  OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/transpose_buffer"
  OUTPUTS TransposeBuffer.sv
)

coreintnpu_add_cocotb_verilator_model(
  NAME transpose_buffer_cocotb_model
  HDL_TOPLEVEL TransposeBuffer
  VERILOG_SRCS "${CMAKE_CURRENT_BINARY_DIR}/transpose_buffer/TransposeBuffer.sv"
  VOPTS ${_COCOTB_COMMON_VERILATOR_OPTS}
  DEPENDS transpose_buffer_sim_sv
  EXCLUDE_FROM_ALL
)

coreintnpu_add_chisel_verilog(
  NAME transpose_buffer_256_sim_sv
  EMIT_CLASS dma.TransposeBuffer256Emitter
  OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/transpose_buffer_256"
  OUTPUTS TransposeBuffer.sv
)

coreintnpu_add_cocotb_verilator_model(
  NAME transpose_buffer_256_cocotb_model
  HDL_TOPLEVEL TransposeBuffer
  VERILOG_SRCS "${CMAKE_CURRENT_BINARY_DIR}/transpose_buffer_256/TransposeBuffer.sv"
  VOPTS ${_COCOTB_COMMON_VERILATOR_OPTS}
  DEPENDS transpose_buffer_256_sim_sv
  EXCLUDE_FROM_ALL
)

# ==============================================================================
# Nightly Firmware Programs (EXCLUDE_FROM_ALL; aggregated in coreintnpu_nightly_cocotb_deps)
# ==============================================================================
set(_NIGHTLY_FW_TARGETS "")

# --- Core scalar / IRQ / WFI / BF16 / NOP ---
foreach(_fw_entry
    "nop_test;nop_test.cc"
    "zfbfmin_test;zfbfmin_test.cc"
    "zvfbf_test;zvfbf_test.cc"
    "wfi_slot_0;wfi_slot_0.c"
    "wfi_slot_1;wfi_slot_1.c"
    "wfi_slot_2;wfi_slot_2.c"
    "wfi_slot_3;wfi_slot_3.c"
    "wfi_irq_test;wfi_irq_test.S"
    "multi_irq_priority_test;multi_irq_priority_test.S"
    "minstret_test;minstret_test.cc"
    "misa_test;misa_test.cc"
)
  list(GET _fw_entry 0 _fw_name)
  list(GET _fw_entry 1 _fw_src)
  coreintnpu_add_firmware_binary(
    NAME "${_fw_name}"
    SRCS "${CMAKE_CURRENT_SOURCE_DIR}/${_fw_src}"
    OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}"
    STACK_BYTES 1024
    EXCLUDE_FROM_ALL
  )
  list(APPEND _NIGHTLY_FW_TARGETS "${_fw_name}_fw")
endforeach()

# --- CSR test programs ---
foreach(_csr_fw
    csr_test_program
    csr_mcountinhibit_program
    csr_readonly_shadow_program
)
  coreintnpu_add_firmware_binary(
    NAME "${_csr_fw}"
    SRCS "${CMAKE_CURRENT_SOURCE_DIR}/csr_test/${_csr_fw}.cc"
    OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/csr_test"
    STACK_BYTES 1024
    EXCLUDE_FROM_ALL
  )
  list(APPEND _NIGHTLY_FW_TARGETS "${_csr_fw}_fw")
endforeach()

# --- VME (Zvt matrix) test programs ---
foreach(_vme_fw
    vme_mset_test
    vme_decode_test
    vme_matmul_test
    vme_load_store_test
    vme_transpose_test
    vme_mtwiden_test
    vme_tile_punning_test
)
  coreintnpu_add_firmware_binary(
    NAME "${_vme_fw}"
    SRCS "${CMAKE_CURRENT_SOURCE_DIR}/vme_test/${_vme_fw}.cc"
    OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/vme_test"
    INCLUDES "${CMAKE_CURRENT_SOURCE_DIR}/vme_test"
    STACK_BYTES 1024
    EXCLUDE_FROM_ALL
  )
  list(APPEND _NIGHTLY_FW_TARGETS "${_vme_fw}_fw")
endforeach()

add_custom_target(coreintnpu_nightly_cocotb_deps
  DEPENDS
    core_mini_axi_cocotb_model
    dma_core_cocotb_model
    dma_core_256_cocotb_model
    transpose_buffer_cocotb_model
    transpose_buffer_256_cocotb_model
    vme_core_mini_axi_cocotb_model
    ${_NIGHTLY_FW_TARGETS}
)

# ==============================================================================
# Nightly Cocotb RTL Test Suites (labeled nightly;cocotb — excluded from PR -L ci)
# ==============================================================================

# --- DMA descriptor queue and CSR window ---
foreach(_dma_tc
    test_dma_failed_first_read_no_put
    test_dma_bypass_bus_error
    test_dma_put_bus_error_recovery
    test_dma_nonresponse_read_hang_recovery
    test_dma_nonresponse_write_hang_recovery
    test_dma_nonresponse_deint_hang_recovery
    test_dma_submit_backpressure
    test_dma_queue_back_to_back
    test_dma_queue_error_flush
    test_dma_queue_bad_submit_while_running
    test_dma_window_any_order
    test_dma_error_while_running
    test_dma_submit_disabled
    test_dma_submit_rejects
    test_dma_csr_readback
)
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/dma/${_dma_tc}"
    MODEL dma_core_cocotb_model
    TEST_MODULE test_dma_core
    TESTCASE "${_dma_tc}"
    SEED 42
    PYTHONPATH "${CMAKE_CURRENT_SOURCE_DIR}/dma"
    NIGHTLY
    LABELS "dma"
  )
endforeach()

# --- 256-bit DMA non-response hang recovery and AXI latency characterization ---
foreach(_dma256_tc
    test_dma_nonresponse_read_hang_recovery
    test_dma_nonresponse_write_hang_recovery
    test_dma_nonresponse_deint_hang_recovery
    test_dma_put_bus_error_recovery
    test_dma_axi_latency_4k_copy
)
  string(REPLACE "test_dma_" "test_dma256_" _dma256_name "${_dma256_tc}")
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/dma/${_dma256_name}"
    MODEL dma_core_256_cocotb_model
    TEST_MODULE test_dma_core
    TESTCASE "${_dma256_tc}"
    SEED 42
    PYTHONPATH "${CMAKE_CURRENT_SOURCE_DIR}/dma"
    NIGHTLY
    LABELS "dma"
  )
endforeach()

# --- DMA TransposeBuffer (128-bit and 256-bit) ---
foreach(_tb_tc
    test_transpose_buffer_randomized
    test_transpose_buffer_out_of_order
    test_transpose_buffer_memcopy
)
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/dma/${_tb_tc}"
    MODEL transpose_buffer_cocotb_model
    TEST_MODULE test_transpose_buffer
    TESTCASE "${_tb_tc}"
    SEED 42
    PYTHONPATH "${CMAKE_CURRENT_SOURCE_DIR}/dma"
    NIGHTLY
    LABELS "dma"
  )
  string(REPLACE "test_transpose_buffer_" "test_transpose_buffer_256_" _tb256_name "${_tb_tc}")
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/dma/${_tb256_name}"
    MODEL transpose_buffer_256_cocotb_model
    TEST_MODULE test_transpose_buffer
    TESTCASE "${_tb_tc}"
    SEED 42
    PYTHONPATH "${CMAKE_CURRENT_SOURCE_DIR}/dma"
    NIGHTLY
    LABELS "dma"
  )
endforeach()

# --- CoreMiniAxi: scalar BF16, NOP, WFI/IRQ, CSR/MISA/minstret ---
coreintnpu_add_cocotb_test(
  NAME "tests/cocotb/nop_test"
  MODEL core_mini_axi_cocotb_model
  TEST_MODULE nop_test
  TESTCASE nop_stress_test
  SEED 42
  NIGHTLY
  LABELS "core"
  TIMEOUT 300
)

coreintnpu_add_cocotb_test(
  NAME "tests/cocotb/zfbfmin_test"
  MODEL core_mini_axi_cocotb_model
  TEST_MODULE zfbfmin_test
  TESTCASE zfbfmin_test
  SEED 42
  NIGHTLY
  LABELS "bf16"
  TIMEOUT 300
)

foreach(_core_tc
    core_mini_axi_basic_write_read_memory
    core_mini_axi_run_wfi_in_all_slots
    core_mini_axi_wfi_irq_test
    core_mini_axi_multi_irq_priority_test
    core_mini_axi_minstret_test
    core_mini_axi_misa_test
)
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/${_core_tc}"
    MODEL core_mini_axi_cocotb_model
    TEST_MODULE core_mini_axi_sim
    TESTCASE "${_core_tc}"
    SEED 42
    NIGHTLY
    LABELS "core"
    TIMEOUT 300
  )
endforeach()

# --- CSR RTL verification suite (CoreMiniAxi) ---
foreach(_csr_tc
    csr_read_write_test
    csr_mcountinhibit_test
    csr_readonly_shadow_test
)
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/csr_test/${_csr_tc}"
    MODEL core_mini_axi_cocotb_model
    TEST_MODULE csr_test_bench
    TESTCASE "${_csr_tc}"
    SEED 42
    PYTHONPATH "${CMAKE_CURRENT_SOURCE_DIR}/csr_test"
    NIGHTLY
    LABELS "csr"
    TIMEOUT 300
  )
endforeach()

# --- VmeCoreMiniAxi: Vector BF16 (Zvfbfmin/Zvfbfwma) ---
coreintnpu_add_cocotb_test(
  NAME "tests/cocotb/zvfbf_test"
  MODEL vme_core_mini_axi_cocotb_model
  TEST_MODULE zvfbf_test
  TESTCASE zvfbf_test
  SEED 42
  NIGHTLY
  LABELS "bf16;rvv"
  TIMEOUT 300
)

# --- VmeCoreMiniAxi: VME (Zvt) matrix decode, matmul, load/store, transpose ---
foreach(_vme_tc
    vme_mset_csr_test
    vme_decode_test
    vme_matmul_int8_test
    vme_matmul_int16_test
    vme_matmul_bf16_test
    vme_matmul_fp32_test
    vme_load_store_test
    vme_transpose_test
    vme_mtwiden_test
    vme_tile_punning_test
)
  coreintnpu_add_cocotb_test(
    NAME "tests/cocotb/vme_test/${_vme_tc}"
    MODEL vme_core_mini_axi_cocotb_model
    TEST_MODULE vme_test_bench
    TESTCASE "${_vme_tc}"
    SEED 42
    PYTHONPATH "${CMAKE_CURRENT_SOURCE_DIR}/vme_test"
    NIGHTLY
    LABELS "vme"
    TIMEOUT 300
  )
endforeach()

include(vme_test/pe256.cmake)
include(vme_test/pe512.cmake)
