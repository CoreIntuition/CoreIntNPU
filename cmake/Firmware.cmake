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

# Bare-metal RV32IMFV firmware compilation rules mirroring rules/coreintnpu_v2.bzl
# and rules/linker.bzl. Host compiler flags are strictly isolated.

include_guard(GLOBAL)
include(CMakeParseArguments)
include("${CMAKE_CURRENT_LIST_DIR}/third_party/FetchRV32Toolchain.cmake")

function(coreintnpu_setup_firmware_toolchain)
  coreintnpu_fetch_rv32_toolchain()

  set(_ARCH_FLAGS
    -march=rv32imf_zve32f_zicsr_zifencei_zbb_zfbfmin_zvfbfmin_zvfbfwma
    -mabi=ilp32
    -mcmodel=medany
    -O3
    -ffunction-sections
    -fdata-sections
  )
  set(_CRT_SRC_DIR "${CMAKE_SOURCE_DIR}/toolchain/crt")
  set(_CRT_BIN_DIR "${CMAKE_BINARY_DIR}/firmware_crt")
  file(MAKE_DIRECTORY "${_CRT_BIN_DIR}")

  # Build standard CRT (with -DSKIP_HTIF_SYMBOLS) and semihosting CRT
  function(_build_crt_archive archive_name extra_define gloss_src extra_srcs)
    set(_OBJS "")
    set(_ALL_SRCS
      "${_CRT_SRC_DIR}/crt.S"
      "${_CRT_SRC_DIR}/coreintnpu_start.S"
      "${_CRT_SRC_DIR}/coreintnpu_exceptions.cc"
      "${_CRT_SRC_DIR}/${gloss_src}"
      ${extra_srcs}
    )
    foreach(_SRC IN LISTS _ALL_SRCS)
      get_filename_component(_BASE "${_SRC}" NAME)
      set(_OBJ "${_CRT_BIN_DIR}/${archive_name}_${_BASE}.o")
      if(_SRC MATCHES "\\.cc$")
        set(_CC "${COREINTNPU_RV32_GXX}")
        set(_LANG_FLAGS -std=c++17 -fno-rtti -fno-exceptions)
      else()
        set(_CC "${COREINTNPU_RV32_GCC}")
        set(_LANG_FLAGS "")
      endif()
      set(_DEF_FLAGS "")
      if(extra_define)
        list(APPEND _DEF_FLAGS "${extra_define}")
      endif()
      add_custom_command(
        OUTPUT "${_OBJ}"
        COMMAND "${_CC}" ${_ARCH_FLAGS} ${_LANG_FLAGS} ${_DEF_FLAGS}
          "-I${CMAKE_SOURCE_DIR}" -c "${_SRC}" -o "${_OBJ}"
        DEPENDS "${_SRC}"
        COMMENT "[RV32 CRT] Compiling ${_BASE} for ${archive_name}"
        VERBATIM
      )
      list(APPEND _OBJS "${_OBJ}")
    endforeach()

    set(_LIB "${_CRT_BIN_DIR}/lib${archive_name}.a")
    add_custom_command(
      OUTPUT "${_LIB}"
      COMMAND ${CMAKE_COMMAND} -E rm -f "${_LIB}"
      COMMAND "${COREINTNPU_RV32_AR}" rcs "${_LIB}" ${_OBJS}
      DEPENDS ${_OBJS}
      COMMENT "[RV32 CRT] Archiving lib${archive_name}.a"
      VERBATIM
    )
    add_custom_target("${archive_name}" DEPENDS "${_LIB}")
    set("COREINTNPU_${archive_name}_LIB" "${_LIB}" CACHE INTERNAL "")
  endfunction()

  _build_crt_archive(coreintnpu_fw_crt "-DSKIP_HTIF_SYMBOLS" "coreintnpu_gloss.cc" "${_CRT_SRC_DIR}/cxx_guards.cc")
  _build_crt_archive(coreintnpu_fw_crt_semihosting "" "coreintnpu_htif_gloss.cc" "")
endfunction()

