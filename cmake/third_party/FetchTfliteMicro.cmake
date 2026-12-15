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

# Downloads, verifies (SHA256), extracts, and caches TensorFlow Lite Micro,
# gemmlowp, and flatbuffers headers/sources for sw/opt/litert-micro kernels.

include_guard(GLOBAL)

function(coreintnpu_fetch_tflite_micro)
  set(_CACHE_ROOT "${COREINTNPU_DEPS_CACHE_DIR}")
  set(_DL_DIR "${_CACHE_ROOT}/downloads")
  file(MAKE_DIRECTORY "${_DL_DIR}")

  # Helper: download (with SHA256 verification) and extract once into cache.
  function(_fetch_archive name url archive_name sha256 strip_dir out_dir_var)
    set(_ARCHIVE "${_DL_DIR}/${archive_name}")
    set(_DEST "${_CACHE_ROOT}/${name}")
    set(_STAMP "${_DEST}/.coreintnpu_ready")
    if(NOT EXISTS "${_STAMP}")
      if(NOT EXISTS "${_ARCHIVE}")
        message(STATUS "[CoreIntNPU TFLM] Downloading ${archive_name}...")
        file(DOWNLOAD "${url}" "${_ARCHIVE}"
          EXPECTED_HASH "SHA256=${sha256}"
          SHOW_PROGRESS
          STATUS _st
        )
        list(GET _st 0 _code)
        if(NOT _code EQUAL 0)
          file(REMOVE "${_ARCHIVE}")
          message(FATAL_ERROR "[CoreIntNPU TFLM] Failed to download ${url}: ${_st}")
        endif()
      else()
        file(SHA256 "${_ARCHIVE}" _ACTUAL_SHA)
        if(NOT "${_ACTUAL_SHA}" STREQUAL "${sha256}")
          file(REMOVE "${_ARCHIVE}")
          message(FATAL_ERROR "[CoreIntNPU TFLM] SHA256 mismatch for ${_ARCHIVE}: got ${_ACTUAL_SHA}, expected ${sha256}")
        endif()
      endif()

      set(_TMP "${_DEST}.tmp")
      file(REMOVE_RECURSE "${_TMP}" "${_DEST}")
      file(MAKE_DIRECTORY "${_TMP}")
      file(ARCHIVE_EXTRACT INPUT "${_ARCHIVE}" DESTINATION "${_TMP}")
      if(EXISTS "${_TMP}/${strip_dir}")
        file(RENAME "${_TMP}/${strip_dir}" "${_DEST}")
        file(REMOVE_RECURSE "${_TMP}")
      else()
        file(RENAME "${_TMP}" "${_DEST}")
      endif()
      file(WRITE "${_STAMP}" "ready\n")
    endif()
    set(${out_dir_var} "${_DEST}" PARENT_SCOPE)
  endfunction()

  _fetch_archive(
    "tflite-micro-b75c6ff4"
    "https://github.com/tensorflow/tflite-micro/archive/b75c6ff4e2270047f2b48fa01f833c8101c31f43.zip"
    "tflite-micro-b75c6ff4.zip"
    "ac3e675b71c55529a32d19a8cf0912413c1d1b9a551512e2665883a1666fb0ba"
    "tflite-micro-b75c6ff4e2270047f2b48fa01f833c8101c31f43"
    _TFLM_DIR
  )

  _fetch_archive(
    "gemmlowp-fda83bdc"
    "https://github.com/google/gemmlowp/archive/fda83bdc38b118cc6b56753bd540caa49e570745.zip"
    "gemmlowp-fda83bdc.zip"
    "43146e6f56cb5218a8caaab6b5d1601a083f1f31c06ff474a4378a7d35be9cfb"
    "gemmlowp-fda83bdc38b118cc6b56753bd540caa49e570745"
    _GEMMLOWP_DIR
  )

  _fetch_archive(
    "flatbuffers-23.5.26"
    "https://github.com/google/flatbuffers/archive/v23.5.26.tar.gz"
    "flatbuffers-23.5.26.tar.gz"
    "1cce06b17cddd896b6d73cc047e36a254fb8df4d7ea18a46acf16c4c0cd3f3f3"
    "flatbuffers-23.5.26"
    _FLATBUFFERS_DIR
  )

  set(COREINTNPU_TFLITE_MICRO_DIR "${_TFLM_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_GEMMLOWP_DIR "${_GEMMLOWP_DIR}" CACHE INTERNAL "")
  set(COREINTNPU_FLATBUFFERS_DIR "${_FLATBUFFERS_DIR}" CACHE INTERNAL "")
endfunction()
