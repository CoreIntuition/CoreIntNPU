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
