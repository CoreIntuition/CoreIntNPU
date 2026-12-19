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

# CMake helpers for Verilator-driven Cocotb models and tests (mirroring rules/coco_tb.bzl).

include_guard(GLOBAL)
include(CMakeParseArguments)

function(coreintnpu_setup_cocotb)
  execute_process(
    COMMAND "${Python3_EXECUTABLE}" -c
      "import cocotb, cocotb_tools.config, elftools; print(cocotb.__version__)"
    OUTPUT_VARIABLE _COCOTB_VER
    ERROR_VARIABLE _COCOTB_ERR
    OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE _COCOTB_RC
  )
  if(NOT _COCOTB_RC EQUAL 0)
    message(FATAL_ERROR
      "COREINTNPU_ENABLE_COCOTB=ON requires Python packages 'cocotb' and 'pyelftools' "
      "in ${Python3_EXECUTABLE}.\nError: ${_COCOTB_ERR}"
    )
  endif()
  message(STATUS "[CoreIntNPU] Cocotb ${_COCOTB_VER} detected in ${Python3_EXECUTABLE}")
  set(COREINTNPU_COCOTB_VERSION "${_COCOTB_VER}" CACHE INTERNAL "")
endfunction()

# coreintnpu_add_cocotb_verilator_model(
#   NAME <target_name>
#   HDL_TOPLEVEL <top_module>
#   VERILOG_SRCS <sv_or_v_1> [...]
#   [VLT_TPL <path_to_vlt_tpl>]
#   [DPI_SRCS <cc_1> ...]
#   [VOPTS <flag1> ...]
#   [DEPENDS <target_or_file> ...]
#   [TRACE]
#   [EXCLUDE_FROM_ALL]
#   [JOBS <n>]
#   [OUT_DIR_VAR <var>]
# )
function(coreintnpu_add_cocotb_verilator_model)
  cmake_parse_arguments(
    _RULE
    "TRACE;EXCLUDE_FROM_ALL"
    "NAME;HDL_TOPLEVEL;VLT_TPL;JOBS;OUT_DIR_VAR"
    "VERILOG_SRCS;DPI_SRCS;VOPTS;DEPENDS"
    ${ARGN}
  )

  if(NOT _RULE_NAME OR NOT _RULE_HDL_TOPLEVEL OR NOT _RULE_VERILOG_SRCS)
    message(FATAL_ERROR "coreintnpu_add_cocotb_verilator_model requires NAME, HDL_TOPLEVEL, VERILOG_SRCS")
  endif()

  if(NOT _RULE_VLT_TPL)
    set(_RULE_VLT_TPL "${CMAKE_SOURCE_DIR}/rules/default.vlt.tpl")
  endif()
  if(NOT _RULE_JOBS)
    set(_RULE_JOBS 4)
  endif()

  set(_OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/${_RULE_NAME}_build")
  set(_OUT_BIN "${_OUT_DIR}/${_RULE_HDL_TOPLEVEL}")
  set(_SCRIPT "${CMAKE_SOURCE_DIR}/cmake/cocotb_build_model.py")

  # Default SRAM backdoor DPI source (matching rules/coco_tb.bzl)
  set(_DPI_SRCS "${CMAKE_SOURCE_DIR}/hdl/verilog/sram_backdoor.cc")
  if(_RULE_DPI_SRCS)
    list(APPEND _DPI_SRCS ${_RULE_DPI_SRCS})
  endif()
  list(REMOVE_DUPLICATES _DPI_SRCS)

  set(_AR_BIN "${CMAKE_AR}")
  if(NOT _AR_BIN)
    set(_AR_BIN "ar")
  endif()

  set(_CMD
    "${Python3_EXECUTABLE}" "${_SCRIPT}"
    --verilator-bin "${COREINTNPU_VERILATOR_BIN}"
    --verilator-root "${COREINTNPU_VERILATOR_ROOT}"
    --cxx "${CMAKE_CXX_COMPILER}"
    --ar "${_AR_BIN}"
    --repo-root "${CMAKE_SOURCE_DIR}"
    --hdl-toplevel "${_RULE_HDL_TOPLEVEL}"
    --outdir "${_OUT_DIR}"
    --vlt-tpl "${_RULE_VLT_TPL}"
    --jobs "${_RULE_JOBS}"
  )
  if(_RULE_TRACE)
    list(APPEND _CMD --trace)
  endif()
  foreach(_OPT IN LISTS _RULE_VOPTS)
    list(APPEND _CMD "--vopt=${_OPT}")
  endforeach()
  foreach(_DPI IN LISTS _DPI_SRCS)
    list(APPEND _CMD "--dpi-src=${_DPI}")
  endforeach()
  foreach(_SV IN LISTS _RULE_VERILOG_SRCS)
    list(APPEND _CMD "--verilog-src=${_SV}")
  endforeach()

  add_custom_command(
    OUTPUT "${_OUT_BIN}"
    COMMAND ${_CMD}
    DEPENDS
      "${_SCRIPT}"
      "${_RULE_VLT_TPL}"
      coreintnpu_verilator_external
      ${_DPI_SRCS}
      ${_RULE_VERILOG_SRCS}
      ${_RULE_DEPENDS}
    COMMENT "[Verilator/Cocotb] Building ${_RULE_NAME} (${_RULE_HDL_TOPLEVEL})"
    VERBATIM
  )

  if(_RULE_EXCLUDE_FROM_ALL)
    add_custom_target("${_RULE_NAME}" DEPENDS "${_OUT_BIN}")
  else()
    add_custom_target("${_RULE_NAME}" ALL DEPENDS "${_OUT_BIN}")
  endif()
  set_target_properties("${_RULE_NAME}" PROPERTIES
    COREINTNPU_COCOTB_MODEL_DIR "${_OUT_DIR}"
    COREINTNPU_COCOTB_HDL_TOPLEVEL "${_RULE_HDL_TOPLEVEL}"
  )
  if(_RULE_OUT_DIR_VAR)
    set(${_RULE_OUT_DIR_VAR} "${_OUT_DIR}" PARENT_SCOPE)
  endif()
endfunction()

# coreintnpu_add_cocotb_test(
#   NAME <ctest_name>
#   MODEL <model_target>
#   TEST_MODULE <python_module_name>
#   [TESTCASE <testcase_name>]
#   [SEED <seed>]
#   [PYTHONPATH <dir1> ...]
#   [LABELS <label1> ...]
#   [NIGHTLY]
#   [TIMEOUT <seconds>]
#   [WAVES]
# )
function(coreintnpu_add_cocotb_test)
  if(NOT COREINTNPU_BUILD_TESTS)
    return()
  endif()
  cmake_parse_arguments(
    _RULE
    "WAVES;NIGHTLY"
    "NAME;MODEL;TEST_MODULE;TESTCASE;SEED;TIMEOUT"
    "PYTHONPATH;LABELS"
    ${ARGN}
  )

  if(NOT _RULE_NAME OR NOT _RULE_MODEL OR NOT _RULE_TEST_MODULE)
    message(FATAL_ERROR "coreintnpu_add_cocotb_test requires NAME, MODEL, TEST_MODULE")
  endif()

  get_target_property(_MODEL_DIR "${_RULE_MODEL}" COREINTNPU_COCOTB_MODEL_DIR)
  get_target_property(_HDL_TOP "${_RULE_MODEL}" COREINTNPU_COCOTB_HDL_TOPLEVEL)
  if(NOT _MODEL_DIR OR NOT _HDL_TOP)
    message(FATAL_ERROR "Target ${_RULE_MODEL} was not created by coreintnpu_add_cocotb_verilator_model")
  endif()

  if(NOT _RULE_TIMEOUT)
    set(_RULE_TIMEOUT 300)
  endif()

  set(_CMD
    "${Python3_EXECUTABLE}" "${CMAKE_SOURCE_DIR}/cmake/cocotb_run_test.py"
    --model-dir "${_MODEL_DIR}"
    --hdl-toplevel "${_HDL_TOP}"
    --test-module "${_RULE_TEST_MODULE}"
    --verilator-root "${COREINTNPU_VERILATOR_ROOT}"
    --runfiles-root "${CMAKE_BINARY_DIR}"
    --runfiles-root "${CMAKE_SOURCE_DIR}"
  )
  if(_RULE_TESTCASE)
    list(APPEND _CMD --testcase "${_RULE_TESTCASE}")
  endif()
  if(_RULE_SEED)
    list(APPEND _CMD --seed "${_RULE_SEED}")
  endif()
  if(_RULE_WAVES)
    list(APPEND _CMD --waves)
  endif()

  set(_PP_LIST
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${CMAKE_SOURCE_DIR}"
    "${CMAKE_SOURCE_DIR}/cmake/python_shims"
  )
  if(_RULE_PYTHONPATH)
    list(APPEND _PP_LIST ${_RULE_PYTHONPATH})
  endif()
  foreach(_P IN LISTS _PP_LIST)
    list(APPEND _CMD "--pythonpath=${_P}")
  endforeach()

  add_test(
    NAME "${_RULE_NAME}"
    COMMAND ${_CMD}
  )

  if(_RULE_NIGHTLY)
    set(_LABELS "nightly;cocotb")
  else()
    set(_LABELS "ci;cocotb")
  endif()
  if(_RULE_LABELS)
    list(APPEND _LABELS ${_RULE_LABELS})
  endif()
  set_tests_properties("${_RULE_NAME}" PROPERTIES
    LABELS "${_LABELS}"
    TIMEOUT "${_RULE_TIMEOUT}"
  )
endfunction()
