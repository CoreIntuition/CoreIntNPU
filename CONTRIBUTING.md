# Contributing to CoreInt NPU

Thank you for your interest in contributing to **CoreInt NPU**!

## Licensing of Contributions

This project is licensed under the [Apache License, Version 2.0](LICENSE).
No separate Contributor License Agreement (CLA) is required. Under Section 5 of
the Apache License 2.0, any contribution intentionally submitted via a GitHub
Pull Request for inclusion in this project shall be under the terms and
conditions of the Apache License 2.0, without any additional terms or conditions.

Please ensure that:

- New source files include an Apache-2.0 license header (`Copyright <Year> <Author>`).
- Modified upstream files preserve all existing copyright notices (see [NOTICE](NOTICE)).
- You have the right to submit the code under the Apache License 2.0.

## Pull Request Workflow

1. Fork the repository or create a feature branch from `main`.
2. Make your changes with clear, focused commits.
3. Run the local quality and test checks below before opening a Pull Request.
4. Open a Pull Request targeting `main`. All changes to `main` require a Pull
   Request with passing `cmake-ci` checks.

## Style Guides

- **Chisel**: Follow the
  [CoreIntNPU Chisel Style Guide](doc/chisel_style_guide.md) for Chisel RTL and
  `ChiselSim` unit tests.

## Local Verification & Quality Checks

Before opening a Pull Request, run:

```bash
# Brand & Apache-2.0 compliance checks
python3 tools/rebrand/rebrand_test.py
python3 tools/rebrand/rebrand.py --check
python3 tools/rebrand/check_brand.py

# CMake configure, build, and CI test suite
cmake --preset dev
python3 tools/cmake/verify_test_parity.py --preset dev
cmake --build --preset dev -j "$(nproc)"
ctest --preset dev -L ci -j 8 --output-on-failure
```

You can also run formatting and macro signature checks:

- **Linters**: `utils/run_linters.sh`
- **Macro Signatures**: `utils/check_macro_signatures.py`
