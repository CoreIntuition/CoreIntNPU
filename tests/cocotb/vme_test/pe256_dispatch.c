// Copyright 2026 CoreIntuition
// SPDX-License-Identifier: Apache-2.0

#include "iree/hal/local/executable_library.h"

// Call the unmodified IREE dispatch object using the local executable ABI.
extern const iree_hal_executable_library_header_t **iree_hal_executable_library_query(
    iree_hal_executable_library_version_t, const iree_hal_executable_environment_v0_t *);

#define BUFFER __attribute__((aligned(64), section(".data")))
BUFFER uint8_t lhs[M * K * ELEMENT_BYTES];
BUFFER uint8_t rhs[K * N * ELEMENT_BYTES];
BUFFER uint32_t output[M * N];
BUFFER volatile int32_t status = -1;

int main(void) {
  const iree_hal_executable_environment_v0_t env = {0};
  const iree_hal_executable_library_v0_t *library =
      (const iree_hal_executable_library_v0_t *)iree_hal_executable_library_query(
          IREE_HAL_EXECUTABLE_LIBRARY_VERSION_LATEST, &env);
  if (!library || library->exports.count != 1)
    return 1;
  void *ptrs[]         = {lhs, rhs, output};
  const size_t sizes[] = {sizeof(lhs), sizeof(rhs), sizeof(output)};
  const iree_hal_executable_dispatch_state_v0_t dispatch = {.workgroup_size_x  = 1,
                                                            .workgroup_size_y  = 1,
                                                            .workgroup_size_z  = 1,
                                                            .workgroup_count_x = 1,
                                                            .workgroup_count_y = 1,
                                                            .workgroup_count_z = 1,
                                                            .max_concurrency   = 1,
                                                            .binding_count     = 3,
                                                            .binding_ptrs      = ptrs,
                                                            .binding_lengths   = sizes};
  // The bare-metal dispatch owns the DTCM heap until it returns.
  extern unsigned char __heap_start[], __heap_end[];
  const uintptr_t start = ((uintptr_t)__heap_start + 63) & ~(uintptr_t)63;
  const size_t scratch  = library->exports.attrs
                              ? library->exports.attrs[0].local_memory_pages *
                                   IREE_HAL_EXECUTABLE_WORKGROUP_LOCAL_MEMORY_PAGE_SIZE
                              : 0;
  if (start + scratch > (uintptr_t)__heap_end)
    return 2;
  const iree_hal_executable_workgroup_state_v0_t group = {.local_memory      = (void *)start,
                                                          .local_memory_size = scratch};
  status = library->exports.ptrs[0](&env, &dispatch, &group);
  return status;
}
