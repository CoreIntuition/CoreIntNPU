# Copyright 2026 CoreIntuition
# SPDX-License-Identifier: Apache-2.0
#
# Functional SDC for VmeCoreMiniAxi on ASAP7 7.5T (Proxy / Non-Signoff).

current_design VmeCoreMiniAxi

set clk_name io_aclk
set clk_port_name io_aclk
set clk_period 1250
if {[info exists ::env(CLK_PERIOD_PS)]} {
  set clk_period $::env(CLK_PERIOD_PS)
}

set clk_port [get_ports $clk_port_name]
create_clock -name $clk_name -period $clk_period $clk_port

set clk_io_name vclk_$clk_name
create_clock -name $clk_io_name -period $clk_period

set_clock_uncertainty -setup [expr {$clk_period * 0.05}] [all_clocks]
set_clock_uncertainty -hold 30 [all_clocks]
set_clock_transition 20 [get_clocks $clk_name]
set_input_transition 25 [all_inputs -no_clocks]

set_load -pin_load 5.0 [all_outputs]

set te_port [get_ports -quiet io_te]
if {[llength $te_port] > 0} {
  set_case_analysis 0 $te_port
  set_false_path -from $te_port
}

set_false_path -from [get_ports -quiet io_aresetn]
set_false_path -from [get_ports -quiet io_boot_addr*]
set_false_path -from [get_ports -quiet {io_irq io_timer_irq io_software_irq}]
set_false_path -to [get_ports -quiet {io_halted io_fault io_wfi}]

set_false_path -from [get_ports -quiet {io_dm_req_valid io_dm_req_bits_* io_dm_rsp_ready}]
set_false_path -to   [get_ports -quiet {io_dm_req_ready io_dm_rsp_valid io_dm_rsp_bits_*}]

set soft_rst_pins [get_pins -hier -quiet {*/*dmcontrol*1*/Q */*resetReg*0*/Q}]
if {[llength $soft_rst_pins] > 0} {
  set_false_path -from $soft_rst_pins
}

group_path -name INPUTS -from [all_inputs -no_clocks]
group_path -name OUTPUTS -to [all_outputs]
group_path -name COMBO -from [all_inputs -no_clocks] -to [all_outputs]

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  -max [expr {$clk_period * 0.35}] -clock $clk_io_name $non_clock_inputs
set_output_delay -max [expr {$clk_period * 0.35}] -clock $clk_io_name [all_outputs]
set_input_delay  -min [expr {$clk_period * 0.05}] -clock $clk_io_name $non_clock_inputs
set_output_delay -min [expr {$clk_period * 0.05}] -clock $clk_io_name [all_outputs]
