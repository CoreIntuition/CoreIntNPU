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

# Mill + Chisel SystemVerilog generation and ChiselSim test helpers.

include_guard(GLOBAL)
include(CMakeParseArguments)
include("${CMAKE_CURRENT_LIST_DIR}/third_party/FetchRtlDeps.cmake")

function(coreintnpu_setup_chisel)
  coreintnpu_fetch_rtl_deps()

  # Match Bazel's non-stamped default (40 'f's) unless COREINTNPU_STAMP=ON or
  # COREINTNPU_SCM_REVISION is explicitly provided.
  option(COREINTNPU_STAMP "Embed current git HEAD SHA1 in CoreIntNPUScmInfo" OFF)
  if(NOT DEFINED COREINTNPU_SCM_REVISION OR "${COREINTNPU_SCM_REVISION}" STREQUAL "")
    set(_GIT_REV "ffffffffffffffffffffffffffffffffffffffff")
    if(COREINTNPU_STAMP)
      execute_process(
        COMMAND git rev-parse HEAD
        WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
        OUTPUT_VARIABLE _STAMP_REV
        OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE _GIT_RC
      )
      if(_GIT_RC EQUAL 0 AND NOT "${_STAMP_REV}" STREQUAL "")
        set(_GIT_REV "${_STAMP_REV}")
      endif()
    endif()
    set(COREINTNPU_SCM_REVISION "${_GIT_REV}" CACHE STRING "Git SHA1 embedded in CoreIntNPUScmInfo")
  endif()

  set(_RUN_CP_FILE "${CMAKE_BINARY_DIR}/chisel_run_classpath.txt")
  set(_TEST_CP_FILE "${CMAKE_BINARY_DIR}/chisel_test_classpath.txt")
  set(_HERM_CP_FILE "${CMAKE_BINARY_DIR}/chisel_hermeticity_test_stamp.txt")

  # The emitter embeds these resources in the generated SystemVerilog.
  file(GLOB_RECURSE _CHISEL_RTL_SRCS CONFIGURE_DEPENDS
    "${CMAKE_SOURCE_DIR}/hdl/verilog/rvv/*.sv"
    "${CMAKE_SOURCE_DIR}/hdl/verilog/rvv/*.svh"
    "${CMAKE_SOURCE_DIR}/hdl/verilog/Sram.v"
  )
  file(GLOB_RECURSE _CHISEL_SCALA_SRCS CONFIGURE_DEPENDS
    "${CMAKE_SOURCE_DIR}/hdl/chisel/src/*.scala"
    "${CMAKE_SOURCE_DIR}/rules/chisel_hermeticity/*.scala"
    "${CMAKE_SOURCE_DIR}/rules/chisel_hermeticity/scalac-plugin.xml"
    "${CMAKE_SOURCE_DIR}/rules/chisel_lint/*.scala"
    "${CMAKE_SOURCE_DIR}/rules/chisel_lint/scalac-plugin.xml"
  )

  # Compile main Chisel RTL via Mill once and emit classpath for parallel Ninja invocations.
  add_custom_command(
    OUTPUT "${_RUN_CP_FILE}"
    COMMAND ${CMAKE_COMMAND} -E env
      "COREINTNPU_DEPS_CACHE_DIR=${COREINTNPU_DEPS_CACHE_DIR}"
      "COREINTNPU_ASYNCQUEUE_SRC_DIR=${COREINTNPU_ASYNCQUEUE_SRC_DIR}"
      "COREINTNPU_CHISEL_RESOURCES_DIR=${COREINTNPU_CHISEL_RESOURCES_DIR}"
      "COREINTNPU_SCM_REVISION=${COREINTNPU_SCM_REVISION}"
      "TZ=UTC"
      "LC_ALL=C.UTF-8"
      "${CMAKE_SOURCE_DIR}/mill" --no-server
      coreintnpu.writeRunClasspath --outPath "${_RUN_CP_FILE}"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    DEPENDS
      "${CMAKE_SOURCE_DIR}/build.mill"
      "${CMAKE_SOURCE_DIR}/mill"
      ${_CHISEL_SCALA_SRCS}
      ${_CHISEL_RTL_SRCS}
    COMMENT "[Mill/Chisel] Compiling Chisel RTL and exporting run classpath"
    VERBATIM
  )
  add_custom_target(coreintnpu_chisel_compile DEPENDS "${_RUN_CP_FILE}")

  # Compile ScalaTest/ChiselSim tests via Mill once and export test classpath.
  add_custom_command(
    OUTPUT "${_TEST_CP_FILE}"
    COMMAND ${CMAKE_COMMAND} -E env
      "COREINTNPU_DEPS_CACHE_DIR=${COREINTNPU_DEPS_CACHE_DIR}"
      "COREINTNPU_ASYNCQUEUE_SRC_DIR=${COREINTNPU_ASYNCQUEUE_SRC_DIR}"
      "COREINTNPU_CHISEL_RESOURCES_DIR=${COREINTNPU_CHISEL_RESOURCES_DIR}"
      "COREINTNPU_SCM_REVISION=${COREINTNPU_SCM_REVISION}"
      "TZ=UTC"
      "LC_ALL=C.UTF-8"
      "${CMAKE_SOURCE_DIR}/mill" --no-server
      coreintnpu.test.writeTestClasspath --outPath "${_TEST_CP_FILE}"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    DEPENDS
      "${CMAKE_SOURCE_DIR}/build.mill"
      "${CMAKE_SOURCE_DIR}/mill"
      ${_CHISEL_SCALA_SRCS}
      ${_CHISEL_RTL_SRCS}
    COMMENT "[Mill/Chisel] Compiling ChiselSim ScalaTest suite"
    VERBATIM
  )
  if(COREINTNPU_BUILD_TESTS)
    add_custom_target(coreintnpu_chisel_test_compile ALL DEPENDS "${_TEST_CP_FILE}")
  else()
    add_custom_target(coreintnpu_chisel_test_compile DEPENDS "${_TEST_CP_FILE}")
  endif()

  # Deterministic Chisel emitter wrapper script
  set(_EMIT_WRAPPER "${CMAKE_BINARY_DIR}/chisel_emit.sh")
  file(WRITE "${_EMIT_WRAPPER}" "#!/usr/bin/env bash
set -euo pipefail
EMIT_CLASS=\"\$1\"
TARGET_DIR=\"\$2\"
shift 2
mkdir -p \"\${TARGET_DIR}\"
export CHISEL_FIRTOOL_PATH=\"${COREINTNPU_FIRTOOL_DIR}\"
export TZ=UTC
export LC_ALL=C.UTF-8
CP=\"\$(cat \"${_RUN_CP_FILE}\")\"
exec java \\
  -XX:ActiveProcessorCount=2 \\
  -XX:CICompilerCount=2 \\
  -Xmx3g \\
  -Dfile.encoding=UTF-8 \\
  -Duser.timezone=UTC \\
  -Duser.language=en \\
  -Duser.country=US \\
  -cp \"\${CP}\" \\
  \"\${EMIT_CLASS}\" \"--target-dir=\${TARGET_DIR}\" \"\$@\"
")
  file(CHMOD "${_EMIT_WRAPPER}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

  # Deterministic ChiselSim ScalaTest runner wrapper (mirrors rules/chisel_test_runner.sh)
  set(_TEST_WRAPPER "${CMAKE_BINARY_DIR}/chisel_test.sh")
  file(WRITE "${_TEST_WRAPPER}" "#!/usr/bin/env bash
set -euo pipefail
WRAPPER_DIR=\"\$(mktemp -d)\"
WORK_DIR=\"\$(mktemp -d)\"
trap 'rm -rf \"\${WRAPPER_DIR}\" \"\${WORK_DIR}\"' EXIT

cat >\"\${WRAPPER_DIR}/verilator\" <<'VLT_EOF'
#!/usr/bin/env bash
export VERILATOR_PYTHON3=\"\$(command -v python3)\"
export VERILATOR_AR=\"\$(command -v ar)\"
export VERILATOR_CXX=\"\$(command -v g++)\"
export VERILATOR_ROOT=\"${COREINTNPU_VERILATOR_ROOT}\"
args=()
while [[ \$# -gt 0 ]]; do
  if [[ \"\$1\" == \"-j\" ]]; then
    args+=(\"-j\" \"1\")
    shift 2
  elif [[ \"\$1\" =~ ^-j[0-9]+\$ ]]; then
    args+=(\"-j1\")
    shift
  else
    args+=(\"\$1\")
    shift
  fi
done
exec \"${COREINTNPU_VERILATOR_BIN}\" \"\${args[@]}\"
VLT_EOF
chmod +x \"\${WRAPPER_DIR}/verilator\"

export PATH=\"\${WRAPPER_DIR}:${COREINTNPU_FIRTOOL_DIR}:\${PATH}\"
export CHISEL_FIRTOOL_PATH=\"${COREINTNPU_FIRTOOL_DIR}\"
export OBJCACHE=\"\"
export TZ=UTC
export LC_ALL=C.UTF-8

CP=\"\$(cat \"${_TEST_CP_FILE}\")\"
cd \"\${WORK_DIR}\"
exec java \\
  -XX:ActiveProcessorCount=2 \\
  -XX:CICompilerCount=2 \\
  -Xmx3g \\
  -Dfile.encoding=UTF-8 \\
  -Duser.timezone=UTC \\
  -Duser.language=en \\
  -Duser.country=US \\
  -cp \"\${CP}\" \\
  org.scalatest.tools.Runner -oD \"\$@\"
")
  file(CHMOD "${_TEST_WRAPPER}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

  # Export variables to caller scope and global cache
  set(COREINTNPU_FIRTOOL_DIR "${COREINTNPU_FIRTOOL_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_FIRTOOL_BIN "${COREINTNPU_FIRTOOL_BIN}" CACHE INTERNAL "")
  set(COREINTNPU_COMMON_CELLS_DIR "${COREINTNPU_COMMON_CELLS_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_CVFPU_DIR "${COREINTNPU_CVFPU_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_FPU_DIV_SQRT_MVP_DIR "${COREINTNPU_FPU_DIV_SQRT_MVP_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_RVVI_DIR "${COREINTNPU_RVVI_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_ASYNCQUEUE_SRC_DIR "${COREINTNPU_ASYNCQUEUE_SRC_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_CHISEL_RESOURCES_DIR "${COREINTNPU_CHISEL_RESOURCES_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_LIBSYSTEMCTLM_SOC_DIR "${COREINTNPU_LIBSYSTEMCTLM_SOC_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_CHISEL_RUN_CP_FILE "${_RUN_CP_FILE}" CACHE INTERNAL "")
  set(COREINTNPU_CHISEL_TEST_CP_FILE "${_TEST_CP_FILE}" CACHE INTERNAL "")
  set(COREINTNPU_CHISEL_EMIT_WRAPPER "${_EMIT_WRAPPER}" CACHE INTERNAL "")
  set(COREINTNPU_CHISEL_TEST_WRAPPER "${_TEST_WRAPPER}" CACHE INTERNAL "")
endfunction()

# coreintnpu_add_chisel_test(
#   NAME <ctest_name>
#   SUITES <pkg.Suite1> [<pkg.Suite2> ...]
#   [EXTRA_ARGS <arg1> ...]
#   [TIMEOUT <seconds>]
#   [COST <number>]
# )
function(coreintnpu_add_chisel_test)
  if(NOT COREINTNPU_BUILD_TESTS)
    return()
  endif()
  cmake_parse_arguments(_RULE "" "NAME;TIMEOUT;COST" "SUITES;EXTRA_ARGS" ${ARGN})
  if(NOT _RULE_TIMEOUT)
    set(_RULE_TIMEOUT 900)
  endif()
  set(_ARGS "")
  foreach(_S IN LISTS _RULE_SUITES)
    list(APPEND _ARGS "-s" "${_S}")
  endforeach()
  list(APPEND _ARGS ${_RULE_EXTRA_ARGS})

  add_test(
    NAME "${_RULE_NAME}"
    COMMAND "${COREINTNPU_CHISEL_TEST_WRAPPER}" ${_ARGS}
  )
  set_tests_properties("${_RULE_NAME}" PROPERTIES
    LABELS "ci;chisel;chiselsim"
    TIMEOUT "${_RULE_TIMEOUT}"
  )
  if(_RULE_COST)
    set_tests_properties("${_RULE_NAME}" PROPERTIES
      COST "${_RULE_COST}"
    )
  endif()
endfunction()

# coreintnpu_add_chisel_verilog(
#   NAME <target_name>
#   EMIT_CLASS <scala_main_class>
#   OUT_DIR <output_directory>
#   OUTPUTS <file1> [<file2> ...]
#   [GEN_FLAGS <flag1> ...]
# )
function(coreintnpu_add_chisel_verilog)
  cmake_parse_arguments(
    _RULE
    ""
    "NAME;EMIT_CLASS;OUT_DIR"
    "OUTPUTS;GEN_FLAGS"
    ${ARGN}
  )

  if(NOT _RULE_NAME OR NOT _RULE_EMIT_CLASS OR NOT _RULE_OUT_DIR OR NOT _RULE_OUTPUTS)
    message(FATAL_ERROR "coreintnpu_add_chisel_verilog requires NAME, EMIT_CLASS, OUT_DIR, OUTPUTS")
  endif()

  set(_OUT_PATHS "")
  foreach(_F IN LISTS _RULE_OUTPUTS)
    list(APPEND _OUT_PATHS "${_RULE_OUT_DIR}/${_F}")
  endforeach()

  add_custom_command(
    OUTPUT ${_OUT_PATHS}
    COMMAND "${COREINTNPU_CHISEL_EMIT_WRAPPER}"
      "${_RULE_EMIT_CLASS}"
      "${_RULE_OUT_DIR}"
      ${_RULE_GEN_FLAGS}
    DEPENDS
      coreintnpu_chisel_compile
      "${COREINTNPU_CHISEL_RUN_CP_FILE}"
    COMMENT "[Chisel] Emitting SystemVerilog for ${_RULE_NAME}"
    VERBATIM
  )

  add_custom_target("${_RULE_NAME}" DEPENDS ${_OUT_PATHS})
endfunction()
