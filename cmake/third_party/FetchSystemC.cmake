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

# Builds pinned Accellera SystemC 2.3.4 into the shared cache prefix and
# exposes coreintnpu::systemc.

include(ExternalProject)

function(coreintnpu_fetch_systemc)
  cmake_parse_arguments(_ARG "" "CACHE_DIR;OUT_PREFIX_VAR" "" ${ARGN})

  if(NOT _ARG_CACHE_DIR)
    if(DEFINED COREINTNPU_DEPS_CACHE_DIR)
      set(_ARG_CACHE_DIR "${COREINTNPU_DEPS_CACHE_DIR}")
    else()
      set(_ARG_CACHE_DIR "$ENV{HOME}/.cache/coreint-cmake-deps")
    endif()
  endif()

  set(_SC_VER "2.3.4")
  set(_SC_SHA256 "bfb309485a8ad35a08ee78827d1647a451ec5455767b25136e74522a6f41e0ea")
  set(_SC_URL "https://github.com/accellera-official/systemc/archive/refs/tags/${_SC_VER}.tar.gz")

  string(SHA256 _fp_hash "${_SC_VER}|${CMAKE_CXX_COMPILER}")
  string(SUBSTRING "${_fp_hash}" 0 8 _fp_short)
  set(_PREFIX "${_ARG_CACHE_DIR}/systemc-${_SC_VER}-${_fp_short}")
  set(_INSTALL_DIR "${_PREFIX}/install")
  set(_INCLUDE_DIR "${_INSTALL_DIR}/include")
  set(_LIB_FILE "${_INSTALL_DIR}/lib/libsystemc.a")
  file(MAKE_DIRECTORY "${_INCLUDE_DIR}" "${_INSTALL_DIR}/lib")

  if(NOT TARGET coreintnpu_systemc_external)
    if(EXISTS "${_LIB_FILE}" AND EXISTS "${_INCLUDE_DIR}/systemc.h")
      message(STATUS "[CoreIntNPU SystemC] Using cached install at ${_INSTALL_DIR}")
      add_custom_target(coreintnpu_systemc_external)
    else()
      set(_DL_DIR "${_ARG_CACHE_DIR}/downloads")
      file(MAKE_DIRECTORY "${_DL_DIR}")
      set(_ARCHIVE "${_DL_DIR}/systemc-${_SC_VER}.tar.gz")
      if(NOT EXISTS "${_ARCHIVE}")
        message(STATUS "[CoreIntNPU SystemC] Downloading systemc-${_SC_VER}.tar.gz...")
        file(DOWNLOAD "${_SC_URL}" "${_ARCHIVE}"
          EXPECTED_HASH "SHA256=${_SC_SHA256}"
          SHOW_PROGRESS
          STATUS _st
        )
        list(GET _st 0 _code)
        if(NOT _code EQUAL 0)
          file(REMOVE "${_ARCHIVE}")
          message(FATAL_ERROR "[CoreIntNPU SystemC] Failed to download SystemC: ${_st}")
        endif()
      endif()

      ExternalProject_Add(coreintnpu_systemc_external
        PREFIX "${_PREFIX}"
        URL "${_ARCHIVE}"
        URL_HASH "SHA256=${_SC_SHA256}"
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
        SOURCE_DIR "${_PREFIX}/source"
        STAMP_DIR "${_PREFIX}/stamp"
        BINARY_DIR "${_PREFIX}/build"
        INSTALL_DIR "${_INSTALL_DIR}"
        CMAKE_GENERATOR "Ninja"
        CMAKE_ARGS
          -DCMAKE_BUILD_TYPE=Release
          -DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}
          -DCMAKE_CXX_COMPILER=${CMAKE_CXX_COMPILER}
          -DCMAKE_CXX_STANDARD=17
          -DCMAKE_POSITION_INDEPENDENT_CODE=ON
          -DBUILD_SHARED_LIBS=OFF
          -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
          -DCMAKE_INSTALL_LIBDIR=lib
          -DCMAKE_CXX_FLAGS=-w
        BUILD_BYPRODUCTS "${_LIB_FILE}"
        USES_TERMINAL_BUILD TRUE
      )
    endif()
  endif()

  if(NOT TARGET coreintnpu::systemc)
    add_library(coreintnpu::systemc STATIC IMPORTED GLOBAL)
    set_target_properties(coreintnpu::systemc PROPERTIES
      IMPORTED_LOCATION "${_LIB_FILE}"
      INTERFACE_INCLUDE_DIRECTORIES "${_INCLUDE_DIR}"
      INTERFACE_LINK_LIBRARIES "pthread"
    )
    add_dependencies(coreintnpu::systemc coreintnpu_systemc_external)
  endif()

  set(COREINTNPU_SYSTEMC_INCLUDE_DIR "${_INCLUDE_DIR}" CACHE PATH "SystemC include dir" FORCE)
  if(_ARG_OUT_PREFIX_VAR)
    set(${_ARG_OUT_PREFIX_VAR} "${_INSTALL_DIR}" PARENT_SCOPE)
  endif()
endfunction()
