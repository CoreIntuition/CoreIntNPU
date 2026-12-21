// Copyright 2026 Google LLC
// Modifications Copyright 2026 CoreIntuition
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package coreintnpu.soc

import chisel3._
import chisel3.util._
import bus._
import coreintnpu.Sram_Nx128

class RawTlulSram(p: TLULParameters, sramSizeBytes: Int, globalBaseAddr: Int = 0) extends Module {
  val io = IO(new Bundle {
    val tl = Flipped(new TLULHost2Device[NoUser, NoUser](p))
  })

  require(p.w == 16 || p.w == 32)
  require(sramSizeBytes % p.w == 0)
  val tcmEntries = sramSizeBytes / p.w
  val adapter    = Module(new RawTlulToSram(p, log2Ceil(tcmEntries)))
  adapter.io.tl <> io.tl

  // A wide beat accesses two 128-bit macros in parallel at the same row.
  val port  = adapter.io.sram
  val lanes = (0 until p.w / 16).map { lane =>
    val mem = Module(
      new Sram_Nx128(tcmEntries, globalBaseAddr + lane * 16, strideBytes = p.w)
    )
    mem.io.addr   := port.addr
    mem.io.enable := port.enable
    mem.io.write  := port.write
    mem.io.wdata  := port.wdata(128 * lane + 127, 128 * lane)
    mem.io.wmask  := port.wmask(16 * lane + 15, 16 * lane)
    mem
  }
  port.rdata  := Cat(lanes.reverse.map(_.io.rdata))
  port.rvalid := lanes.head.io.rvalid
}
