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

set(_TFLM_INCLUDES
  "${COREINTNPU_TFLITE_MICRO_DIR}"
  "${COREINTNPU_GEMMLOWP_DIR}"
  "${COREINTNPU_FLATBUFFERS_DIR}/include"
)

set(_TFLM_COPTS
  -DTF_LITE_STATIC_MEMORY
  -Wno-unused-parameter
  -Wno-sign-compare
)

coreintnpu_add_firmware_binary(
  NAME conv_test
  SRCS
    "${CMAKE_CURRENT_SOURCE_DIR}/conv_test.cc"
    "${CMAKE_SOURCE_DIR}/sw/opt/litert-micro/conv.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/kernels/internal/common.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/kernels/internal/quantization_util.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/kernels/kernel_util.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/kernels/kernel_util.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/kernels/conv_common.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/micro_log.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/debug_log.cc"
  OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}"
  ITCM_KB 1024
  DTCM_KB 1024
  INCLUDES ${_TFLM_INCLUDES}
  COPTS ${_TFLM_COPTS}
)

coreintnpu_add_firmware_binary(
  NAME max_pool_test
  SRCS
    "${CMAKE_CURRENT_SOURCE_DIR}/max_pool_test.cc"
    "${CMAKE_SOURCE_DIR}/sw/opt/litert-micro/pooling.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/kernels/internal/common.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/kernels/internal/quantization_util.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/kernels/kernel_util.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/kernels/kernel_util.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/kernels/pooling_common.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/micro_log.cc"
    "${COREINTNPU_TFLITE_MICRO_DIR}/tensorflow/lite/micro/debug_log.cc"
  OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}"
  ITCM_KB 1024
  DTCM_KB 1024
  INCLUDES ${_TFLM_INCLUDES}
  COPTS ${_TFLM_COPTS}
)

if(COREINTNPU_BUILD_TESTS)
  set(_LITERT_ENV
    "PYTHONPATH=${COREINTNPU_V2_SIM_PYBIND_DIR}:${CMAKE_SOURCE_DIR}/sw/coreintnpu_sim:${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/cmake/python_shims"
    "COREINTNPU_RUNFILES_ROOTS=${CMAKE_BINARY_DIR}:${CMAKE_SOURCE_DIR}"
    "COREINTFLOW_TARGET=npusim"
  )

  add_test(
    NAME "sw/opt/litert-micro/test/conv_sim_test_npusim"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/conv_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("sw/opt/litert-micro/test/conv_sim_test_npusim" PROPERTIES
    LABELS "ci;sim;mpact;litert_micro"
    ENVIRONMENT "${_LITERT_ENV}"
    TIMEOUT 300
  )

  add_test(
    NAME "sw/opt/litert-micro/test/max_pool_sim_test_npusim"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/max_pool_test.py"
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
  )
  set_tests_properties("sw/opt/litert-micro/test/max_pool_sim_test_npusim" PROPERTIES
    LABELS "ci;sim;mpact;litert_micro"
    ENVIRONMENT "${_LITERT_ENV}"
    TIMEOUT 300
  )
endif()
