# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
"""Emit one local dispatch and reject vector fallbacks or pre-v0.5 objects."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile


def build_source(kind: str, m: int, n: int, k: int) -> tuple[str, list[str]]:
    if kind in ("i8", "bf16"):
        fp = kind == "bf16"
        acc = "f32" if fp else "i32"
        a = f"tensor<{m}x{k}x{kind}>"
        b = f"tensor<{k}x{n}x{kind}>"
        c = f"tensor<{m}x{n}x{acc}>"
        src = f"""
func.func @main(%a: {a}, %b: {b}) -> {c} {{
  %z = arith.constant {"0.0" if fp else "0"} : {acc}
  %e = tensor.empty() : {c}
  %f = linalg.fill ins(%z : {acc}) outs(%e : {c}) -> {c}
  %mm = linalg.matmul ins(%a, %b : {a}, {b}) outs(%f : {c}) -> {c}
  return %mm : {c}
}}
"""
        opcode = "vtfmm.alt.tvv" if fp else "vtmms.tvv"
        ext = "zvtbf16fmm0p5" if fp else "zvti8i32mm0p5"
        return src, [opcode, ext, "zvl256b"]

    if kind == "i8requant":
        src = f"""
func.func @main(
    %a: tensor<{m}x{k}xi8>, %b: tensor<{k}x{n}xi8>,
    %bias: tensor<{n}xi32>, %mul: tensor<{n}xi32>, %shift: tensor<{n}xi8>) -> tensor<{m}x{n}xi8> {{
  %z = arith.constant 0 : i32
  %e = tensor.empty() : tensor<{m}x{n}xi32>
  %f = linalg.fill ins(%z : i32) outs(%e : tensor<{m}x{n}xi32>) -> tensor<{m}x{n}xi32>
  %mm = linalg.matmul ins(%a, %b : tensor<{m}x{k}xi8>, tensor<{k}x{n}xi8>) outs(%f : tensor<{m}x{n}xi32>) -> tensor<{m}x{n}xi32>
  %o = tensor.empty() : tensor<{m}x{n}xi8>
  %q = linalg.generic {{
      indexing_maps = [
        affine_map<(i, j) -> (i, j)>,
        affine_map<(i, j) -> (j)>,
        affine_map<(i, j) -> (j)>,
        affine_map<(i, j) -> (j)>,
        affine_map<(i, j) -> (i, j)>
      ],
      iterator_types = ["parallel", "parallel"]
    }}
    ins(%mm, %bias, %mul, %shift : tensor<{m}x{n}xi32>, tensor<{n}xi32>, tensor<{n}xi32>, tensor<{n}xi8>)
    outs(%o : tensor<{m}x{n}xi8>) {{
  ^bb0(%acc: i32, %b_c: i32, %m_c: i32, %s_c: i8, %unused: i8):
    %zy = arith.constant -26 : i32
    %lo = arith.constant -26 : i32
    %hi = arith.constant 63 : i32
    %sum = arith.addi %acc, %b_c : i32
    %scaled = tosa.apply_scale %sum, %m_c, %s_c rounding_mode<DOUBLE_ROUND> : (i32, i32, i8) -> i32
    %shifted = arith.addi %scaled, %zy : i32
    %c1 = arith.maxsi %shifted, %lo : i32
    %c2 = arith.minsi %c1, %hi : i32
    %tr = arith.trunci %c2 : i32 to i8
    linalg.yield %tr : i8
  }} -> tensor<{m}x{n}xi8>
  return %q : tensor<{m}x{n}xi8>
}}
"""
        return src, ["vtmms.tvv", "vsmul.vv", "zvti8i32mm0p5", "zvl256b"]

    if kind == "i8conv3x3":
        # m = H = W (spatial output), n = Cout, k = Cin
        ih, iw = m + 2, m + 2
        src = f"""
