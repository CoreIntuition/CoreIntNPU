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

coreintnpu_add_firmware_binary(
  NAME coreintnpu_v2_hello_world_add_floats
  SRCS hello_world_add_floats.cc
  OUT_ELF_VAR _HELLO_FLOATS_ELF
)

coreintnpu_add_firmware_binary(
  NAME coreintnpu_v2_hello_world_add_floats_highmem
  SRCS hello_world_add_floats.cc
  ITCM_KB 1024
  DTCM_KB 1024
)

coreintnpu_add_firmware_binary(
  NAME coreintnpu_v2_rvv_add_intrinsic
  SRCS rvv_add_intrinsic.cc
)

if(COREINTNPU_BUILD_TESTS AND TARGET core_mini_axi_sim)
  add_test(
    NAME "examples/coreintnpu_v2_hello_world_add_floats_sim_test"
    COMMAND $<TARGET_FILE:core_mini_axi_sim> --binary "${_HELLO_FLOATS_ELF}"
  )
  set_tests_properties("examples/coreintnpu_v2_hello_world_add_floats_sim_test" PROPERTIES
    LABELS "ci;verilator;firmware;examples"
    PASS_REGULAR_EXPRESSION "Simulation stopped by user"
    TIMEOUT 120
  )
endif()
