# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0

set(_pe_src "${CMAKE_CURRENT_LIST_DIR}")
set(_pe_out "${CMAKE_CURRENT_BINARY_DIR}/vme_test")

# 256-PE full-core ISA verification suite (does not require iree-compile, only
# the VLEN=256 MPACT build and 256-PE Verilator Cocotb model).
if(TARGET coreintnpu_v2_sim_pybind AND COREINTNPU_MPACT_VLEN STREQUAL "256")
  add_custom_target(pe256_firmware)
  add_custom_target(pe256_check_deps
    DEPENDS pe256_firmware vme_pe256_cocotb_model coreintnpu_v2_sim_pybind)

  coreintnpu_add_firmware_binary(
    NAME "pe256_isa_test"
    SRCS "${_pe_src}/pe256_isa_test.cc"
    INCLUDES "${_pe_src}"
    COPTS "-Os"
    STACK_BYTES 2048
    OUT_DIR "${_pe_out}" OUT_ELF_VAR _pe256_isa_elf
    EXCLUDE_FROM_ALL)
  add_dependencies(pe256_firmware pe256_isa_test_fw)
  set(COREINTNPU_PE256_ISA_ELF "${_pe256_isa_elf}" CACHE INTERNAL "")

  foreach(_isa_tc IN ITEMS
      pe256_isa_bf16_fflags
      pe256_isa_exceptions
      pe256_isa_punning_mask
      pe256_isa_misaligned)
    set(_isa_test "tests/cocotb/vme_test/${_isa_tc}")
    coreintnpu_add_cocotb_test(
      NAME "${_isa_test}_rtl" MODEL vme_pe256_cocotb_model
      TEST_MODULE pe256_isa_test TESTCASE "${_isa_tc}" SEED 42
      PYTHONPATH "${_pe_src}" NIGHTLY LABELS "pe256")
    set_tests_properties("${_isa_test}_rtl" PROPERTIES
      ENVIRONMENT "PE256_ISA_ELF=${_pe256_isa_elf}"
      RESOURCE_LOCK pe256_model)
    add_test(NAME "${_isa_test}_mpact"
      COMMAND "${Python3_EXECUTABLE}" "${_pe_src}/pe256_isa_test.py" --testcase "${_isa_tc}")
    set_tests_properties("${_isa_test}_mpact" PROPERTIES
      ENVIRONMENT "PE256_ISA_ELF=${_pe256_isa_elf};PYTHONPATH=${COREINTNPU_V2_SIM_PYBIND_DIR}:${CMAKE_SOURCE_DIR}/sw/coreintnpu_sim:${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims"
      LABELS "nightly;pe256" TIMEOUT 60)
  endforeach()
endif()

# Opt in with a matching CoreIntNPU compiler checkout and build for IREE GEMM/conv/epilogue tests.
set(COREINTNPU_PE256_COMPILER_DIR "" CACHE PATH "CoreIntNPU compiler checkout")
if(NOT COREINTNPU_PE256_COMPILER_DIR)
  return()
endif()
if(NOT TARGET coreintnpu_v2_sim_pybind OR NOT COREINTNPU_MPACT_VLEN STREQUAL "256")
  message(FATAL_ERROR "PE256 co-verification requires the VLEN=256 MPACT build")
endif()
set(COREINTNPU_PE256_IREE_COMPILE
    "${COREINTNPU_PE256_COMPILER_DIR}/build/dev/third_party/iree/tools/iree-compile"
    CACHE FILEPATH "Zvt v0.5 iree-compile")
# A shared-library rebuild can change codegen without relinking the driver.
get_filename_component(_iree_tools "${COREINTNPU_PE256_IREE_COMPILE}" DIRECTORY)
set(_iree_codegen_deps "${COREINTNPU_PE256_IREE_COMPILE}")
if(EXISTS "${_iree_tools}/../lib/libIREECompiler.so")
  list(APPEND _iree_codegen_deps "${_iree_tools}/../lib/libIREECompiler.so")
