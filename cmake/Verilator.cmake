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

# CMake rule coreintnpu_add_verilator_library() mirroring rules/verilator.bzl.

include_guard(GLOBAL)
include(CMakeParseArguments)

# coreintnpu_add_verilator_library(
#   NAME <target_name>
#   MODULE_TOP <top_module>
#   SRCS <sv_or_v_1> [...]
#   [SYSTEMC]
#   [TRACE]
#   [VOPTS <flag1> ...]
#   [COPTS <flag1> ...]
#   [DEPENDS <cmake_target_or_file> ...]
# )
function(coreintnpu_add_verilator_library)
  cmake_parse_arguments(
    _RULE
    "SYSTEMC;TRACE"
    "NAME;MODULE_TOP"
    "SRCS;VOPTS;COPTS;DEPENDS"
    ${ARGN}
  )

  if(NOT _RULE_NAME OR NOT _RULE_MODULE_TOP OR NOT _RULE_SRCS)
    message(FATAL_ERROR "coreintnpu_add_verilator_library requires NAME, MODULE_TOP, SRCS")
  endif()

  set(_PREFIX "V${_RULE_MODULE_TOP}")
  set(_GEN_DIR "${CMAKE_CURRENT_BINARY_DIR}/${_RULE_NAME}_vlt")
  set(_OUT_LIB "${CMAKE_CURRENT_BINARY_DIR}/lib${_RULE_NAME}.a")
  file(MAKE_DIRECTORY "${_GEN_DIR}")

  set(_SCRIPT "${CMAKE_SOURCE_DIR}/cmake/verilator_build_lib.py")
  set(_CMD
    "${Python3_EXECUTABLE}" "${_SCRIPT}"
    --verilator-bin "${COREINTNPU_VERILATOR_BIN}"
    --verilator-root "${COREINTNPU_VERILATOR_ROOT}"
    --cxx "${CMAKE_CXX_COMPILER}"
    --module-top "${_RULE_MODULE_TOP}"
    --prefix "${_PREFIX}"
    --gen-dir "${_GEN_DIR}"
    --out-lib "${_OUT_LIB}"
    --repo-root "${CMAKE_SOURCE_DIR}"
  )
  if(_RULE_SYSTEMC)
    list(APPEND _CMD --systemc --systemc-inc "${COREINTNPU_SYSTEMC_INCLUDE_DIR}")
  endif()
  if(_RULE_TRACE)
    list(APPEND _CMD --trace)
  endif()
  foreach(_OPT IN LISTS _RULE_VOPTS)
    list(APPEND _CMD "--vopt=${_OPT}")
  endforeach()
  foreach(_OPT IN LISTS _RULE_COPTS)
    list(APPEND _CMD "--copt=${_OPT}")
  endforeach()
  foreach(_SRC IN LISTS _RULE_SRCS)
    list(APPEND _CMD "--src=${_SRC}")
  endforeach()

  add_custom_command(
    OUTPUT "${_OUT_LIB}"
    COMMAND ${_CMD}
    DEPENDS
      "${_SCRIPT}"
      coreintnpu_verilator_external
      ${_RULE_SRCS}
      ${_RULE_DEPENDS}
    COMMENT "[Verilator] Building ${_RULE_NAME} (${_RULE_MODULE_TOP})"
    VERBATIM
  )

  add_custom_target("${_RULE_NAME}_build" DEPENDS "${_OUT_LIB}")

  add_library("${_RULE_NAME}" STATIC IMPORTED GLOBAL)
  if(_RULE_SYSTEMC)
    set(_RT_LIB coreintnpu::verilator_lib)
    set(_DEFS "VM_SC")
  else()
    set(_RT_LIB coreintnpu::verilator_runtime)
    set(_DEFS "")
  endif()
  if(_RULE_TRACE)
    list(APPEND _DEFS "VM_TRACE" "VM_TRACE_FST")
  endif()

  set_target_properties("${_RULE_NAME}" PROPERTIES
    IMPORTED_LOCATION "${_OUT_LIB}"
    INTERFACE_INCLUDE_DIRECTORIES "${_GEN_DIR}"
    INTERFACE_LINK_LIBRARIES "${_RT_LIB}"
    INTERFACE_COMPILE_DEFINITIONS "${_DEFS}"
  )
  add_dependencies("${_RULE_NAME}" "${_RULE_NAME}_build")
endfunction()
