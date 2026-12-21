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

#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>

#include "VSramTestHarness.h"
#include "VSramTestHarness__Dpi.h"
#include "gtest/gtest.h"
#include "hdl/verilog/sram_backdoor.h"
#include "verilated.h"

namespace {

using Word128 = std::array<uint32_t, 4>;

class SramTest : public ::testing::Test {
 protected:
  void SetUp() override {
    context_        = std::make_unique<VerilatedContext>();
    top_            = std::make_unique<VSramTestHarness>(context_.get());
    top_->clock     = 0;
    top_->cg_enable = 1;
    top_->enable    = 0;
    top_->write     = 0;
    top_->addr      = 0;
    top_->wmask     = 0xFFFF;
    SetWdata({0, 0, 0, 0});
    Tick();
  }

  void TearDown() override {
    if (top_) {
      top_->final();
      top_.reset();
    }
    context_.reset();
  }

  void Tick() {
    top_->clock = 0;
    top_->eval();
    top_->clock = 1;
    top_->eval();
  }

  void SetWdata(const Word128 &word) {
    for (int i = 0; i < 4; ++i) {
      top_->wdata[i] = word[i];
    }
  }

  static Word128 ToWord(const VlWide<4> &wide) { return {wide[0], wide[1], wide[2], wide[3]}; }

  void WriteWord(uint8_t addr, const Word128 &word, uint16_t wmask = 0xFFFF) {
    top_->enable = 1;
    top_->write  = 1;
    top_->addr   = addr;
    top_->wmask  = wmask;
    SetWdata(word);
    Tick();
    top_->enable = 0;
    top_->write  = 0;
  }