endif()
set(_iree_include "${COREINTNPU_PE256_COMPILER_DIR}/third_party/iree/runtime/src")

set(_pe256_kernel_entries "")

function(pe256_gemm kind m n k)
  set(name "pe256_${kind}_${m}x${n}x${k}")
  set(obj "${_pe_out}/${name}.o")
  set(extra_copts "")
  if(kind STREQUAL "bf16")
    set(bytes 2)
  elseif(kind STREQUAL "i8requant")
    set(bytes 1)
    set(extra_copts "-DKERNEL_I8REQUANT=1")
  elseif(kind STREQUAL "i8conv3x3")
    set(bytes 1)
    set(extra_copts "-DKERNEL_I8CONV3X3=1")
  elseif(kind STREQUAL "bf16sigmoid")
    set(bytes 2)
    set(extra_copts "-DKERNEL_BF16SIGMOID=1")
  else()
    set(bytes 1)
  endif()
  add_custom_command(
    OUTPUT "${obj}"
    COMMAND "${Python3_EXECUTABLE}" "${_pe_src}/pe256_compile.py"
            "${COREINTNPU_PE256_IREE_COMPILE}" "${obj}" ${kind} ${m} ${n} ${k}
    DEPENDS ${_iree_codegen_deps} "${_pe_src}/pe256_compile.py"
    VERBATIM)
  coreintnpu_add_firmware_binary(
    NAME "${name}"
    SRCS "${_pe_src}/pe256_dispatch.c"
    OBJECTS "${obj}"
    INCLUDES "${_iree_include}"
    DEPENDS "${_iree_include}/iree/hal/local/executable_library.h"
    COPTS "-DM=${m}" "-DN=${n}" "-DK=${k}" "-DELEMENT_BYTES=${bytes}" ${extra_copts}
    STACK_BYTES 1024
    OUT_DIR "${_pe_out}" OUT_ELF_VAR elf
    EXCLUDE_FROM_ALL)
  add_dependencies(pe256_firmware "${name}_fw")
  list(APPEND _pe256_kernel_entries "${name}|${elf}")
  set(_pe256_kernel_entries "${_pe256_kernel_entries}" PARENT_SCOPE)
  set(test "tests/cocotb/vme_test/${name}")
  coreintnpu_add_cocotb_test(
    NAME "${test}_rtl" MODEL vme_pe256_cocotb_model
    TEST_MODULE pe256_test TESTCASE pe256_gemm SEED 42
    PYTHONPATH "${_pe_src}" NIGHTLY LABELS "pe256")
  set_tests_properties("${test}_rtl" PROPERTIES ENVIRONMENT "PE256_ELF=${elf}"
    RESOURCE_LOCK pe256_model)
  add_test(NAME "${test}_mpact" COMMAND "${Python3_EXECUTABLE}" "${_pe_src}/pe256_test.py")
  set_tests_properties("${test}_mpact" PROPERTIES
    ENVIRONMENT "PE256_ELF=${elf};PYTHONPATH=${COREINTNPU_V2_SIM_PYBIND_DIR}:${CMAKE_SOURCE_DIR}/sw/coreintnpu_sim:${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims"
    LABELS "nightly;pe256" TIMEOUT 60)
endfunction()

foreach(kind IN ITEMS i8 bf16)
  pe256_gemm(${kind} 32 32 64)
  pe256_gemm(${kind} 32 32 13)
  pe256_gemm(${kind} 16 16 7)
  pe256_gemm(${kind} 31 33 65)
  pe256_gemm(${kind} 32 64 64)
endforeach()
pe256_gemm(i8 64 64 64)
pe256_gemm(i8 64 16 256)
pe256_gemm(i8requant 32 32 64)
pe256_gemm(i8conv3x3 8 32 32)
pe256_gemm(bf16sigmoid 32 32 64)

set(COREINTNPU_PE256_KERNEL_ENTRIES "${_pe256_kernel_entries}" CACHE INTERNAL "")
