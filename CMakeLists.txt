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

cmake_minimum_required(VERSION 3.26)

if(NOT CMAKE_C_COMPILER)
  find_program(_COREINT_C_COMPILER NAMES clang-19 clang)
  if(_COREINT_C_COMPILER)
    set(CMAKE_C_COMPILER "${_COREINT_C_COMPILER}" CACHE PATH "C compiler")
  endif()
endif()
if(NOT CMAKE_CXX_COMPILER)
  find_program(_COREINT_CXX_COMPILER NAMES clang++-19 clang++)
  if(_COREINT_CXX_COMPILER)
    set(CMAKE_CXX_COMPILER "${_COREINT_CXX_COMPILER}" CACHE PATH "C++ compiler")
  endif()
endif()

project(CoreIntNPU LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "RelWithDebInfo" CACHE STRING "Build type" FORCE)
endif()

set(COREINTNPU_DEPS_CACHE_DIR "$ENV{HOME}/.cache/coreint-cmake-deps" CACHE PATH
    "Shared cache directory for downloaded/built external dependencies")

option(COREINTNPU_BUILD_TESTS "Enable CTest targets" ON)
option(COREINTNPU_ENABLE_VERILATOR "Enable pinned Verilator v5.052 + SystemC 2.3.4" ON)
option(COREINTNPU_ENABLE_CHISEL "Enable Mill/Chisel RTL generation & ChiselSim tests" OFF)
option(COREINTNPU_ENABLE_SIMULATORS "Enable MPACT and Spike simulators" OFF)
option(COREINTNPU_ENABLE_COCOTB "Enable Cocotb verification tests" OFF)

find_package(Python3 COMPONENTS Interpreter REQUIRED)
find_package(PkgConfig QUIET)
find_package(ZLIB REQUIRED)
find_package(Threads REQUIRED)

list(APPEND CMAKE_MODULE_PATH
  "${CMAKE_CURRENT_SOURCE_DIR}/cmake"
  "${CMAKE_CURRENT_SOURCE_DIR}/cmake/third_party"
)

include(FetchCoreDeps)

if(COREINTNPU_ENABLE_VERILATOR)
  include(FetchVerilator)
  coreintnpu_fetch_verilator(COREINTNPU_HW_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
  include(Verilator)
endif()

if(COREINTNPU_ENABLE_CHISEL)
  include(Chisel)
  coreintnpu_setup_chisel()
endif()

if(COREINTNPU_ENABLE_COCOTB)
  include(Cocotb)
  coreintnpu_setup_cocotb()
endif()

include(Firmware)
coreintnpu_setup_firmware_toolchain()

if(COREINTNPU_BUILD_TESTS)
  enable_testing()
endif()

add_subdirectory(hdl/chisel)
add_subdirectory(hdl/verilog)
add_subdirectory(tests/systemc)
add_subdirectory(hw_sim)
add_subdirectory(tests/verilator_sim)
add_subdirectory(examples)
add_subdirectory(sw/coreintnpu_sim)
add_subdirectory(sw/opt/litert-micro)
add_subdirectory(sw/utils/nexus_loader)
add_subdirectory(utils)
add_subdirectory(rules)
add_subdirectory(tests/isg)
add_subdirectory(coreintnpu_test_utils)
add_subdirectory(fpga)
add_subdirectory(synthesis/rvv_core_mini/asap7)
add_subdirectory(tests/cocotb/coreintnpu_dv)

include(EdaWrappers)
coreintnpu_register_eda_wrappers()
