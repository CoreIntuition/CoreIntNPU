# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0

# Opt in with a matching CoreIntNPU compiler checkout and build.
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
set(_pe_src "${CMAKE_CURRENT_LIST_DIR}")
set(_pe_out "${CMAKE_CURRENT_BINARY_DIR}/vme_test")
set(_iree_include "${COREINTNPU_PE256_COMPILER_DIR}/third_party/iree/runtime/src")
add_custom_target(pe256_firmware)
add_custom_target(pe256_check_deps
  DEPENDS pe256_firmware vme_pe256_cocotb_model coreintnpu_v2_sim_pybind)

function(pe256_gemm kind m n k)
  set(name "pe256_${kind}_${m}x${n}x${k}")
  set(obj "${_pe_out}/${name}.o")
  if(kind STREQUAL "bf16")
    set(bytes 2)
  else()
    set(bytes 1)
  endif()
  add_custom_command(
    OUTPUT "${obj}"
    COMMAND "${Python3_EXECUTABLE}" "${_pe_src}/pe256_compile.py"
            "${COREINTNPU_PE256_IREE_COMPILE}" "${obj}" ${kind} ${m} ${n} ${k}
    DEPENDS "${COREINTNPU_PE256_IREE_COMPILE}" "${_pe_src}/pe256_compile.py"
    VERBATIM)
  coreintnpu_add_firmware_binary(
    NAME "${name}"
    SRCS "${_pe_src}/pe256_dispatch.c"
    OBJECTS "${obj}"
    INCLUDES "${_iree_include}"
    DEPENDS "${_iree_include}/iree/hal/local/executable_library.h"
    COPTS "-DM=${m}" "-DN=${n}" "-DK=${k}" "-DELEMENT_BYTES=${bytes}"
    STACK_BYTES 1024
    OUT_DIR "${_pe_out}" OUT_ELF_VAR elf
    EXCLUDE_FROM_ALL)
  add_dependencies(pe256_firmware "${name}_fw")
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
endforeach()
pe256_gemm(i8 64 64 64)
pe256_gemm(i8 64 16 256)
