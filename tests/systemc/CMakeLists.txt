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

if(NOT COREINTNPU_ENABLE_VERILATOR)
  return()
endif()

add_library(systemc_xbar INTERFACE)
target_include_directories(systemc_xbar INTERFACE "${CMAKE_SOURCE_DIR}")

add_library(instruction_trace STATIC
  instruction_trace.cc
  instruction_trace.h
)
target_include_directories(instruction_trace PUBLIC "${CMAKE_SOURCE_DIR}")
