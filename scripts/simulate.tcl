# Run all three behavioral testbenches using Vivado's project simulation flow.
source [file join [file dirname [info script]] project.tcl]
set simset [get_filesets sim_1]
set_property xsim.simulate.runtime all $simset
file mkdir [file join $root results]
set sim_log [file join $root vivado sha256.sim sim_1 behav xsim simulate.log]
foreach bench {tb_core tb_io tb_board} {
    set_property top $bench $simset
    update_compile_order -fileset sim_1
    launch_simulation -simset sim_1 -mode behavioral
    close_sim
    set fp [open $sim_log r]
    set transcript [read $fp]
    close $fp
    file copy -force $sim_log [file join $root results ${bench}.log]
    if {![regexp -line [format {^PASS.*%s} $bench] $transcript]} {
        error "Missing PASS for $bench. See results/${bench}.log."
    }
}
set_property top tb_board $simset
puts "SIMULATION PASS: tb_core, tb_io and tb_board"