  std::unique_ptr<VerilatedContext> context_;
  std::unique_ptr<VSramTestHarness> top_;
};

TEST(SramBackdoorTest, UnalignedLoadAcrossTwoInterleavedRows) {
  // Two 128-bit macros serve one 256-bit TL-UL beat.
  using Handle = std::unique_ptr<void, decltype(&sram_cleanup)>;
  Handle low(sram_init(0, 32, 16, 32), sram_cleanup);
  Handle high(sram_init(16, 32, 16, 32), sram_cleanup);
  sram_clear();
  std::array<uint8_t, 64> expected{};
  for (unsigned i = 14; i < 51; ++i)
    expected[i] = i;
  ASSERT_TRUE(coreintnpu::SramBackdoorLoad(14, expected.data() + 14, 37));
  EXPECT_FALSE(coreintnpu::SramBackdoorLoad(64, expected.data(), 1));

  for (int row = 0; row < 2; ++row) {
    Word128 data;
    sram_read(low.get(), row, data.data());
    EXPECT_EQ(std::memcmp(data.data(), expected.data() + row * 32, 16), 0);
    sram_read(high.get(), row, data.data());
    EXPECT_EQ(std::memcmp(data.data(), expected.data() + row * 32 + 16, 16), 0);
  }

  const auto path = ::testing::TempDir() + "coreintnpu_interleaved_sram.bin";
  ASSERT_EQ(sram_backdoor_dump_memory(path.c_str()), 0);
  std::unique_ptr<FILE, decltype(&std::fclose)> file(std::fopen(path.c_str(), "rb"), std::fclose);
  ASSERT_NE(file, nullptr);
  std::remove(path.c_str());
  for (uint64_t addr = 0; addr < expected.size(); addr += 16) {
    uint64_t base;
    uint32_t len;
    Word128 data;
    ASSERT_EQ(std::fread(&base, sizeof(base), 1, file.get()), 1);
    ASSERT_EQ(std::fread(&len, sizeof(len), 1, file.get()), 1);
    EXPECT_EQ(base, addr);
    ASSERT_EQ(len, 16);
    ASSERT_EQ(std::fread(data.data(), 1, len, file.get()), len);
    EXPECT_EQ(std::memcmp(data.data(), expected.data() + addr, len), 0);
  }
}

TEST_F(SramTest, ReadDoesNotShootThroughAcrossClockGate) {
  const Word128 kWord0 = {0x11111110u, 0x11111111u, 0x11111112u, 0x11111113u};
  const Word128 kWord1 = {0x22222220u, 0x22222221u, 0x22222222u, 0x22222223u};
  const Word128 kWord2 = {0x33333330u, 0x33333331u, 0x33333332u, 0x33333333u};

  WriteWord(0, kWord0);
  WriteWord(1, kWord1);
  WriteWord(2, kWord2);

  // Cycle 1: read addr 0. On this edge, capture flops must see the prior
  // rdata (all zeros), NOT shoot through to kWord0.
  top_->cg_enable = 1;
  top_->enable    = 1;
  top_->write     = 0;
  top_->addr      = 0;
  Tick();
  EXPECT_EQ(top_->sram_rvalid, 1);
  EXPECT_EQ(ToWord(top_->sram_rdata), kWord0);
  EXPECT_EQ(ToWord(top_->ungated_captured), (Word128{0, 0, 0, 0}));
  EXPECT_EQ(ToWord(top_->gated_captured), (Word128{0, 0, 0, 0}));

  // Cycle 2: read addr 1. Capture flops must observe kWord0 from cycle 1.
  top_->addr = 1;
  Tick();
  EXPECT_EQ(top_->sram_rvalid, 1);
  EXPECT_EQ(ToWord(top_->sram_rdata), kWord1);
  EXPECT_EQ(ToWord(top_->ungated_captured), kWord0);
  EXPECT_EQ(ToWord(top_->gated_captured), kWord0);

  // Cycle 3: read addr 2 with clock gate disabled (msb of kWord1 is 0 so
  // cg_en_eff == 0). Ungated flop captures kWord1; gated flop holds kWord0.
  top_->cg_enable = 0;
  top_->addr      = 2;
  Tick();
  EXPECT_EQ(top_->sram_rvalid, 1);
  EXPECT_EQ(ToWord(top_->sram_rdata), kWord2);
  EXPECT_EQ(ToWord(top_->ungated_captured), kWord1);
  EXPECT_EQ(ToWord(top_->gated_captured), kWord0);

  // Cycle 4: re-enable clock gate without issuing a new read. Both flops
  // capture kWord2.
  top_->cg_enable = 1;
  top_->enable    = 0;
  Tick();
  EXPECT_EQ(top_->sram_rvalid, 0);
  EXPECT_EQ(ToWord(top_->ungated_captured), kWord2);
  EXPECT_EQ(ToWord(top_->gated_captured), kWord2);
}

TEST_F(SramTest, BackdoorLoadAndByteWriteMask) {
  const Word128 kInit = {0x03020100u, 0x07060504u, 0x0B0A0908u, 0x0F0E0D0Cu};
  uint8_t bytes[16];
  std::memcpy(bytes, kInit.data(), sizeof(bytes));
  ASSERT_TRUE(coreintnpu::SramBackdoorLoad(/*global_addr=*/3 * 16, bytes, sizeof(bytes)));

  top_->enable = 1;
  top_->write  = 0;
  top_->addr   = 3;
  Tick();
  EXPECT_EQ(ToWord(top_->sram_rdata), kInit);

  // Overwrite bytes 1, 4, and 15 only.
  const Word128 kPatch = {0xAABBCCDDu, 0x11223344u, 0x55667788u, 0x99EEFF00u};
  const uint16_t kMask = (1u << 1) | (1u << 4) | (1u << 15);
  WriteWord(3, kPatch, kMask);

  top_->enable = 1;
  top_->write  = 0;
  top_->addr   = 3;
  Tick();
  const Word128 kExpected = {0x0302CC00u, 0x07060544u, 0x0B0A0908u, 0x990E0D0Cu};
  EXPECT_EQ(ToWord(top_->sram_rdata), kExpected);
}

}  // namespace

int main(int argc, char **argv) {
  ::testing::InitGoogleTest(&argc, argv);
  return RUN_ALL_TESTS();
}
