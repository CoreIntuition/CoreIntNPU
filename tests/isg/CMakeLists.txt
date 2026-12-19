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

# Prevent any third-party site-packages 'tests/__init__.py' from shadowing the
# repo's namespace package 'tests/'.
set(_ISG_NS_FIX_DIR "${CMAKE_BINARY_DIR}/python_ns_fix")
file(MAKE_DIRECTORY "${_ISG_NS_FIX_DIR}/tests")
file(WRITE "${_ISG_NS_FIX_DIR}/tests/__init__.py"
  "__path__ = [r'${CMAKE_SOURCE_DIR}/tests']\n"
)

set(_ISG_ENV
  "PYTHONPATH=${_ISG_NS_FIX_DIR}:${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims"
  "COREINTNPU_RUNFILES_ROOTS=${CMAKE_BINARY_DIR}:${CMAKE_SOURCE_DIR}"
)

# Standalone ISG unit tests (do not require Chisel alphabet JSON)
foreach(_spec
  "validator_test|validate/validator_test.py"
  "postlink_test|validate/postlink_test.py"
  "shaping_test|gen/shaping_test.py"
  "traps_test|gen/traps_test.py"
  "rvv_constraints_test|gen/rvv_constraints_test.py"
  "zvt_constraints_test|gen/zvt_constraints_test.py"
)
  string(REPLACE "|" ";" _parts "${_spec}")
  list(GET _parts 0 _tname)
  list(GET _parts 1 _script)
  add_test(
    NAME "tests/isg/${_tname}"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/${_script}"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("tests/isg/${_tname}" PROPERTIES
    LABELS "ci;python;isg"
    ENVIRONMENT "${_ISG_ENV}"
    TIMEOUT 120
  )
endforeach()

# Alphabet-backed ISG unit tests (require alphabet_core_mini_axi.json from Chisel)
if(COREINTNPU_ENABLE_CHISEL)
  set(_ISG_ALPHABET_ENV
    ${_ISG_ENV}
    "ALPHABET_JSON=coreintnpu_hw/hdl/chisel/src/coreintnpu/alphabet_core_mini_axi.json"
  )
  foreach(_spec
    "decode_probe_test|isa/decode_probe_test.py"
    "generator_test|gen/generator_test.py"
    "encoding_test|isa/encoding_test.py"
    "coverage_test|validate/coverage_test.py"
    "runners_test|runners_test.py"
  )
    string(REPLACE "|" ";" _parts "${_spec}")
    list(GET _parts 0 _tname)
    list(GET _parts 1 _script)
    add_test(
      NAME "tests/isg/${_tname}"
      COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/${_script}"
      WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    )
    set_tests_properties("tests/isg/${_tname}" PROPERTIES
      LABELS "ci;python;isg;chisel"
      ENVIRONMENT "${_ISG_ALPHABET_ENV}"
      TIMEOUT 120
    )
  endforeach()
  foreach(_spec
    "zvt_encoding_test|isa/zvt_encoding_test.py|alphabet_vme_core_mini_axi.json"
    "rvv_coverage_test|validate/coverage_test.py|alphabet_rvv_core_mini_axi.json"
    "vme_coverage_test|validate/coverage_test.py|alphabet_vme_core_mini_axi.json"
  )
    string(REPLACE "|" ";" _parts "${_spec}")
    list(GET _parts 0 _tname)
    list(GET _parts 1 _script)
    list(GET _parts 2 _alphabet_file)
    add_test(
      NAME "tests/isg/${_tname}"
      COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/${_script}"
      WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    )
    set_tests_properties("tests/isg/${_tname}" PROPERTIES
      LABELS "ci;python;isg;chisel"
      ENVIRONMENT "${_ISG_ENV};ALPHABET_JSON=coreintnpu_hw/hdl/chisel/src/coreintnpu/${_alphabet_file}"
      TIMEOUT 120
    )
  endforeach()
endif()
