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

add_library(coreintnpu_spi_master STATIC
  spi_master.cc
)
target_include_directories(coreintnpu_spi_master PUBLIC
  "${CMAKE_SOURCE_DIR}"
  "${CMAKE_CURRENT_SOURCE_DIR}"
)

if(PKG_CONFIG_FOUND)
  pkg_check_modules(LIBFTDI1 QUIET libftdi1)
  pkg_check_modules(LIBUSB1 QUIET libusb-1.0)
  pkg_check_modules(LIBELF QUIET libelf)
endif()

add_executable(nexus_loader
  main.cc
)
target_include_directories(nexus_loader PRIVATE
  "${CMAKE_SOURCE_DIR}"
  $<$<BOOL:${LIBFTDI1_FOUND}>:${LIBFTDI1_INCLUDE_DIRS}>
  $<$<NOT:$<BOOL:${LIBFTDI1_FOUND}>>:/usr/include/libftdi1>
  $<$<BOOL:${LIBUSB1_FOUND}>:${LIBUSB1_INCLUDE_DIRS}>
  $<$<NOT:$<BOOL:${LIBUSB1_FOUND}>>:/usr/include/libusb-1.0>
  $<$<BOOL:${LIBELF_FOUND}>:${LIBELF_INCLUDE_DIRS}>
)
target_link_libraries(nexus_loader PRIVATE
  coreintnpu_spi_master
  absl::flags
  absl::flags_parse
  absl::flags_usage
  $<$<BOOL:${LIBFTDI1_FOUND}>:${LIBFTDI1_LIBRARIES}>
  $<$<NOT:$<BOOL:${LIBFTDI1_FOUND}>>:ftdi1>
  $<$<BOOL:${LIBUSB1_FOUND}>:${LIBUSB1_LIBRARIES}>
  $<$<NOT:$<BOOL:${LIBUSB1_FOUND}>>:usb-1.0>
  $<$<BOOL:${LIBELF_FOUND}>:${LIBELF_LIBRARIES}>
  $<$<NOT:$<BOOL:${LIBELF_FOUND}>>:elf>
)

if(COREINTNPU_BUILD_TESTS)
  add_executable(nexus_loader_test
    test.cc
  )
  target_link_libraries(nexus_loader_test PRIVATE
    coreintnpu_spi_master
    GTest::gtest_main
  )
  add_test(
    NAME sw/utils/nexus_loader/nexus_loader_test
    COMMAND nexus_loader_test
  )
  set_tests_properties(sw/utils/nexus_loader/nexus_loader_test PROPERTIES
    LABELS "ci;cpp;utils"
    TIMEOUT 120
  )
endif()
