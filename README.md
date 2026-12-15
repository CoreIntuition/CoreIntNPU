# CoreInt NPU

CoreInt NPU is a hardware accelerator for ML inferencing. CoreInt NPU is an Open
Source IP designed by Google Research and is freely available for integration
into ultra-low-power System-on-Chips (SoCs) targeting wearable devices such as
hearables, augmented reality (AR) glasses and smart watches.

CoreInt NPU is a neural processing unit (NPU), also known as an AI accelerator or
deep-learning processor. CoreInt NPU is based on the 32-bit RISC-V Instruction Set
Architecture (ISA).

CoreInt NPU includes three distinct processor components that work together:
matrix, vector (SIMD), and scalar.

![CoreInt NPU Archicture](doc/images/arch_data_flow.png)
[CoreInt NPU Architecture Datasheet](https://github.com/CoreIntuition/CoreIntNPU)

## CoreInt NPU Features

CoreInt NPU offers the following top-level feature set:

* RV32IMF_Zve32x RISC-V instruction set (specifically `rv32imf_zve32x_zicsr_zifencei_zbb`)
* 32-bit address space for applications and operating system kernels
* Four-stage processor, in-order dispatch, out-of-order retire
* Four-way scalar, two-way vector dispatch
* 128-bit SIMD, 256-bit (future) pipeline
* 8 KB ITCM memory (tightly-coupled memory for instructions)
* 32 KB DTCM memory (tightly-coupled memory for data)
* Both memories are single-cycle-latency SRAM, more efficient than cache memory
* AXI4 bus interfaces, functioning as both manager and subordinate, to interact
  with external memory and allow external CPUs to configure CoreInt NPU

## System Requirements

* Bazel 9.1.0
* Python 3.9-3.13

See [coreintnpu.dockerfile](utils/coreintnpu.dockerfile) for a detailed list of
requirements.  Our CI systems run most builds and tests using this image.

## Verification & Testing

For details on our testing methodologies and how to run or write tests, see the
corresponding test READMEs:

* [Cocotb Tests (RTL & Netlist simulation)](tests/cocotb/README.md)
* [UVM Testbench (Co-simulation)](tests/uvm/README.md)

## Quick Start

```bash
# Ensure that test suite passes
bazel run //tests/cocotb:core_mini_axi_sim_cocotb

# Configure and build with CMake + Ninja + Mill:
cmake --preset dev
cmake --build --preset dev -j "$(nproc)"

# Generate production SystemVerilog cores:
cmake --build --preset dev --target coreintnpu_prod_sv -j "$(nproc)"

# Run the binary on the simulator:
build/dev/tests/verilator_sim/core_mini_axi_sim --binary build/dev/examples/coreintnpu_v2_hello_world_add_floats.elf

# Run full CI test suite:
ctest --preset dev -L ci -j 8 --output-on-failure
```