func.func @main(%in: tensor<1x{ih}x{iw}x{k}xi8>, %w: tensor<3x3x{k}x{n}xi8>, %bias: tensor<{n}xi32>) -> tensor<1x{m}x{m}x{n}xi8> {{
  %z = arith.constant 0 : i32
  %e = tensor.empty() : tensor<1x{m}x{m}x{n}xi32>
  %f = linalg.fill ins(%z : i32) outs(%e : tensor<1x{m}x{m}x{n}xi32>) -> tensor<1x{m}x{m}x{n}xi32>
  %cv = linalg.conv_2d_nhwc_hwcf {{dilations = dense<1> : tensor<2xi64>, strides = dense<1> : tensor<2xi64>}}
      ins(%in, %w : tensor<1x{ih}x{iw}x{k}xi8>, tensor<3x3x{k}x{n}xi8>)
      outs(%f : tensor<1x{m}x{m}x{n}xi32>) -> tensor<1x{m}x{m}x{n}xi32>
  %o = tensor.empty() : tensor<1x{m}x{m}x{n}xi8>
  %q = linalg.generic {{
      indexing_maps = [
        affine_map<(b, h, w, c) -> (b, h, w, c)>,
        affine_map<(b, h, w, c) -> (c)>,
        affine_map<(b, h, w, c) -> (b, h, w, c)>
      ],
      iterator_types = ["parallel", "parallel", "parallel", "parallel"]
    }}
    ins(%cv, %bias : tensor<1x{m}x{m}x{n}xi32>, tensor<{n}xi32>)
    outs(%o : tensor<1x{m}x{m}x{n}xi8>) {{
  ^bb0(%v: i32, %bi: i32, %unused: i8):
    %sum = arith.addi %v, %bi : i32
    %c3 = arith.constant 3 : i32
    %sh = arith.shrsi %sum, %c3 : i32
    %lo = arith.constant -128 : i32
    %hi = arith.constant 127 : i32
    %c1 = arith.maxsi %sh, %lo : i32
    %c2 = arith.minsi %c1, %hi : i32
    %r = arith.trunci %c2 : i32 to i8
    linalg.yield %r : i8
  }} -> tensor<1x{m}x{m}x{n}xi8>
  return %q : tensor<1x{m}x{m}x{n}xi8>
}}
"""
        return src, ["vtmms.tvv", "zvti8i32mm0p5", "zvl256b"]

    if kind == "bf16sigmoid":
        src = f"""
func.func @main(%a: tensor<{m}x{k}xbf16>, %b: tensor<{k}x{n}xbf16>) -> tensor<{m}x{n}xbf16> {{
  %z = arith.constant 0.0 : f32
  %e = tensor.empty() : tensor<{m}x{n}xf32>
  %f = linalg.fill ins(%z : f32) outs(%e : tensor<{m}x{n}xf32>) -> tensor<{m}x{n}xf32>
  %mm = linalg.matmul ins(%a, %b : tensor<{m}x{k}xbf16>, tensor<{k}x{n}xbf16>) outs(%f : tensor<{m}x{n}xf32>) -> tensor<{m}x{n}xf32>
  %o = tensor.empty() : tensor<{m}x{n}xbf16>
  %s = linalg.generic {{
      indexing_maps = [affine_map<(i, j) -> (i, j)>, affine_map<(i, j) -> (i, j)>],
      iterator_types = ["parallel", "parallel"]
    }}
    ins(%mm : tensor<{m}x{n}xf32>) outs(%o : tensor<{m}x{n}xbf16>) {{
  ^bb0(%v: f32, %unused: bf16):
    %neg = arith.negf %v : f32
    %ex = math.exp %neg : f32
    %one = arith.constant 1.0 : f32
    %den = arith.addf %one, %ex : f32
    %sig = arith.divf %one, %den : f32
    %b16 = arith.truncf %sig : f32 to bf16
    linalg.yield %b16 : bf16
  }} -> tensor<{m}x{n}xbf16>
  return %s : tensor<{m}x{n}xbf16>
}}
"""
        return src, ["vtfmm.alt.tvv", "zvtbf16fmm0p5", "zvl256b"]

    raise ValueError(f"Unsupported kind: {kind}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("compiler", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument(
        "kind",
        choices=["i8", "bf16", "i8requant", "i8conv3x3", "bf16sigmoid"],
    )
    parser.add_argument("shape", type=int, nargs=3)
    args = parser.parse_args()
    m, n, k = args.shape
    source, required_tokens = build_source(args.kind, m, n, k)
    features = (
        "+m,+f,+zbb,+zvl256b,+zve32f,+zfbfmin,+zvfbfmin,+zvfbfwma,"
        "+zvtbase,+zvt8e,+zvt16e,+zvti8i32mm,+zvtbf16fmm"
    )
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)
        (path / "kernel.mlir").write_text(source)
        subprocess.run(
            [
                args.compiler,
                "kernel.mlir",
                "--iree-hal-target-device=coreintnpu",
                "--coreintnpu-target-cpu-features=" + features,
                "--coreintnpu-fast-math=false",
                "--mlir-disable-threading",
                "--iree-hal-dump-executable-files-to=elf",
                "-o",
                "kernel.vmfb",
            ],
            cwd=path,
            check=True,
        )
        objs = sorted((path / "elf").glob("*.o"))
        if len(objs) != 1:
            raise RuntimeError(f"Expected 1 dispatch object, got {len(objs)}")
        obj = objs[0]
        asm = obj.with_suffix(".s").read_text()
        missing = [tok for tok in required_tokens if tok not in asm]
        if missing:
            raise RuntimeError(f"Missing expected tokens {missing} in {args.kind}")
        shutil.copyfile(obj, args.output)


if __name__ == "__main__":
    main()
