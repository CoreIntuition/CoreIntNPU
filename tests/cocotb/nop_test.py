# Copyright 2026 Google LLC
# Modifications Copyright 2026 CoreIntuition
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

# This test is used for baseline vector power analysis.
# It loads the NOP stress test binary and runs it to provide a baseline
# power measurement.

import logging

from coreintnpu_test_utils.coreintflow.runner import coreintflow_main, coreintflow_test
from bazel_tools.tools.python.runfiles import runfiles


@coreintflow_test
async def nop_stress_test(fixture):
    """Test that runs a loop with 512 NOPs unrolled.

    Used for baseline vector power analysis.
    """
    r = runfiles.Create()
    elf_file = 'nop_test.elf'

    # Load the ELF. We pass an empty list for symbols since we don't need to read/write data.
    await fixture.load_elf_and_lookup_symbols(
        r.Rlocation('coreintnpu_hw/tests/cocotb/' + elf_file), []
    )

    await fixture.run_to_halt(timeout_cycles=1000000)
    cycles = fixture.get_cycle_count()
    logging.info(f"Cycle count: {cycles}")


if __name__ == "__main__":
    coreintflow_main()