# coreintnpu_generate_linker_script(
#   OUT <output_ld_path>
#   [ITCM_KB 8] [DTCM_KB 32] [STACK_BYTES 128] [HEAP_SIZE ""] [HEAP_LOCATION "DTCM"]
# )
function(coreintnpu_generate_linker_script)
  cmake_parse_arguments(_RULE "" "OUT;ITCM_KB;DTCM_KB;STACK_BYTES;HEAP_SIZE;HEAP_LOCATION" "" ${ARGN})
  if(NOT _RULE_ITCM_KB)
    set(_RULE_ITCM_KB 8)
  endif()
  if(NOT _RULE_DTCM_KB)
    set(_RULE_DTCM_KB 32)
  endif()
  if(NOT _RULE_STACK_BYTES)
    set(_RULE_STACK_BYTES 128)
  endif()
  if(NOT _RULE_HEAP_LOCATION)
    set(_RULE_HEAP_LOCATION "DTCM")
  endif()

  if(_RULE_ITCM_KB EQUAL 8 AND _RULE_DTCM_KB EQUAL 32)
    set(_DTCM_ORIGIN "0x00010000")
  else()
    set(_DTCM_ORIGIN "0x00100000")
  endif()

  if("${_RULE_HEAP_LOCATION}" STREQUAL "DTCM" AND ("${_RULE_HEAP_SIZE}" STREQUAL "" OR "${_RULE_HEAP_SIZE}" STREQUAL "MAX"))
    set(_HEAP_SIZE_SPEC ". = ORIGIN(DTCM) + LENGTH(DTCM) - STACK_SIZE;")
    set(_STACK_START_SPEC "")
  else()
    if("${_RULE_HEAP_SIZE}" STREQUAL "")
      set(_HS "1K")
    else()
      set(_HS "${_RULE_HEAP_SIZE}")
    endif()
    set(_HEAP_SIZE_SPEC ". += ${_HS};")
    set(_STACK_START_SPEC ". = ORIGIN(DTCM) + LENGTH(DTCM) - STACK_SIZE;")
  endif()

  file(READ "${CMAKE_SOURCE_DIR}/toolchain/coreintnpu_tcm.ld.tpl" _SCRIPT)
  string(REPLACE "@@ITCM_LENGTH@@" "${_RULE_ITCM_KB}" _SCRIPT "${_SCRIPT}")
  string(REPLACE "@@DTCM_LENGTH@@" "${_RULE_DTCM_KB}" _SCRIPT "${_SCRIPT}")
  string(REPLACE "@@DTCM_ORIGIN@@" "${_DTCM_ORIGIN}" _SCRIPT "${_SCRIPT}")
  string(REPLACE "@@STACK_SIZE@@" "${_RULE_STACK_BYTES}" _SCRIPT "${_SCRIPT}")
  string(REPLACE "@@HEAP_LOCATION@@" "${_RULE_HEAP_LOCATION}" _SCRIPT "${_SCRIPT}")
  string(REPLACE "@@HEAP_SIZE_SPEC@@" "${_HEAP_SIZE_SPEC}" _SCRIPT "${_SCRIPT}")
  string(REPLACE "@@STACK_START_SPEC@@" "${_STACK_START_SPEC}" _SCRIPT "${_SCRIPT}")

  get_filename_component(_OUT_DIR "${_RULE_OUT}" DIRECTORY)
  file(MAKE_DIRECTORY "${_OUT_DIR}")
  set(_WRITE_LD TRUE)
  if(EXISTS "${_RULE_OUT}")
    file(READ "${_RULE_OUT}" _EXISTING_SCRIPT)
    if("${_EXISTING_SCRIPT}" STREQUAL "${_SCRIPT}")
      set(_WRITE_LD FALSE)
    endif()
  endif()
  if(_WRITE_LD)
    file(WRITE "${_RULE_OUT}" "${_SCRIPT}")
  endif()
endfunction()

