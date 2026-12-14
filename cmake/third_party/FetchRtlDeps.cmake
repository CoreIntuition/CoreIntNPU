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

include_guard(GLOBAL)

function(coreintnpu_fetch_rtl_deps)
  set(_VARS_FILE "${CMAKE_BINARY_DIR}/rtl_deps_vars.cmake")
  set(_RES_DIR "${CMAKE_BINARY_DIR}/chisel_resources")
  execute_process(
    COMMAND "${Python3_EXECUTABLE}"
      "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/fetch_rtl_deps.py"
      --repo-root "${CMAKE_SOURCE_DIR}"
      --cache-dir "${COREINTNPU_DEPS_CACHE_DIR}"
      --resources-dir "${_RES_DIR}"
      --out-cmake-vars "${_VARS_FILE}"
    RESULT_VARIABLE _RES
  )
  if(NOT _RES EQUAL 0)
    message(FATAL_ERROR "fetch_rtl_deps.py failed with exit code ${_RES}")
  endif()
  include("${_VARS_FILE}")
  set(COREINTNPU_FIRTOOL_DIR "${COREINTNPU_FIRTOOL_DIR}" PARENT_SCOPE)
  set(COREINTNPU_FIRTOOL_BIN "${COREINTNPU_FIRTOOL_BIN}" PARENT_SCOPE)
  set(COREINTNPU_FIRTOOL_REAL_BIN "${COREINTNPU_FIRTOOL_REAL_BIN}" PARENT_SCOPE)
  set(COREINTNPU_COMMON_CELLS_DIR "${COREINTNPU_COMMON_CELLS_DIR}" PARENT_SCOPE)
  set(COREINTNPU_CVFPU_DIR "${COREINTNPU_CVFPU_DIR}" PARENT_SCOPE)
  set(COREINTNPU_FPU_DIV_SQRT_MVP_DIR "${COREINTNPU_FPU_DIV_SQRT_MVP_DIR}" PARENT_SCOPE)
  set(COREINTNPU_RVVI_DIR "${COREINTNPU_RVVI_DIR}" PARENT_SCOPE)
  set(COREINTNPU_ASYNCQUEUE_SRC_DIR "${COREINTNPU_ASYNCQUEUE_SRC_DIR}" PARENT_SCOPE)
  set(COREINTNPU_CHISEL_RESOURCES_DIR "${COREINTNPU_CHISEL_RESOURCES_DIR}" PARENT_SCOPE)
  set(COREINTNPU_LIBSYSTEMCTLM_SOC_DIR "${COREINTNPU_LIBSYSTEMCTLM_SOC_DIR}" PARENT_SCOPE)
endfunction()
