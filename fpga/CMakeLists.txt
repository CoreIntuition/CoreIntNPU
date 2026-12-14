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

if(COREINTNPU_BUILD_TESTS)
  set(_FPGA_ENV
    "PYTHONPATH=${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims"
    "COREINTNPU_RUNFILES_ROOTS=${CMAKE_BINARY_DIR}:${CMAKE_SOURCE_DIR}"
  )

  add_test(
    NAME "fpga/flash_tool_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/sw/flash_tool_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("fpga/flash_tool_test" PROPERTIES
    LABELS "ci;python;fpga"
    ENVIRONMENT "${_FPGA_ENV}"
    TIMEOUT 120
  )

  add_test(
    NAME "fpga/check_pins_unit_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/check_pins_unit_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("fpga/check_pins_unit_test" PROPERTIES
    LABELS "ci;python;fpga"
    ENVIRONMENT "${_FPGA_ENV}"
    TIMEOUT 120
  )

  set(_CHECK_PINS_ARGS
    --xdc "${CMAKE_CURRENT_SOURCE_DIR}/pins_nexus.xdc"
  )
  if(EXISTS "${CMAKE_SOURCE_DIR}/internal/fpga/ip/ddr4/pins_ddr.xdc")
    list(APPEND _CHECK_PINS_ARGS --xdc "${CMAKE_SOURCE_DIR}/internal/fpga/ip/ddr4/pins_ddr.xdc")
  endif()
  list(APPEND _CHECK_PINS_ARGS --sv "${CMAKE_CURRENT_SOURCE_DIR}/rtl/chip_nexus.sv")

  add_test(
    NAME "fpga/check_pins_test"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/check_pins.py" ${_CHECK_PINS_ARGS}
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("fpga/check_pins_test" PROPERTIES
    LABELS "ci;python;fpga"
    ENVIRONMENT "${_FPGA_ENV}"
    TIMEOUT 120
  )
endif()

add_subdirectory(eco)
