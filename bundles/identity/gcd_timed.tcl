# fresh-eda-suite identity check: OpenROAD's own gcd_nangate45 flow test, timed per step, plus
# the results that a baseline and a patched build must agree on.
#
# Run from OpenROAD's test/ directory, with RESULTS_DIR set to an empty directory:
#   openroad -no_init -no_splash -exit -metrics $RESULTS_DIR/metrics.json gcd_timed.tcl
# The flow writes its own results there (gcd_nangate45_route-tcl.def after detailed routing,
# gcd_nangate45_route_drc-tcl.rpt). This script adds final.def (after antenna repair and fill),
# sta.rpt (the flow's final timing reports), drv.txt and times.txt (milliseconds per step).

set fes_out $::env(RESULTS_DIR)
set fes_times [dict create]

proc fes_enter { cmd op } {
  global fes_start
  set fes_start([lindex $cmd 0]) [clock milliseconds]
}

proc fes_leave { cmd code result op } {
  global fes_start fes_times
  set name [lindex $cmd 0]
  dict incr fes_times $name [expr { [clock milliseconds] - $fes_start($name) }]
}

foreach fes_cmd {global_placement detailed_placement clock_tree_synthesis repair_design
  repair_timing global_route detailed_route repair_antennas extract_parasitics} {
  if { [llength [info commands $fes_cmd]] } {
    trace add execution $fes_cmd enter fes_enter
    trace add execution $fes_cmd leave fes_leave
  }
}

set fes_t0 [clock milliseconds]
source gcd_nangate45.tcl
dict set fes_times flow [expr { [clock milliseconds] - $fes_t0 }]

write_def [file join $fes_out final.def]

set fes_t0 [clock milliseconds]
set fes_sta [file join $fes_out sta.rpt]
report_checks -path_delay min_max -format full_clock_expanded \
  -fields {input_pin slew capacitance} -digits 3 > $fes_sta
report_worst_slack -min -digits 3 >> $fes_sta
report_worst_slack -max -digits 3 >> $fes_sta
report_tns -digits 3 >> $fes_sta
report_check_types -max_slew -max_capacitance -max_fanout -violators -digits 3 >> $fes_sta
dict set fes_times sta_reports [expr { [clock milliseconds] - $fes_t0 }]

set fes_file [open [file join $fes_out drv.txt] w]
puts $fes_file "final_drvs [detailed_route_num_drvs]"
close $fes_file

set fes_file [open [file join $fes_out times.txt] w]
dict for {fes_name fes_ms} $fes_times {
  puts $fes_file "$fes_name $fes_ms"
}
close $fes_file
