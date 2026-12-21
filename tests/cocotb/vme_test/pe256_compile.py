# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
"""Emit one local dispatch and reject vector fallbacks or pre-v0.5 objects."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("compiler", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("kind", choices=["i8", "bf16"])
    parser.add_argument("shape", type=int, nargs=3)
    args = parser.parse_args()
    m, n, k = args.shape
    fp = args.kind == "bf16"
    acc = "f32" if fp else "i32"
    a = f"tensor<{m}x{k}x{args.kind}>"
    b = f"tensor<{k}x{n}x{args.kind}>"
    c = f"tensor<{m}x{n}x{acc}>"
    source = f"""
func.func @main(%a: {a}, %b: {b}) -> {c} {{
  %z = arith.constant {"0.0" if fp else "0"} : {acc}
  %e = tensor.empty() : {c}
  %f = linalg.fill ins(%z : {acc}) outs(%e : {c}) -> {c}
  %mm = linalg.matmul ins(%a, %b : {a}, {b}) outs(%f : {c}) -> {c}
  return %mm : {c}
}}
"""
    features = (
        "+m,+f,+zbb,+zvl256b,+zve32f,+zfbfmin,+zvfbfmin,+zvfbfwma,"
        "+zvtbase,+zvt8e,+zvt16e,+zvti8i32mm,+zvtbf16fmm"
    )
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)
        (path / "gemm.mlir").write_text(source)
        subprocess.run([
            args.compiler, "gemm.mlir", "--iree-hal-target-device=coreintnpu",
            "--coreintnpu-target-cpu-features=" + features,
            "--coreintnpu-fast-math=false", "--mlir-disable-threading",
            "--iree-hal-dump-executable-files-to=elf", "-o", "gemm.vmfb"
        ],
                       cwd=path,
                       check=True)
        obj, = (path / "elf").glob("*.o")
        asm = obj.with_suffix(".s").read_text()
        opcode = "vtfmm.alt.tvv" if fp else "vtmms.tvv"
        ext = "zvtbf16fmm0p5" if fp else "zvti8i32mm0p5"
        if opcode not in asm or ext not in asm or "zvl256b" not in asm:
            raise RuntimeError(f"Expected {opcode} with {ext} and VLEN 256")
        shutil.copyfile(obj, args.output)


if __name__ == "__main__":
    main()
