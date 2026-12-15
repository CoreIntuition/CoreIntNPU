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

add_library(fst_query_lib STATIC
  fst_query.cc
)
set_target_properties(fst_query_lib PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
)
target_include_directories(fst_query_lib PUBLIC
  "${CMAKE_SOURCE_DIR}"
  "${CMAKE_CURRENT_SOURCE_DIR}"
)
target_link_libraries(fst_query_lib PUBLIC
  coreintnpu::verilator_runtime
  absl::flags_usage
  absl::status
  absl::statusor
  re2::re2
  ZLIB::ZLIB
  lz4
  dl
)

add_executable(fst_query
  main.cc
)
set_target_properties(fst_query PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
)
target_link_libraries(fst_query PRIVATE
  fst_query_lib
  absl::flags
  absl::flags_config
  absl::flags_parse
  absl::flags_usage
  absl::strings
)

if(COREINTNPU_BUILD_TESTS AND TARGET core_mini_axi_sim)
  coreintnpu_add_firmware_binary(
    NAME tests_cocotb_math
    SRCS "${CMAKE_SOURCE_DIR}/tests/cocotb/math.cc"
    OUT_DIR "${CMAKE_BINARY_DIR}/tests/cocotb"
  )
  # Provide math.elf at tests/cocotb/math.elf for fst_query_test's FindRunfile
  add_custom_command(
    OUTPUT "${CMAKE_BINARY_DIR}/tests/cocotb/math.elf"
    COMMAND ${CMAKE_COMMAND} -E copy
      "${CMAKE_BINARY_DIR}/tests/cocotb/tests_cocotb_math.elf"
      "${CMAKE_BINARY_DIR}/tests/cocotb/math.elf"
    DEPENDS tests_cocotb_math_fw
  )
  add_custom_target(tests_cocotb_math_elf ALL DEPENDS "${CMAKE_BINARY_DIR}/tests/cocotb/math.elf")

  add_executable(fst_query_test fst_query_test.cc)
  set_target_properties(fst_query_test PROPERTIES
    CXX_STANDARD 20
    CXX_STANDARD_REQUIRED ON
    CXX_SCAN_FOR_MODULES OFF
  )
  target_link_libraries(fst_query_test PRIVATE
    fst_query_lib
    absl::strings
    GTest::gtest_main
    re2::re2
    coreintnpu::verilator_runtime
  )
  add_dependencies(fst_query_test core_mini_axi_sim tests_cocotb_math_elf)

  add_test(
    NAME "utils/fst_query/fst_query_test"
    COMMAND $<TARGET_FILE:fst_query_test>
  )
  set_tests_properties("utils/fst_query/fst_query_test" PROPERTIES
    LABELS "ci;verilator;utils/fst_query"
    ENVIRONMENT "TEST_SRCDIR=${CMAKE_BINARY_DIR}"
    TIMEOUT 180
  )
endif()
