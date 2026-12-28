# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
#
# Non-signoff ASAP7 7.5T predictive proxy synthesis config for VmeCoreMiniAxi
# (256 PE vs 512 PE relative area / timing / power characterization).
# Strictly PROXY / NON-SIGNOFF — never extrapolate to 12 nm commercial signoff.

export DESIGN_DIR             := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
export PLATFORM               = asap7
export DESIGN_NAME            = VmeCoreMiniAxi
export PE_CONFIG             ?= 256
export DESIGN_NICKNAME        = VmeCoreMiniAxi_pe$(PE_CONFIG)

export VME_SV                ?= $(DESIGN_DIR)/VmeCoreMiniAxi.sv
export VERILOG_FILES         ?= $(VME_SV) $(PLATFORM_DIR)/verilog/fakeram_512x128.sv $(DESIGN_DIR)/fakeram_256x128_bb.sv
export SDC_FILE              ?= $(DESIGN_DIR)/constraint.sdc
export CLK_PERIOD_PS         ?= 1250

export ADDITIONAL_LEFS        = $(PLATFORM_DIR)/lef/fakeram_512x128.lef $(PLATFORM_DIR)/lef/fakeram_256x128.lef
export ADDITIONAL_LIBS        = $(PLATFORM_DIR)/lib/NLDM/fakeram_512x128.lib $(PLATFORM_DIR)/lib/NLDM/fakeram_256x128.lib

export SYNTH_HDL_FRONTEND     = slang
ifeq ($(PE_CONFIG),512)
  _ZVT_PE_DEFINE             := -DZVT_PE512=1
else
  _ZVT_PE_DEFINE             := -DZVT_MAXCOMPUTING=1
endif
# NOTE: Do NOT pass -DTB_SUPPORT=1 here — rvv_backend_define.svh implicitly
# defines RVVI_ON when TB_SUPPORT is set, adding ~328k verification-only FFs
# (~0.220 mm^2) to zvt.sv store_mt_info FIFOs.
export VERILOG_DEFINES        = -DVLEN_256=1 -DZVE32F_ON=1 -DZVFBFWMA_ON=1 -DZVT_ON=1 $(_ZVT_PE_DEFINE) -DZVTBF16FMM_ON=1 -DZVTI16I32MM_ON=1 -DUSE_ASAP7=1 -DCOREINTNPU_STRUCTURAL_DATAPATH=1

export SYNTH_HIERARCHICAL      = 0
export SYNTH_ARGS              = -noshare
export SYNTH_MEMORY_MAX_BITS   = 32768
export SYNTH_WRAPPED_OPERATORS = 0
export SWAP_ARITH_OPERATORS    = 0
export OPENROAD_HIERARCHICAL   = 0

# Floorplan geometry (only used if PnR stages are run)
export CORE_ASPECT_RATIO      = 1.0
export CORE_MARGIN            = 2.16
export MAX_ROUTING_LAYER      = M8
export CORE_UTILIZATION       = 35
export MACRO_PLACE_HALO       = 8 8

export LEC_CHECK              = 0
export SEC_CHECK              = 0

# Multi-corner liberty mapping bridge for ASAP7 & SRAM macros
export WC_LIB_FILES           = $(WC_NLDM_LIB_FILES) $(ADDITIONAL_LIBS)
export BC_LIB_FILES           = $(BC_NLDM_LIB_FILES) $(ADDITIONAL_LIBS)
export TC_LIB_FILES           = $(TC_NLDM_LIB_FILES) $(ADDITIONAL_LIBS)

# Synthesis corner mapping (ASAP7 RVT TT default for balanced proxy synthesis)
export SYNTH_LIB_FILES       ?= $(TC_LIB_FILES)
export SYNTH_DFF_LIB_FILE   ?= $(TC_NLDM_DFF_LIB_FILE)

export ASAP7_USE_VT          ?= RVT
export CORNER                 = TC
export CORNERS                = tc wc bc
export DETAILED_METRICS       = 1
