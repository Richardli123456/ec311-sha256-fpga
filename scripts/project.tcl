# From Vivado: source {path/to/scripts/project.tcl}
# Create once or reopen the local project, then refresh its source sets.
set root [file normalize [file join [file dirname [info script]] ..]]
set project_file [file join $root vivado sha256.xpr]
if {[current_project -quiet] eq ""} {
    if {[file exists $project_file]} {
        open_project $project_file
    } else {
        create_project sha256 [file dirname $project_file] -part xc7a100tcsg324-1
    }
} elseif {[file normalize [get_property DIRECTORY [current_project]]] ne [file dirname $project_file] ||
          [get_property NAME [current_project]] ne "sha256"} {
    error "Close the other Vivado project before opening the SHA-256 project."
}
set_property target_language Verilog [current_project]
foreach {setname pattern} {sources_1 rtl/*.v constrs_1 constraints/*.xdc sim_1 sim/*.sv} {
    foreach path [glob -nocomplain -directory $root $pattern] {
        if {![llength [get_files -quiet -of_objects [get_filesets $setname] [file tail $path]]]} {
            add_files -norecurse -fileset $setname [list $path]
        }
    }
}
set_property top sha256_top [get_filesets sources_1]
if {[llength [get_files -quiet *tb_board.sv]]} {
    set_property top tb_board [get_filesets sim_1]
    set_property xsim.simulate.runtime all [get_filesets sim_1]
}
update_compile_order -fileset sources_1
