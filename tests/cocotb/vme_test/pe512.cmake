# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
#
# 512-PE (VLEN=256, TE=32, COMPRATIO=1/2, PROCESS_DELAY=2) full-core RTL
# verification suite. Reuses the exact same bare-metal ELFs built by pe256.cmake
# to verify 100% binary/ISA compatibility between 256-PE and 512-PE cores.

set(_pe512_src "${CMAKE_CURRENT_LIST_DIR}")

if(TARGET coreintnpu_v2_sim_pybind AND COREINTNPU_MPACT_VLEN STREQUAL "256")
  add_custom_target(pe512_check_deps
    DEPENDS pe256_firmware vme_pe512_cocotb_model coreintnpu_v2_sim_pybind)

  foreach(_isa_tc IN ITEMS
      pe256_isa_bf16_fflags
      pe256_isa_exceptions
      pe256_isa_punning_mask
      pe256_isa_misaligned)
    string(REPLACE "pe256_" "pe512_" _pe512_name "${_isa_tc}")
    set(_isa_test "tests/cocotb/vme_test/${_pe512_name}")
    coreintnpu_add_cocotb_test(
      NAME "${_isa_test}_rtl" MODEL vme_pe512_cocotb_model
      TEST_MODULE pe256_isa_test TESTCASE "${_isa_tc}" SEED 42
      PYTHONPATH "${_pe512_src}" NIGHTLY LABELS "pe512")
    set_tests_properties("${_isa_test}_rtl" PROPERTIES
      ENVIRONMENT "PE256_ISA_ELF=${COREINTNPU_PE256_ISA_ELF}"
      RESOURCE_LOCK pe512_model)
  endforeach()

  if(COREINTNPU_PE256_KERNEL_ENTRIES)
    foreach(_entry IN LISTS COREINTNPU_PE256_KERNEL_ENTRIES)
      string(REPLACE "|" ";" _parts "${_entry}")
      list(GET _parts 0 _kname)
      list(GET _parts 1 _kelf)
      string(REPLACE "pe256_" "pe512_" _pe512_kname "${_kname}")
      coreintnpu_add_cocotb_test(
        NAME "tests/cocotb/vme_test/${_pe512_kname}_rtl" MODEL vme_pe512_cocotb_model
        TEST_MODULE pe256_test TESTCASE pe256_gemm SEED 42
        PYTHONPATH "${_pe512_src}" NIGHTLY LABELS "pe512")
      set_tests_properties("tests/cocotb/vme_test/${_pe512_kname}_rtl" PROPERTIES
        ENVIRONMENT "PE256_ELF=${_kelf}"
        RESOURCE_LOCK pe512_model)
    endforeach()
  endif()
endif()
