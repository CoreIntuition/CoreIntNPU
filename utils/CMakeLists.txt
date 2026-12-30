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

if(COREINTNPU_ENABLE_VERILATOR)
  add_subdirectory(fst_query)
endif()

if(COREINTNPU_BUILD_TESTS)
  # The script creates local fixture repositories and supplies its own CI
  # environment for each scenario, including the GitHub PR base ref.
  add_test(NAME "utils/run_linters_test"
    COMMAND "${CMAKE_COMMAND}" -E env --unset=CI --unset=GITHUB_ACTIONS
      --unset=BASE_BRANCH --unset=PREUPLOAD_COMMIT
      bash "${CMAKE_CURRENT_SOURCE_DIR}/run_linters_test.sh")
  set_tests_properties("utils/run_linters_test" PROPERTIES
    LABELS "ci;lint;utils" TIMEOUT 120)

  foreach(_py_test
      scm_info_test
      measure_bazel_jobs_test
      shard_bazel_tests_test)
    add_test(
      NAME "utils/${_py_test}"
      COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/${_py_test}.py"
      WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    )
    set_tests_properties("utils/${_py_test}" PROPERTIES
      LABELS "ci;python;utils"
      ENVIRONMENT "PYTHONPATH=${CMAKE_SOURCE_DIR}:${CMAKE_CURRENT_SOURCE_DIR}"
      TIMEOUT 120
    )
  endforeach()
endif()
