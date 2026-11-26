set part  [expr {[llength $argv] > 0 ? [lindex $argv 0] : "xc7a100tcsg324-1"}]
set n_ch  [expr {[llength $argv] > 1 ? [lindex $argv 1] : 8}]

set root  [file normalize [file join [file dirname [info script]] ..]]
set out   [file join $root build vivado]
set rpt   [file join $out reports]
file mkdir $rpt

puts "== Beamformer build: part=$part  N_CH=$n_ch =="

read_verilog -sv [list \
    $root/rtl/bf_pkg.sv \
    $root/rtl/bf_delay_line.sv \
    $root/rtl/bf_cmult.sv \
    $root/rtl/bf_adder_tree.sv \
    $root/rtl/bf_round_sat.sv \
    $root/rtl/bf_axil_regs.sv \
    $root/rtl/bf_out_fifo.sv \
    $root/rtl/bf_core.sv \
    $root/rtl/beamformer_top.sv ]
read_xdc -mode out_of_context $root/constraints/beamformer_ooc.xdc

synth_design -top beamformer_top -part $part -mode out_of_context \
             -generic N_CH=$n_ch -flatten_hierarchy rebuilt
write_checkpoint -force $out/beamformer_top_synth.dcp
report_utilization -file $rpt/utilization_synth.rpt

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force $out/beamformer_top_routed.dcp

report_utilization                          -file $rpt/utilization.rpt
report_utilization -hierarchical            -file $rpt/utilization_hier.rpt
report_timing_summary -max_paths 20         -file $rpt/timing.rpt
report_power                                -file $rpt/power.rpt
report_drc                                  -file $rpt/drc.rpt

set wns   [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set per   [get_property PERIOD [get_clocks clk]]
set fmax  [format "%.1f" [expr {1000.0 / ($per - $wns)}]]
set luts  [llength [get_cells -hier -filter {PRIMITIVE_GROUP == LUT}]]
set ffs   [llength [get_cells -hier -filter {PRIMITIVE_GROUP == FLOP_LATCH}]]
set dsps  [llength [get_cells -hier -filter {PRIMITIVE_GROUP == ARITHMETIC && REF_NAME =~ DSP*}]]
set srls  [llength [get_cells -hier -filter {REF_NAME =~ SRL*}]]

set fh [open $rpt/summary.txt w]
puts $fh "part=$part n_ch=$n_ch period_ns=$per wns_ns=$wns fmax_mhz=$fmax luts=$luts ffs=$ffs srls=$srls dsps=$dsps"
close $fh

puts ""
puts "=================================================================="
puts " Implementation complete ($part, N_CH=$n_ch)"
puts "   WNS        : $wns ns   (target period $per ns)"
puts "   Est. Fmax  : $fmax MHz"
puts "   LUT / FF   : $luts / $ffs   (SRL: $srls)"
puts "   DSP48      : $dsps"
puts "   Reports    : $rpt"
puts "=================================================================="