# coreintnpu_add_firmware_binary(
#   NAME <target_name>
#   SRCS <src1> [...]
#   [OUT_DIR <dir>]
#   [ITCM_KB 8] [DTCM_KB 32] [STACK_BYTES 128] [HEAP_SIZE ""] [HEAP_LOCATION "DTCM"]
#   [SEMIHOSTING]
#   [EXCLUDE_FROM_ALL]
#   [COPTS <flag1> ...]
#   [INCLUDES <dir1> ...]
#   [DEPENDS <dep1> ...]
#   [OUT_ELF_VAR <var>]
# )
function(coreintnpu_add_firmware_binary)
  cmake_parse_arguments(
    _RULE
    "SEMIHOSTING;EXCLUDE_FROM_ALL"
    "NAME;OUT_DIR;ITCM_KB;DTCM_KB;STACK_BYTES;HEAP_SIZE;HEAP_LOCATION;OUT_ELF_VAR"
    "SRCS;COPTS;INCLUDES;DEPENDS;OBJECTS"
    ${ARGN}
  )

  if(NOT _RULE_NAME OR NOT _RULE_SRCS)
    message(FATAL_ERROR "coreintnpu_add_firmware_binary requires NAME and SRCS")
  endif()
  if(NOT _RULE_OUT_DIR)
    set(_RULE_OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}")
  endif()

  set(_LD_FILE "${_RULE_OUT_DIR}/${_RULE_NAME}.ld")
  coreintnpu_generate_linker_script(
    OUT "${_LD_FILE}"
    ITCM_KB "${_RULE_ITCM_KB}"
    DTCM_KB "${_RULE_DTCM_KB}"
    STACK_BYTES "${_RULE_STACK_BYTES}"
    HEAP_SIZE "${_RULE_HEAP_SIZE}"
    HEAP_LOCATION "${_RULE_HEAP_LOCATION}"
  )

  set(_ARCH_FLAGS
    -march=rv32imf_zve32f_zicsr_zifencei_zbb_zfbfmin_zvfbfmin_zvfbfwma
    -mabi=ilp32
    -mcmodel=medany
    -O3
    -ffunction-sections
    -fdata-sections
  )

  set(_INC_FLAGS "-I${CMAKE_SOURCE_DIR}")
  foreach(_INC IN LISTS _RULE_INCLUDES)
    list(APPEND _INC_FLAGS "-I${_INC}")
  endforeach()

  set(_OBJS "")
  set(_IDX 0)
  foreach(_SRC IN LISTS _RULE_SRCS)
    if(IS_ABSOLUTE "${_SRC}")
      set(_SRC_ABS "${_SRC}")
    else()
      set(_SRC_ABS "${CMAKE_CURRENT_SOURCE_DIR}/${_SRC}")
    endif()
    get_filename_component(_BASE "${_SRC_ABS}" NAME)
    set(_OBJ "${_RULE_OUT_DIR}/${_RULE_NAME}_${_IDX}_${_BASE}.o")
    math(EXPR _IDX "${_IDX} + 1")

    if(_SRC_ABS MATCHES "\\.(cc|cpp|cxx)$")
      set(_CC "${COREINTNPU_RV32_GXX}")
      set(_LANG_FLAGS -std=c++17 -fno-rtti -fno-exceptions)
    else()
      set(_CC "${COREINTNPU_RV32_GCC}")
      set(_LANG_FLAGS "")
    endif()

    add_custom_command(
      OUTPUT "${_OBJ}"
      COMMAND "${_CC}" ${_ARCH_FLAGS} ${_LANG_FLAGS} ${_INC_FLAGS} ${_RULE_COPTS}
        -c "${_SRC_ABS}" -o "${_OBJ}"
      DEPENDS "${_SRC_ABS}" ${_RULE_DEPENDS}
      COMMENT "[RV32 FW] Compiling ${_BASE} for ${_RULE_NAME}"
      VERBATIM
    )
    list(APPEND _OBJS "${_OBJ}")
  endforeach()

  if(_RULE_SEMIHOSTING)
    set(_CRT_TARGET coreintnpu_fw_crt_semihosting)
    set(_CRT_LIB "${COREINTNPU_coreintnpu_fw_crt_semihosting_LIB}")
    set(_SPEC_FLAGS --specs=htif_nano.specs -lsemihost)
  else()
    set(_CRT_TARGET coreintnpu_fw_crt)
    set(_CRT_LIB "${COREINTNPU_coreintnpu_fw_crt_LIB}")
    set(_SPEC_FLAGS --specs=nano.specs -nostartfiles)
  endif()

  set(_ELF "${_RULE_OUT_DIR}/${_RULE_NAME}.elf")
  set(_BIN "${_RULE_OUT_DIR}/${_RULE_NAME}.bin")

  add_custom_command(
    OUTPUT "${_ELF}" "${_BIN}"
    COMMAND "${COREINTNPU_RV32_GXX}"
      -march=rv32imf_zve32f_zicsr_zifencei_zbb_zfbfmin_zvfbfmin_zvfbfwma
      -mabi=ilp32
      -mcmodel=medany
      -nostdlib
      -Wl,--gc-sections
      "-Wl,-T,${_LD_FILE}"
      ${_OBJS} ${_RULE_OBJECTS}
      -Wl,--whole-archive "${_CRT_LIB}" -Wl,--no-whole-archive
      ${_SPEC_FLAGS}
      -Wl,--start-group -lstdc++ -lm -lc -lgcc -Wl,--end-group
      -o "${_ELF}"
    COMMAND "${COREINTNPU_RV32_OBJCOPY}" -O binary "${_ELF}" "${_BIN}"
    DEPENDS ${_OBJS} ${_RULE_OBJECTS} "${_CRT_TARGET}" "${_CRT_LIB}" "${_LD_FILE}"
    COMMENT "[RV32 FW] Linking ${_RULE_NAME}.elf"
    VERBATIM
  )

  if(_RULE_EXCLUDE_FROM_ALL)
    add_custom_target("${_RULE_NAME}_fw" DEPENDS "${_ELF}" "${_BIN}")
  else()
    add_custom_target("${_RULE_NAME}_fw" ALL DEPENDS "${_ELF}" "${_BIN}")
  endif()

  if(_RULE_OUT_ELF_VAR)
    set(${_RULE_OUT_ELF_VAR} "${_ELF}" PARENT_SCOPE)
  endif()
endfunction()
