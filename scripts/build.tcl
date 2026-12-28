# build.tcl: place and route tensor_mac_top on the Cmod A7-35T part and find its fastest clock.
#
#   mkdir build; cd build
#   vivado -mode batch -source ../scripts/build.tcl                      (all three sizes)
#   vivado -mode batch -source ../scripts/build.tcl -tclargs 4 8 8       (one size: N DW K)
#
# Out of context: at N = 4 the top has more port bits than the package has I/O pins, so no size gets
# pads and only register-to-register paths are timed. Every period is a full run (synth, opt, place, route,
# default settings) in its own Vivado process: in one long session, synthesis once dropped the whole
# datapath, and an empty design meets any clock. Fmax is the tightest period that met setup, hold and
# pulse width after route.
# Everything lands in build/: results.md (one row per size), and per size a folder with runs.csv
# (every period tried) and one folder of reports per period. Sizes don't share files, so two can be
# built at the same time from two folders inside build/ (each run peaks near 2.5 GB of memory).

set part xc7a35tcpg236-1
set top  tensor_mac_top
set start 5.0   ;# ns, first period tried
set step 0.1    ;# ns, resolution of the search
set give_up 3   ;# stop after this many failed periods in a row below the best one

set root  [file normalize [file join [file dirname [info script]] ..]]
set out   [file join $root build]
set self  [file normalize [info script]]
file mkdir $out
set_param general.maxThreads 8

set f [open [file join $root rtl files.f]]
set sources {}
foreach line [split [read $f] "\n"] {
    set line [string trim $line]
    if {$line ne "" && ![string match "#*" $line]} { lappend sources [file join $root $line] }
}
close $f

proc save {path text} { set f [open $path w]; puts $f $text; close $f }

# "Used" column of one row of report_utilization.
proc used {report row} {
    if {![regexp -line "^\\| $row\\*? +\\| +(\[0-9.\]+) " $report -> n]} { error "no '$row' in the utilization report" }
    return $n
}

# Number of entries one check_timing section found.
proc found {report check} {
    if {![regexp "checking $check \\((\\d+)\\)" $report -> n]} { error "no '$check' in check_timing" }
    return $n
}

# One full run in this process, reports into the current folder. Returns a dict with the numbers.
proc build {n dw k period} {
    global part top sources
    set dir [pwd]
    puts "\n#### N=$n DW=$dw K=$k period=$period ns"
    set crit0 [get_msg_config -count -severity {CRITICAL WARNING}]

    create_project -in_memory -part $part
    read_verilog -sv $sources
    # The clock is assumed to come from a global buffer, so its skew is timed as on a real clock tree.
    save $dir/clock.xdc "create_clock -name clk -period $period \[get_ports clk_i\]
set_property HD.CLK_SRC BUFGCTRL_X0Y0 \[get_ports clk_i\]"
    read_xdc -mode out_of_context $dir/clock.xdc

    synth_design -top $top -part $part -mode out_of_context -generic N=$n -generic DW=$dw -generic K=$k
    set latches [llength [all_latches -quiet]]
    opt_design
    place_design
    route_design

    write_checkpoint -force $dir/routed.dcp
    report_utilization -file $dir/utilization.rpt
    report_utilization -hierarchical -file $dir/utilization_hier.rpt
    report_timing_summary -max_paths 10 -file $dir/timing.rpt
    report_timing -max_paths 100 -unique_pins -path_type summary -file $dir/paths.rpt
    report_route_status -file $dir/route.rpt
    report_drc -file $dir/drc.rpt
    report_methodology -file $dir/methodology.rpt

    set sum [report_timing_summary -no_detailed_paths -return_string]
    set num {(-?[0-9.]+)}
    if {![regexp "Design Timing Summary.*?-------\\s+$num\\s+$num\\s+\\d+\\s+\\d+\\s+$num\\s+$num\\s+\\d+\\s+\\d+\\s+$num\\s" \
            $sum -> wns tns whs ths wpws]} { error "timing summary not understood" }
    set chk  [check_timing -return_string]
    set util [report_utilization -return_string]
    set path [get_timing_paths -delay_type max]

    set r [dict create N $n DW $dw K $k period $period wns $wns whs $whs wpws $wpws \
        met [expr {$wns >= 0 && $whs >= 0 && $wpws >= 0}] \
        lut [used $util "Slice LUTs"] lutram [used $util "LUT as Memory"] ff [used $util "Slice Registers"] \
        dsp [used $util "DSPs"] bram [used $util "Block RAM Tile"] latches $latches \
        no_clock [found $chk no_clock] unconstrained [found $chk unconstrained_internal_endpoints] \
        crit [expr {[get_msg_config -count -severity {CRITICAL WARNING}] - $crit0}] \
        levels [get_property LOGIC_LEVELS $path] \
        from [format %s [get_property STARTPOINT_PIN $path]] to [format %s [get_property ENDPOINT_PIN $path]]]
    if {![regexp {nets with routing errors[ .]*: +(\d+) :} [report_route_status -return_string] -> unrouted]} {
        error "route status not understood"
    }
    # Nothing of the datapath may be optimized away: every bit of the output register, and one DSP per PE.
    set out_bits [llength [get_cells -quiet out_c_reg*]]
    set acc_w [expr {2*$dw + ($k <= 1 ? 1 : int(ceil(log($k)/log(2) - 1e-9)))}]
    if {$out_bits != $n*$n*$acc_w || [dict get $r dsp] != $n*$n} {
        error "datapath missing: $out_bits output register bits, [dict get $r dsp] DSPs in $dir"
    }
    close_project

    # Timing may fail, that is the search. None of these may.
    dict with r {
        if {$latches || $no_clock || $unconstrained || $crit || $unrouted} {
            error "latches=$latches no_clock=$no_clock unconstrained=$unconstrained critical warnings=$crit routing errors=$unrouted in $dir"
        }
    }
    return $r
}

