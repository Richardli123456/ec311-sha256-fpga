# Batch: vivado -mode batch -source scripts/build.tcl
source [file join [file dirname [info script]] project.tcl]
set results [file join $root results]
file mkdir $results
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
set status [get_property STATUS [get_runs impl_1]]
if {![string match {write_bitstream Complete*} $status]} {
    error "Implementation failed: $status"
}
open_run impl_1
report_timing_summary -file [file join $results timing.rpt]
report_utilization -file [file join $results utilization.rpt]
report_drc -file [file join $results drc.rpt]
foreach delay_type {max min} {
    set worst [get_timing_paths -delay_type $delay_type -max_paths 1 -nworst 1]
    if {![llength $worst] || [get_property SLACK $worst] < 0} {
        error "Timing failed for delay type $delay_type"
    }
}
file copy -force [file join [get_property DIRECTORY [get_runs impl_1]] sha256_top.bit] [file join $results sha256_top.bit]
puts "BUILD PASS: bitstream and post-route reports are in $results"
