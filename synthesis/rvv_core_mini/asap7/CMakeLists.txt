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

set(_SYNTH_ENV
  "PYTHONPATH=${CMAKE_SOURCE_DIR}:${CMAKE_CURRENT_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims"
)

add_test(
  NAME "synthesis/rvv_core_mini/asap7/flow_scripts_test"
  COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/flow_scripts_test.py"
  WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
)
set_tests_properties("synthesis/rvv_core_mini/asap7/flow_scripts_test" PROPERTIES
  LABELS "ci;python;synthesis"
  ENVIRONMENT "${_SYNTH_ENV}"
  TIMEOUT 120
)

if(COREINTNPU_ENABLE_CHISEL)
  add_test(
    NAME "synthesis/rvv_core_mini/asap7/synthesis_partition_map_drift_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/synthesis_partition_map_drift_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("synthesis/rvv_core_mini/asap7/synthesis_partition_map_drift_test" PROPERTIES
    LABELS "ci;python;synthesis;chisel"
    ENVIRONMENT
      "${_SYNTH_ENV};RTL_NETLIST=${COREINTNPU_RVV_CORE_MINI_AXI_PROD_SV}"
    TIMEOUT 120
  )
endif()
