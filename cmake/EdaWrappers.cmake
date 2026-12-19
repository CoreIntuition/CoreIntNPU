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

# Opt-in (EXCLUDE_FROM_ALL) CMake wrappers for external/licensed EDA flows:
#   - coreintnpu_fpga_bitstream : Xilinx Vivado + FuseSoC Nexus bitstream build
#   - coreintnpu_synth_asap7    : OpenROAD/Yosys ASAP7 16-partition synthesis flow
#   - coreintnpu_vcs_sim        : Synopsys VCS cocotb simulation model build
#   - coreintnpu_uvm_sim        : UVM DV testbench build (tests/uvm/coreintnpu_dv.f)
#
# None of these targets are built by default `all` or CI; invoke explicitly via
# `cmake --build --preset dev --target <name>`.

include_guard(GLOBAL)

function(coreintnpu_register_eda_wrappers)
  set(_EDA_OUT_DIR "${CMAKE_BINARY_DIR}/eda")

  # ----------------------------------------------------------------------------
  # 1. FPGA Bitstream (Xilinx Vivado + FuseSoC)
  # ----------------------------------------------------------------------------
  set(_FPGA_SCRIPT "${_EDA_OUT_DIR}/run_fpga_bitstream.sh")
  file(MAKE_DIRECTORY "${_EDA_OUT_DIR}")
  file(WRITE "${_FPGA_SCRIPT}" "#!/usr/bin/env bash
set -euo pipefail
for tool in vivado fusesoc; do
  if ! command -v \"\${tool}\" >/dev/null 2>&1; then
    echo \"[CoreIntNPU FPGA] Missing required external EDA tool: \${tool}\" >&2
    echo \"[CoreIntNPU FPGA] Ensure Xilinx Vivado and FuseSoC are installed and on PATH.\" >&2
    exit 1
  fi
done
WORK_ROOT=\"${_EDA_OUT_DIR}/fpga_nexus\"
mkdir -p \"\${WORK_ROOT}\"
exec fusesoc --cores-root=\"${CMAKE_SOURCE_DIR}/fpga\" --cores-root=\"${CMAKE_SOURCE_DIR}/hdl/verilog\" \\
  run --target=synth --setup --build --build-root=\"\${WORK_ROOT}\" \\
  com.coreintuition.coreintnpu:fpga:chip_nexus:0.1
")
  file(CHMOD "${_FPGA_SCRIPT}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

  set(_FPGA_DEPS "")
  if(TARGET vme_core_mini_highmem_axi_sim_sv)
    list(APPEND _FPGA_DEPS vme_core_mini_highmem_axi_sim_sv)
  endif()
  add_custom_target(coreintnpu_fpga_bitstream
    COMMAND "${_FPGA_SCRIPT}"
    DEPENDS ${_FPGA_DEPS}
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    COMMENT "[EDA] Running FuseSoC + Vivado Nexus FPGA bitstream flow"
    USES_TERMINAL
  )

  # ----------------------------------------------------------------------------
  # 2. ASAP7 Synthesis (OpenROAD / Yosys)
  # ----------------------------------------------------------------------------
  set(_SYNTH_SCRIPT "${_EDA_OUT_DIR}/run_synth_asap7.sh")
  file(WRITE "${_SYNTH_SCRIPT}" "#!/usr/bin/env bash
set -euo pipefail
for tool in openroad yosys; do
  if ! command -v \"\${tool}\" >/dev/null 2>&1; then
    echo \"[CoreIntNPU Synth] Missing required external EDA tool: \${tool}\" >&2
    echo \"[CoreIntNPU Synth] Install OpenROAD-flow-scripts (openroad + yosys) and add to PATH.\" >&2
    exit 1
  fi
done
export RTL_NETLIST=\"${COREINTNPU_RVV_CORE_MINI_AXI_PROD_SV}\"
if [[ -z \"\${RTL_NETLIST}\" || ! -f \"\${RTL_NETLIST}\" ]]; then
  echo \"[CoreIntNPU Synth] Missing RvvCoreMiniAxi.sv. Reconfigure with -DCOREINTNPU_ENABLE_CHISEL=ON.\" >&2
  exit 1
fi
export PYTHONPATH=\"${CMAKE_SOURCE_DIR}:${CMAKE_SOURCE_DIR}/synthesis/rvv_core_mini/asap7\${PYTHONPATH:+:\${PYTHONPATH}}\"
exec \"${Python3_EXECUTABLE}\" \"${CMAKE_SOURCE_DIR}/synthesis/rvv_core_mini/asap7/run_full_flow.py\" \"\$@\"
")
  file(CHMOD "${_SYNTH_SCRIPT}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

  set(_SYNTH_DEPS "")
  if(TARGET rvv_core_mini_axi_prod_sv)
    list(APPEND _SYNTH_DEPS rvv_core_mini_axi_prod_sv)
  endif()
  add_custom_target(coreintnpu_synth_asap7
    COMMAND "${_SYNTH_SCRIPT}"
    DEPENDS ${_SYNTH_DEPS}
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}/synthesis/rvv_core_mini/asap7"
    COMMENT "[EDA] Running OpenROAD ASAP7 16-partition synthesis flow"
    USES_TERMINAL
  )

  # ----------------------------------------------------------------------------
  # 3. Synopsys VCS Cocotb Simulation Model
  # ----------------------------------------------------------------------------
  set(_VCS_SCRIPT "${_EDA_OUT_DIR}/run_vcs_sim.sh")
  file(WRITE "${_VCS_SCRIPT}" "#!/usr/bin/env bash
set -euo pipefail
if ! command -v vcs >/dev/null 2>&1; then
  echo \"[CoreIntNPU VCS] Missing required licensed EDA tool: vcs\" >&2
  echo \"[CoreIntNPU VCS] Source Synopsys VCS environment (VCS_HOME / PATH) first.\" >&2
  exit 1
fi
SV_FILE=\"${COREINTNPU_VME_CORE_MINI_VERIFICATION_AXI_SIM_DIR}/VmeCoreMiniVerificationAxi.sv\"
if [[ -z \"${COREINTNPU_VME_CORE_MINI_VERIFICATION_AXI_SIM_DIR}\" || ! -f \"\${SV_FILE}\" ]]; then
  echo \"[CoreIntNPU VCS] Missing VmeCoreMiniVerificationAxi.sv. Reconfigure with -DCOREINTNPU_ENABLE_CHISEL=ON.\" >&2
  exit 1
fi
COCOTB_LIBS=\"\$(\"${Python3_EXECUTABLE}\" -c 'import cocotb_tools.config as c; print(c.libs_dir)')\"
OUT_DIR=\"${_EDA_OUT_DIR}/vcs_vme_verification\"
mkdir -p \"\${OUT_DIR}\"
cd \"\${OUT_DIR}\"
exec vcs -full64 -sverilog +acc+3 +vpi+1 -debug_access+r+w+wn+f+fn+cbk \\
  -timescale=1ns/1ps -kdb -O3 \\
  -load \"\${COCOTB_LIBS}/libcocotbvpi_vcs.so:vlog_startup_routines_bootstrap\" \\
  -CFLAGS \"-I${CMAKE_SOURCE_DIR}/hdl/verilog\" \\
  +define+USE_GENERIC= +define+TB_SUPPORT +define+ZVE32F_ON +define+VLEN_128 \\
  +define+ZVT_ON +define+ZVTBF16FMM_ON \\
  \"${CMAKE_SOURCE_DIR}/hdl/verilog/sram_backdoor.cc\" \\
  \"\${SV_FILE}\" \\
  -top VmeCoreMiniVerificationAxi -o simv
")
  file(CHMOD "${_VCS_SCRIPT}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

  set(_VCS_DEPS "")
  if(TARGET vme_core_mini_verification_axi_sim_sv)
    list(APPEND _VCS_DEPS vme_core_mini_verification_axi_sim_sv)
  endif()
  add_custom_target(coreintnpu_vcs_sim
    COMMAND "${_VCS_SCRIPT}"
    DEPENDS ${_VCS_DEPS}
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    COMMENT "[EDA] Building Synopsys VCS simulation model (VmeCoreMiniVerificationAxi)"
    USES_TERMINAL
  )

  # ----------------------------------------------------------------------------
  # 4. UVM DV Simulation Build (tests/uvm/coreintnpu_dv.f)
  # ----------------------------------------------------------------------------
  set(_UVM_SCRIPT "${_EDA_OUT_DIR}/run_uvm_sim.sh")
  file(WRITE "${_UVM_SCRIPT}" "#!/usr/bin/env bash
set -euo pipefail
if ! command -v vcs >/dev/null 2>&1 && [[ -z \"\${UVM_HOME:-}\" ]]; then
  echo \"[CoreIntNPU UVM] Requires Synopsys VCS ('vcs' on PATH) or UVM_HOME for Verilator UVM.\" >&2
  exit 1
fi
SV_FILE=\"${COREINTNPU_VME_CORE_MINI_VERIFICATION_AXI_SIM_DIR}/VmeCoreMiniVerificationAxi.sv\"
if [[ -z \"${COREINTNPU_VME_CORE_MINI_VERIFICATION_AXI_SIM_DIR}\" || ! -f \"\${SV_FILE}\" ]]; then
  echo \"[CoreIntNPU UVM] Missing VmeCoreMiniVerificationAxi.sv. Reconfigure with -DCOREINTNPU_ENABLE_CHISEL=ON.\" >&2
  exit 1
fi
OUT_DIR=\"${_EDA_OUT_DIR}/uvm_sim\"
mkdir -p \"\${OUT_DIR}\"
if command -v vcs >/dev/null 2>&1; then
  cd \"\${OUT_DIR}\"
  exec vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \\
    -f \"${CMAKE_SOURCE_DIR}/tests/uvm/coreintnpu_dv.f\" \\
    \"\${SV_FILE}\" \\
    -o simv_uvm
else
  exec \"${COREINTNPU_VERILATOR_BIN}\" --binary -j 4 --timing -Mdir \"\${OUT_DIR}\" \\
    \"+incdir+\${UVM_HOME}/src\" \"\${UVM_HOME}/src/uvm_pkg.sv\" \\
    -f \"${CMAKE_SOURCE_DIR}/tests/uvm/coreintnpu_dv.f\" \\
    \"\${SV_FILE}\"
fi
")
  file(CHMOD "${_UVM_SCRIPT}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

  add_custom_target(coreintnpu_uvm_sim
    COMMAND "${_UVM_SCRIPT}"
    DEPENDS ${_VCS_DEPS}
    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
    COMMENT "[EDA] Building UVM DV simulation model"
    USES_TERMINAL
  )
endfunction()
