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

if(NOT COREINTNPU_BUILD_TESTS)
  return()
endif()

set(_PY_PATH "${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims")
if(COREINTNPU_ENABLE_SIMULATORS)
  set(_PY_PATH "${COREINTNPU_V2_SIM_PYBIND_DIR}:${CMAKE_SOURCE_DIR}/sw/coreintnpu_sim:${_PY_PATH}")
endif()

set(_TEST_ENV
  "PYTHONPATH=${_PY_PATH}"
  "COREINTNPU_RUNFILES_ROOTS=${CMAKE_BINARY_DIR}:${CMAKE_SOURCE_DIR}"
)

foreach(_tname
  spi_master_unit_test
  core_mini_axi_interface_unit_test
)
  add_test(
    NAME "coreintnpu_test_utils/${_tname}"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/${_tname}.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("coreintnpu_test_utils/${_tname}" PROPERTIES
    LABELS "ci;python;coreintnpu_test_utils"
    ENVIRONMENT "${_TEST_ENV}"
    TIMEOUT 120
  )
endforeach()

# Register core_mini_axi_pyocd_gdbserver_test when optional 'pyocd' package is installed.
execute_process(
  COMMAND "${Python3_EXECUTABLE}" -c "import pyocd"
  RESULT_VARIABLE _PYOCD_RC
  OUTPUT_QUIET
  ERROR_QUIET
)
if(_PYOCD_RC EQUAL 0)
  add_test(
    NAME "coreintnpu_test_utils/core_mini_axi_pyocd_gdbserver_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/core_mini_axi_pyocd_gdbserver_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("coreintnpu_test_utils/core_mini_axi_pyocd_gdbserver_test" PROPERTIES
    LABELS "ci;python;coreintnpu_test_utils"
    ENVIRONMENT "${_TEST_ENV}"
    TIMEOUT 120
  )
else()
  message(STATUS "[CoreIntNPU] Optional Python package 'pyocd' not found; skipping core_mini_axi_pyocd_gdbserver_test")
endif()

if(COREINTNPU_ENABLE_SIMULATORS)
  add_test(
    NAME "coreintnpu_test_utils/sim_backends/sim_backends_unit_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/sim_backends/sim_backends_unit_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("coreintnpu_test_utils/sim_backends/sim_backends_unit_test" PROPERTIES
    LABELS "ci;python;coreintnpu_test_utils;sim"
    ENVIRONMENT "${_TEST_ENV}"
    TIMEOUT 120
  )
endif()
