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

if(NOT COREINTNPU_ENABLE_CHISEL)
  return()
endif()

set(_PROD_OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/prod")
set(_SIM_OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/sim")

set(_RVV_COMMON_GEN_FLAGS
  "--fetchDataBits=128"
  "--lsuDataBits=128"
  "--enableRvv=True"
  "--enableFloat=True"
  "--enableZfbfmin=True"
  "--enableVectorBf16=True"
  "--useAxi"
)

set(_VME_COMMON_GEN_FLAGS
  ${_RVV_COMMON_GEN_FLAGS}
  "--enableVme=True"
)

# ==============================================================================
# Production RTL targets (matching hdl/chisel/src/coreintnpu/prod/BUILD)
# ==============================================================================
coreintnpu_add_chisel_verilog(
  NAME core_mini_axi_prod_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_PROD_OUT_DIR}/core_mini_axi"
  OUTPUTS CoreMiniAxi.sv VCoreMiniAxi_parameters.h CoreMiniAxi.zip
  GEN_FLAGS
    "--fetchDataBits=128"
    "--lsuDataBits=128"
    "--enableFloat=True"
    "--enableZfbfmin=True"
    "--moduleName=CoreMini"
    "--useAxi"
)

coreintnpu_add_chisel_verilog(
  NAME rvv_core_mini_axi_prod_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_PROD_OUT_DIR}/rvv_core_mini_axi"
  OUTPUTS RvvCoreMiniAxi.sv VRvvCoreMiniAxi_parameters.h RvvCoreMiniAxi.zip
  GEN_FLAGS
    "--moduleName=RvvCoreMini"
    "--enableAxiInstructionFetch=False"
    ${_RVV_COMMON_GEN_FLAGS}
)

coreintnpu_add_chisel_verilog(
  NAME vme_core_mini_axi_prod_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_PROD_OUT_DIR}/vme_core_mini_axi"
  OUTPUTS VmeCoreMiniAxi.sv VVmeCoreMiniAxi_parameters.h VmeCoreMiniAxi.zip
  GEN_FLAGS
    "--moduleName=VmeCoreMini"
    "--enableAxiInstructionFetch=False"
    ${_VME_COMMON_GEN_FLAGS}
)

coreintnpu_add_chisel_verilog(
  NAME vme_core_mini_itcm8kb_dtcm128kb_axi_prod_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_PROD_OUT_DIR}/vme_core_mini_itcm8kb_dtcm128kb_axi"
  OUTPUTS
    VmeCoreMini_ITCM8KB_DTCM128KBAxi.sv
    VVmeCoreMini_ITCM8KB_DTCM128KBAxi_parameters.h
    VmeCoreMini_ITCM8KB_DTCM128KBAxi.zip
  GEN_FLAGS
    "--moduleName=VmeCoreMini"
    "--memoryMap=highmem"
    "--itcmSizeKBytes=8"
    "--dtcmSizeKBytes=128"
    ${_VME_COMMON_GEN_FLAGS}
)

add_custom_target(coreintnpu_prod_sv
  DEPENDS
    core_mini_axi_prod_sv
    rvv_core_mini_axi_prod_sv
    vme_core_mini_axi_prod_sv
    vme_core_mini_itcm8kb_dtcm128kb_axi_prod_sv
)

# ==============================================================================
# Simulation RTL targets (for Verilator models, hw_sim, and cocotb)
# ==============================================================================
set(_CORE_MINI_SIM_INC_ROOT "${CMAKE_BINARY_DIR}/gen_sim/core_mini_axi")
coreintnpu_add_chisel_verilog(
  NAME core_mini_axi_sim_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_CORE_MINI_SIM_INC_ROOT}/hdl/chisel/src/coreintnpu"
  OUTPUTS CoreMiniAxi.sv VCoreMiniAxi_parameters.h
  GEN_FLAGS
    "--fetchDataBits=128"
    "--lsuDataBits=128"
    "--enableFloat=True"
    "--enableZfbfmin=True"
    "--moduleName=CoreMini"
    "--useAxi"
    "--exposeDebugPorts=True"
)

