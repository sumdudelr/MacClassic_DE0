package require ::quartus::project

# First argument is the Quartus project name.
set project [lindex $argv 0]

project_open $project

# Write assignments to a TSV file.
set output [open "quartus_sources.tsv" w]

foreach type {
    VERILOG_FILE
    SYSTEMVERILOG_FILE
    VHDL_FILE
    SEARCH_PATH
    VERILOG_MACRO
} {
    set assignments [get_all_global_assignments -name $type]

    foreach_in_collection assignment $assignments {
        set value [lindex $assignment 2]

        puts $output "$type\t$value"
    }
}

close $output

project_close