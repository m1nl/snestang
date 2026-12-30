# Run from the repository root with tclsh tests/gowin_boards.tcl.
# Collect the actual Gowin source order without launching synthesis.
proc set_device {args} {}
proc set_option {key value} {
    if {$key eq "-output_base_name"} { set ::output_base $value }
}
proc run {args} {}
proc add_file {args} {
    set path [lindex $args end]
    if {![file exists $path]} { error "Missing build input $path" }
    lappend ::files $path
}

proc read_file {path} {
    set channel [open $path]
    set contents [read $channel]
    close $channel
    return $contents
}

proc check_config {dir cst_file} {
    set header [read_file $dir/config.vh]
    set package [read_file $dir/config.vhd]
    foreach {line key value} [regexp -all -inline {constant\s+(\w+)\s*:\s*boolean\s*:=\s*(true|false)} $package] {
        # ROM packing is local to the VHDL DSPn implementation.
        if {$key eq "DSP_PACK_DATA_ROM"} {
            if {($value eq "true") != [regexp {^src/nano20k(/|$)} $dir]} {
                error "$dir has incorrect DSPn ROM packing"
            }
            continue
        }
        set enabled [regexp -line [format {^`define\s+%s\M} $key] $header]
        if {$enabled != ($value eq "true")} { error "$dir disagrees on $key" }
    }

    set cst [read_file $cst_file]
    foreach {line net pin} [regexp -line -all -inline {^IO_LOC\s+"([^"]+)"\s+(\w+);} $cst] {
        if {[info exists pins($net)] || [info exists used($pin)]} { error "$dir duplicates $net or $pin" }
        set pins($net) $pin
        set used($pin) 1
    }
    if {[string match "src/nano20k*" $dir]} {
        foreach {net pin} {s0 87 s1 88 led[0] 15 led[1] 16} {
            if {$pins($net) ne $pin} { error "$dir expected $net on pin $pin" }
        }
    }
    if {[string match "src/console60k/*" $dir]} {
        foreach {net pin} {usb_dp[0] M15 usb_dn[0] M16 usb_dp[1] H13 usb_dn[1] G13} {
            if {$pins($net) ne $pin} { error "$dir expected $net on pin $pin" }
        }
    }
    foreach net {sd_clk sd_cmd sd_dat0 sd_dat1 sd_dat2 sd_dat3 flash_spi_cs_n flash_spi_clk
                 flash_spi_miso flash_spi_mosi flash_spi_wp_n flash_spi_hold_n led[0] led[1]} {
        if {![info exists pins($net)]} { error "$dir missing $net" }
    }
}

proc check_board {board pad cpu} {
    set argv [list $board $pad]
    if {$cpu ne "serv"} { lappend argv $cpu }
    set argc [llength $argv]
    set ::files {}
    set ::output_base ""
    source build.tcl

    set dir src/$board
    if {$pad ne ""} { append dir /[expr {$pad eq "ds2" ? "ds" : $pad}]_controller }
    set cst_file [string map {nano20k_gsu nano20k} $dir]/snestang.cst
    if {[lsearch -all -inline $::files *.cst] ne $cst_file} { error "Wrong pin file for $dir" }
    if {$board in {nano20k nano20k_gsu}} {
        if {[lsearch -all -inline $::files *.sdc] ne "$dir/snestang.sdc"} {
            error "Expected one Nano timing file for $dir"
        }
        set expected snestang_$board
        if {$pad eq "mistle"} { append expected _mistle }
        if {$::output_base ne $expected} { error "Expected output $expected" }
        if {("src/bsram_cache.v" in $::files) != ($board eq "nano20k_gsu")} {
            error "Wrong cache selection for $dir"
        }
    }
    foreach file {src/mistle/mcu_spi.v src/mistle/hid.v} {
        if {($file in $::files) != ($pad eq "mistle")} { error "Wrong $file selection for $board $pad" }
    }
    foreach name {config.vh config.vhd} {
        if {"$dir/$name" ni $::files} { error "Wrong $name for $board $pad" }
    }
    if {$cpu eq "serv"} { check_config $dir $cst_file }

    # Elaborate the board wiring and selected IOSys. Skip unrelated mixed-language IP.
    set rtl {}
    foreach path $::files {
        if {$board eq "console60k" && [string match "src/usb_hid_host/rtl/*" $path]} {
            lappend rtl $path
        }
        if {[regexp {/(iosys_[^/]+|snestang_top|sdram_cl2_3ch|sdram_nano|bsram_cache|rst_sync|controller_snes|controller_ds2|dualshock_controller|mistle/mcu_spi|mistle/hid)\.s?v$} $path]} {
            lappend rtl $path
        }
    }
    set cmd [list iverilog -g2012 -I$dir -s snestang_top]
    set code [exec {*}$cmd -E -o - {*}$rtl]
    if {$board in {nano20k nano20k_gsu}} {
        set companion [expr {$pad eq "mistle"}]
        if {[regexp {controller_snes\s+joy1_snes} $code] != !$companion ||
            [regexp {controller_ds2\s+joy1_ds2} $code] != !$companion ||
            [regexp {mistle_hid\s*#\(\s*\.SWAP_AB_XY\(1\)\s*\)\s+hid} $code] != $companion} {
            error "Wrong controller configuration for $dir"
        }
        set gsu [expr {$board eq "nano20k_gsu"}]
        if {![regexp {parameter USE_DSPn = ([01]);} $code -> use_dsp] ||
            ![regexp {parameter USE_GSU = ([01]);} $code -> use_gsu] ||
            ![regexp {\.VRAM_LOOKAHEAD\(USE_GSU\)} $code] ||
            $use_dsp != !$gsu || $use_gsu != $gsu ||
            [regexp {bsram_cache bsram_cache_inst} $code] != $gsu} {
            error "Wrong cartridge configuration for $dir"
        }
    }
    if {![regexp {\m(iosys_\w+)\s*#\([^;]+\)\s+iosys\s*\(} $code -> selected] ||
        $selected ne "iosys_$cpu" || "src/iosys/iosys_$cpu.v" ni $rtl} {
        error "Incorrect MCU selection for $board $pad $cpu"
    }
    exec {*}$cmd -i -tnull {*}$rtl
    if {$board eq "console60k"} {
        if {[lsearch -all -inline $::files *.sdc] ne "src/console60k/snestang.sdc" || [string first "usb_pull_" $code] >= 0} {
            error "Incorrect USB constraints or pull controls for $dir"
        }
        set channel [file tempfile sim]
        close $channel
        try {
            exec iverilog -g2012 -i -I$dir -s console60k_usb_tb -o $sim {*}$rtl tests/console60k_usb_tb.sv
            puts [exec vvp $sim]
        } finally {
            file delete $sim
        }
    }
    puts "PASS $board $pad $cpu"
}

foreach board {nano20k nano20k_gsu} {
    check_board $board "" serv
    check_board $board mistle serv
}

foreach board {primer25k console60k} {
    foreach pad {snes ds2} {
        foreach cpu {serv bl616} {
            check_board $board $pad $cpu
        }
        if {![catch {check_board $board $pad picorv32} message] ||
            $message ne "$board supports serv (default) or bl616"} {
            error "Expected $board to reject PicoRV32 before synthesis"
        }
    }
}