coreintnpu_add_chisel_verilog(
  NAME vme_pe256_sim_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_SIM_OUT_DIR}/vme_pe256"
  OUTPUTS VmeCoreMiniAxi.sv VVmeCoreMiniAxi_parameters.h VVmeCoreMiniAxi_parameters.json
  GEN_FLAGS
    "--moduleName=VmeCoreMini"
    "--rvvVlen=256"
    "--fetchDataBits=256"
    "--lsuDataBits=256"
    "--enableRvv=True"
    "--enableFloat=True"
    "--enableZfbfmin=True"
    "--enableVectorBf16=True"
    "--enableVme=True"
    "--useAxi"
)
set(COREINTNPU_VME_PE256_DIR "${_SIM_OUT_DIR}/vme_pe256" CACHE INTERNAL "")

coreintnpu_add_chisel_verilog(
  NAME vme_pe512_sim_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_SIM_OUT_DIR}/vme_pe512"
  OUTPUTS VmeCoreMiniAxi.sv VVmeCoreMiniAxi_parameters.h VVmeCoreMiniAxi_parameters.json
  GEN_FLAGS
    "--moduleName=VmeCoreMini"
    "--rvvVlen=256"
    "--fetchDataBits=256"
    "--lsuDataBits=256"
    "--enableRvv=True"
    "--enableFloat=True"
    "--enableZfbfmin=True"
    "--enableVectorBf16=True"
    "--enableVme=True"
    "--enableZvtPe512=True"
    "--useAxi"
)
set(COREINTNPU_VME_PE512_DIR "${_SIM_OUT_DIR}/vme_pe512" CACHE INTERNAL "")

coreintnpu_add_chisel_verilog(
  NAME vme_core_mini_axi_sim_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_SIM_OUT_DIR}/vme_core_mini_axi"
  OUTPUTS VmeCoreMiniAxi.sv VVmeCoreMiniAxi_parameters.h
  GEN_FLAGS
    "--moduleName=VmeCoreMini"
    "--itcmSizeKBytes=8"
    "--dtcmSizeKBytes=32"
    ${_VME_COMMON_GEN_FLAGS}
)

coreintnpu_add_chisel_verilog(
  NAME vme_core_mini_highmem_axi_sim_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_SIM_OUT_DIR}/vme_core_mini_highmem_axi"
  OUTPUTS VmeCoreMiniHighmemAxi.sv VVmeCoreMiniHighmemAxi_parameters.h
  GEN_FLAGS
    "--moduleName=VmeCoreMini"
    "--memoryMap=highmem"
    "--itcmSizeKBytes=1024"
    "--dtcmSizeKBytes=1024"
    ${_VME_COMMON_GEN_FLAGS}
)

coreintnpu_add_chisel_verilog(
  NAME vme_core_mini_verification_axi_sim_sv
  EMIT_CLASS coreintnpu.EmitCore
  OUT_DIR "${_SIM_OUT_DIR}/vme_core_mini_verification_axi"
  OUTPUTS VmeCoreMiniVerificationAxi.sv VVmeCoreMiniVerificationAxi_parameters.h
  GEN_FLAGS
    "--moduleName=VmeCoreMiniVerification"
    "--enableVerification=True"
    ${_VME_COMMON_GEN_FLAGS}
)

set(COREINTNPU_CORE_MINI_AXI_SIM_INC_ROOT "${_CORE_MINI_SIM_INC_ROOT}" CACHE INTERNAL "")
set(COREINTNPU_CORE_MINI_AXI_SIM_DIR "${_CORE_MINI_SIM_INC_ROOT}/hdl/chisel/src/coreintnpu" CACHE INTERNAL "")
set(COREINTNPU_VME_CORE_MINI_AXI_SIM_DIR "${_SIM_OUT_DIR}/vme_core_mini_axi" CACHE INTERNAL "")
set(COREINTNPU_VME_CORE_MINI_HIGHMEM_AXI_SIM_DIR "${_SIM_OUT_DIR}/vme_core_mini_highmem_axi" CACHE INTERNAL "")
set(COREINTNPU_VME_CORE_MINI_VERIFICATION_AXI_SIM_DIR "${_SIM_OUT_DIR}/vme_core_mini_verification_axi" CACHE INTERNAL "")
set(COREINTNPU_RVV_CORE_MINI_AXI_PROD_SV "${_PROD_OUT_DIR}/rvv_core_mini_axi/RvvCoreMiniAxi.sv" CACHE INTERNAL "")