# Child process: one run, result left in result.txt.
if {[lindex $argv 0] eq "run"} {
    set result [build {*}[lrange $argv 1 end]]
    save result.txt $result
    return
}
set sizes [expr {[llength $argv] == 3 ? [list $argv] : {{2 8 8} {4 8 8} {4 16 4}}}]

# Start one run in a fresh Vivado and read its numbers back.
proc spawn {n dw k period} {
    global out self
    set dir [file join $out N${n}_DW${dw}_K${k} $period]
    file delete -force $dir
    file mkdir $dir
    set back [pwd]
    cd $dir
    set failed [catch {exec -ignorestderr [info nameofexecutable] -mode batch -nojournal -log vivado.log \
        -source $self -tclargs run $n $dw $k $period > console.txt} msg]
    cd $back
    if {$failed || ![file exists $dir/result.txt]} { error "run failed, see $dir/console.txt: $msg" }
    set f [open $dir/result.txt]; set r [string trim [read $f]]; close $f
    puts "N=$n DW=$dw K=$k  $period ns  slack [dict get $r wns]  [expr {[dict get $r met] ? {met} : {failed}}]"
    return $r
}

# Build once per period and remember the result.
proc run_once {size period} {
    global tried csv
    if {![info exists tried($size,$period)]} {
        set r [spawn {*}$size $period]
        set tried($size,$period) $r
        if {[tell $csv] == 0} { puts $csv [join [dict keys $r] ,] }
        puts $csv [join [dict values $r] ,]
        flush $csv
    }
    return $tried($size,$period)
}

proc fmt {ns} { format %.1f $ns }

set table "| N | DW | K | Period (ns) | Fmax (MHz) | WNS (ns) | LUT | of which LUTRAM | FF | DSP | BRAM | Worst path |
|---|---|---|---|---|---|---|---|---|---|---|---|"

foreach size $sizes {
    set dir $out/N[lindex $size 0]_DW[lindex $size 1]_K[lindex $size 2]
    file mkdir $dir
    set csv [open $dir/runs.csv w]

    # Close in: ask next for the delay the last run reached, until that period was already tried.
    set best ""
    set p [fmt $start]
    while {![info exists tried($size,$p)]} {
        set r [run_once $size $p]
        if {[dict get $r met] && ($best eq "" || $p < $best)} { set best $p }
        set p [fmt [expr {ceil(($p - [dict get $r wns]) / $step - 1e-6) * $step}]]
    }
    if {$best eq ""} { error "no period met timing for $size" }

    # Then tighten one step at a time from the best period.
    set fails 0
    set p [fmt [expr {$best - $step}]]
    while {$fails < $give_up} {
        if {[dict get [run_once $size $p] met]} { set best $p; set fails 0 } else { incr fails }
        set p [fmt [expr {$p - $step}]]
    }

    dict with tried($size,$best) {
        save $dir/result.md "| $N | $DW | $K | $period | [format %.1f [expr {1000.0 / $period}]] | $wns | $lut | $lutram | $ff | $dsp | $bram | `$from` to `$to` |"
    }
    close $csv
}

# The table holds every size built so far.
foreach row [lsort [glob $out/N*/result.md]] {
    set f [open $row]; append table "\n" [string trim [read $f]]; close $f
}
save $out/results.md $table
puts "\n$table"