# ==============================================================================
# Decode table / ISA alphabet dumps (for ISG unit tests: Scalar, RVV, VME)
# ==============================================================================
set(_DECODE_DUMP_WRAPPER "${CMAKE_BINARY_DIR}/chisel_decode_dump.sh")
file(WRITE "${_DECODE_DUMP_WRAPPER}" "#!/usr/bin/env bash
set -euo pipefail
CONFIG=\"\$1\"
OUT_JSON=\"\$2\"
mkdir -p \"\$(dirname \"\${OUT_JSON}\")\"
CP=\"\$(cat \"${COREINTNPU_CHISEL_RUN_CP_FILE}\")\"
exec java \\
  -XX:ActiveProcessorCount=2 \\
  -XX:CICompilerCount=2 \\
  -Xmx2g \\
  -Dfile.encoding=UTF-8 \\
  -Duser.timezone=UTC \\
  -cp \"\${CP}\" \\
  coreintnpu.DecodeTableDump \"--config=\${CONFIG}\" \"--output=\${OUT_JSON}\"
")
file(CHMOD "${_DECODE_DUMP_WRAPPER}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

foreach(_cfg core_mini_axi rvv_core_mini_axi vme_core_mini_axi)
  set(_OUT_JSON "${CMAKE_BINARY_DIR}/hdl/chisel/src/coreintnpu/alphabet_${_cfg}.json")
  add_custom_command(
    OUTPUT "${_OUT_JSON}"
    COMMAND "${_DECODE_DUMP_WRAPPER}" "${_cfg}" "${_OUT_JSON}"
    DEPENDS
      coreintnpu_chisel_compile
      "${COREINTNPU_CHISEL_RUN_CP_FILE}"
    COMMENT "[Chisel] Dumping ${_cfg} decode alphabet JSON"
    VERBATIM
  )
  add_custom_target("alphabet_${_cfg}" ALL DEPENDS "${_OUT_JSON}")
endforeach()
set(COREINTNPU_ALPHABET_JSON "${CMAKE_BINARY_DIR}/hdl/chisel/src/coreintnpu/alphabet_core_mini_axi.json" CACHE INTERNAL "")
set(COREINTNPU_RVV_ALPHABET_JSON "${CMAKE_BINARY_DIR}/hdl/chisel/src/coreintnpu/alphabet_rvv_core_mini_axi.json" CACHE INTERNAL "")
set(COREINTNPU_VME_ALPHABET_JSON "${CMAKE_BINARY_DIR}/hdl/chisel/src/coreintnpu/alphabet_vme_core_mini_axi.json" CACHE INTERNAL "")

# Ensure RvvCoreMiniAxi.sv is built during default build when tests are enabled
# (required by synthesis_partition_map_drift_test).
if(COREINTNPU_BUILD_TESTS)
  add_custom_target(rvv_core_mini_axi_prod_sv_for_tests ALL DEPENDS rvv_core_mini_axi_prod_sv)
endif()

# ==============================================================================
# ChiselHermeticityPlugin + ChiselLintPlugin unit tests & ChiselSim suites
# ==============================================================================
if(COREINTNPU_BUILD_TESTS)
  add_test(
    NAME "rules/chisel_hermeticity/chisel_hermeticity_plugin_test"
    COMMAND ${CMAKE_COMMAND} -E env
      "COREINTNPU_DEPS_CACHE_DIR=${COREINTNPU_DEPS_CACHE_DIR}"
      "COREINTNPU_ASYNCQUEUE_SRC_DIR=${COREINTNPU_ASYNCQUEUE_SRC_DIR}"
      "COREINTNPU_CHISEL_RESOURCES_DIR=${COREINTNPU_CHISEL_RESOURCES_DIR}"
      "COREINTNPU_SCM_REVISION=${COREINTNPU_SCM_REVISION}"
      "${CMAKE_SOURCE_DIR}/mill" --no-server hermeticityPlugin.test
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("rules/chisel_hermeticity/chisel_hermeticity_plugin_test" PROPERTIES
    LABELS "ci;chisel;hermeticity"
    RESOURCE_LOCK mill_workspace
    TIMEOUT 180
  )

  add_test(
    NAME "rules/chisel_lint/chisel_lint_plugin_test"
    COMMAND ${CMAKE_COMMAND} -E env
      "COREINTNPU_DEPS_CACHE_DIR=${COREINTNPU_DEPS_CACHE_DIR}"
      "COREINTNPU_ASYNCQUEUE_SRC_DIR=${COREINTNPU_ASYNCQUEUE_SRC_DIR}"
      "COREINTNPU_CHISEL_RESOURCES_DIR=${COREINTNPU_CHISEL_RESOURCES_DIR}"
      "COREINTNPU_SCM_REVISION=${COREINTNPU_SCM_REVISION}"
      "${CMAKE_SOURCE_DIR}/mill" --no-server lintPlugin.test
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("rules/chisel_lint/chisel_lint_plugin_test" PROPERTIES
    LABELS "ci;chisel;lint"
    RESOURCE_LOCK mill_workspace
    TIMEOUT 180
  )

  # --- hdl/chisel/src/bus ---
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/bus/tlul_to_sram_test" SUITES bus.TlulToSramTest)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/bus/tlul2axi_test" SUITES bus.TLUL2AxiTest)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/bus/tlul_id_remapper_test" SUITES bus.TlulIdRemapperTest)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/bus/spi_master_test" SUITES bus.SpiMasterSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/bus/gpio_test" SUITES bus.GPIOSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/bus/spi2tlul_v2_test" SUITES bus.Spi2TLULV2Spec COST 360)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/bus/dma_engine_test" SUITES bus.DmaEngineSpec)

  # --- hdl/chisel/src/common ---
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/aligner_test" SUITES common.AlignerSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/async_queue_smoke_test" SUITES common.AsyncQueueSmokeSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/circular_buffer_multi_test" SUITES common.CircularBufferMultiSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/coreintnpu_arbiter_test" SUITES common.CoreIntNPUArbiterSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/fifo_state_test" SUITES common.FIFOStateSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/fma_test" SUITES common.FmaSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/fp_test" SUITES common.FpSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/gather_spec" SUITES common.GatherSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/index_allocator_test" SUITES common.IndexAllocatorShiftingSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/instruction_buffer_test" SUITES common.InstructionBufferSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/library_test" SUITES common.LibrarySpec COST 500)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/router_test" SUITES common.RouterSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/scatter_spec" SUITES common.ScatterSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/common/sv_generation_utils_test"
    SUITES common.GenerateInterfaceSpec common.ChiselEmitterSpec)

  # --- hdl/chisel/src/coreintnpu ---
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/clock_gate_test" SUITES coreintnpu.ClockGateSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_core_axi_csr_test"
    SUITES coreintnpu.CoreTlulAxiCSRSpec coreintnpu.CoreAxiInstructionFetchSpec coreintnpu.CoreDomainTlulBridgeSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_retirement_buffer_tests" SUITES coreintnpu.RetirementBufferSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/rvv_decode_tests" SUITES coreintnpu.rvv.RvvS1DecodeInstructionSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/vme_instruction_tests" SUITES coreintnpu.rvv.VmeInstructionSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_alu_tests" SUITES coreintnpu.AluSpec coreintnpu.Alu64Spec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_csr_tests" SUITES coreintnpu.CsrSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_decode_tests" SUITES coreintnpu.DecodeInstructionSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_dispatch_tests" SUITES coreintnpu.DispatchSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_dvu_tests" SUITES coreintnpu.DvuSpec coreintnpu.Dvu64Spec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_fregfile_tests" SUITES coreintnpu.FRegfileSpec TIMEOUT 600)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_fetch_control_tests" SUITES coreintnpu.FetchControlSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_fetch_reorder_buffer_tests" SUITES coreintnpu.FetchReorderBufferSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_fetcher_tests" SUITES coreintnpu.FetcherSpec)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_fpu_tests" SUITES coreintnpu.FpuSpec TIMEOUT 600)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_icache_tests" SUITES coreintnpu.ICacheSpec TIMEOUT 600)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_lsu_tests" SUITES coreintnpu.LsuSpec coreintnpu.LsuLoadFaultSpec TIMEOUT 1200 COST 600)
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/coreintnpu/coreintnpu_mlu_tests" SUITES coreintnpu.MluSpec coreintnpu.Mlu64Spec)

  # --- hdl/chisel/src/peripherals ---
  coreintnpu_add_chisel_test(NAME "hdl/chisel/src/peripherals/peripheral_tests"
    SUITES peripheral.PeripheralInterfaceSpec EXTRA_ARGS "-P")
endif()
