if {$argc == 0} {
    puts "Usage: $argv0 <device> \[<controller>\] \[<mcu>\]"
    puts "          device: nano20k, nano20k_gsu, primer25k, mistle_gw5a_25, console60k"
    puts "      controller: snes, ds2 (primer25k and console60k), mistle (nano20k and nano20k_gsu)"
    puts "             mcu: serv (default), bl616, picorv32 (except primer25k and console60k)"
    puts "Note: Both Nano targets default to SNES and DS2 together. Use mistle for external Companion input."
    puts "      nano20k_gsu selects Super FX instead of DSPn and requires serv."
    exit 1
}

set dev [lindex $argv 0]
if {$argc >= 2} {
    set controller [lindex $argv 1]
} else {
    set controller ""
}

if {$argc >= 3} {
    set mcu [lindex $argv 2]
} else {
    set mcu "serv"
}

if {($dev eq "primer25k" || $dev eq "console60k") && $mcu eq "picorv32"} {
    error "$dev supports serv (default) or bl616"
}

# process $dev and $controller
set nano [expr {$dev eq "nano20k" || $dev eq "nano20k_gsu"}]
if {$nano} {
    set_device GW2AR-LV18QN88C8/I7 -device_version C
    set config_dir "src/$dev"
    set pin_dir "src/nano20k"
    set output_name "snestang_$dev"
    if {$controller eq "mistle"} {
        if {$mcu ne "serv"} { error "$dev mistle requires serv" }
        append config_dir "/mistle_controller"
        append pin_dir "/mistle_controller"
        append output_name "_mistle"
    }
    if {$dev eq "nano20k_gsu"} {
        if {$mcu ne "serv"} { error "nano20k_gsu requires serv" }
        add_file -type verilog "src/bsram_cache.v"
    }
    set_option -output_base_name $output_name
    add_file "$config_dir/config.vh"
    add_file -type vhdl "$config_dir/config.vhd"
    add_file -type verilog "src/snestang_top.v"
    add_file -type verilog "src/snes2hdmi.v"
    add_file -type cst "$pin_dir/snestang.cst"
    add_file -type verilog "src/nano20k/gowin_pll_hdmi.v"
    add_file -type verilog "src/nano20k/gowin_pll_snes.v"
    add_file -type verilog "src/nano20k/sdram_nano.v"
} elseif {$dev eq "primer25k"} {
    set_device GW5A-LV25MG121NC1/I0 -device_version A
    if {$controller eq "snes"} {
        add_file "src/primer25k/snes_controller/config.vh"
        add_file -type vhdl "src/primer25k/snes_controller/config.vhd"
        add_file -type cst "src/primer25k/snes_controller/snestang.cst"
    } elseif {$controller eq "ds2"} {
        add_file "src/primer25k/ds_controller/config.vh"
        add_file -type vhdl "src/primer25k/ds_controller/config.vhd"
        add_file -type cst "src/primer25k/ds_controller/snestang.cst"
    } else {
        error "Unknown controller $controller"
    }
    add_file -type verilog "src/snes2hdmi.v"
    add_file -type verilog "src/primer25k/gowin_pll_27.v"
    add_file -type verilog "src/primer25k/gowin_pll_hdmi.v"
    add_file -type verilog "src/primer25k/gowin_pll_snes.v"
    add_file -type verilog "src/sdram_cl2_3ch.v"
    add_file -type verilog "src/bsram_cache.v"
    set_option -output_base_name snestang_${dev}_${controller}
} elseif {$dev eq "mistle_gw5a_25"} {
    set controller "mistle"
    set_device GW5A-LV25LQ144C1/I0 -device_version A
    add_file "src/mistle_gw5a_25/config.vh"
    add_file -type vhdl "src/mistle_gw5a_25/config.vhd"
    add_file -type verilog "src/snestang_top.v"
    add_file -type cst "src/mistle_gw5a_25/snestang.cst"
    add_file -type verilog "src/snes2hdmi.v"
    add_file -type verilog "src/mistle_gw5a_25/gowin_pll_27.v"
    add_file -type verilog "src/mistle_gw5a_25/gowin_pll_hdmi.v"
    add_file -type verilog "src/mistle_gw5a_25/gowin_pll_snes.v"
    add_file -type verilog "src/sdram_cl2_3ch.v"
    add_file -type verilog "src/bsram_cache.v"
    set_option -output_base_name snestang_${dev}
} elseif {$dev eq "console60k"} {
    set_device GW5AT-LV60PG484AC1/I0 -device_version B
    if {$controller eq "snes"} {
        add_file "src/console60k/snes_controller/config.vh"
        add_file -type vhdl "src/console60k/snes_controller/config.vhd"
        add_file -type cst "src/console60k/snes_controller/snestang.cst"
    } elseif {$controller eq "ds2"} {
        add_file "src/console60k/ds_controller/config.vh"
        add_file -type vhdl "src/console60k/ds_controller/config.vhd"
        add_file -type cst "src/console60k/ds_controller/snestang.cst"
    } else {
        error "Unknown controller $controller"
    }
    add_file -type verilog "src/snes2hdmi.v"
    add_file -type verilog "src/console60k/gowin_pll_27.v"
    add_file -type verilog "src/console60k/gowin_pll_hdmi.v"
    add_file -type verilog "src/console60k/gowin_pll_snes.v"
    add_file -type verilog "src/sdram_cl2_3ch.v"
    add_file -type verilog "src/bsram_cache.v"
    set_option -output_base_name snestang_${dev}_${controller}
} else {
    error "Unknown device $dev"
}

if {$controller eq "mistle"} {
    add_file -type verilog "src/mistle/mcu_spi.v"
    add_file -type verilog "src/mistle/hid.v"
}

if {$mcu eq "bl616"} {
    add_file -type verilog "src/iosys/iosys_bl616.v"
    add_file -type verilog "src/iosys/uart_fractional.v"
    add_file -type verilog "src/iosys/textdisp.v"
    add_file -type verilog "src/iosys/textdisp_ram.v"
    add_file -type verilog "src/iosys/uart_fixed.v"
} elseif {$mcu eq "picorv32"} {
    add_file -type verilog "src/iosys/iosys_picorv32.v"
    add_file -type verilog "src/iosys/picorv32.v"
    add_file -type verilog "src/iosys/simplespimaster.v"
    add_file -type verilog "src/iosys/simpleuart.v"
    add_file -type verilog "src/iosys/spi_master.v"
    add_file -type verilog "src/iosys/spiflash.v"
    add_file -type verilog "src/iosys/textdisp.v"
    add_file -type verilog "src/iosys/textdisp_ram.v"
} elseif {$mcu eq "serv"} {
    add_file -type verilog "src/iosys/iosys_serv.v"
    add_file -type verilog "src/iosys/simplespimaster.v"
    add_file -type verilog "src/iosys/simpleuart.v"
    add_file -type verilog "src/iosys/spi_master.v"
    add_file -type verilog "src/iosys/spiflash.v"
    add_file -type verilog "src/iosys/textdisp.v"
    add_file -type verilog "src/iosys/textdisp_ram.v"
    add_file -type verilog "src/iosys/serv/servile/servile.v"
    add_file -type verilog "src/iosys/serv/servile/servile_mux.v"
    add_file -type verilog "src/iosys/serv/servile/servile_arbiter.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_aligner.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_alu.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_bufreg.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_bufreg2.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_compdec.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_csr.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_ctrl.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_debug.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_decode.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_immdec.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_mem_if.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_rf_if.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_rf_ram.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_rf_ram_if.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_rf_top.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_state.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_synth_wrapper.v"
    add_file -type verilog "src/iosys/serv/rtl/serv_top.v"
} else {
    error "Unknown MCU $mcu"
}

# The selected iosys source defines the MCU macro used by the top level.
if {$dev eq "primer25k" || $dev eq "console60k"} {
    add_file -type verilog "src/snestang_top.v"
}

add_file -type verilog "src/rst_sync.v"
add_file -type vhdl "src/dpram.vhd"
add_file -type vhdl "src/spram.vhd"
add_file -type vhdl "src/dpram_difclk.vhd"
add_file -type vhdl "src/65C816/ALU.vhd"
add_file -type vhdl "src/65C816/AddSubBCD.vhd"
add_file -type vhdl "src/65C816/AddrGen.vhd"
add_file -type vhdl "src/65C816/BCDAdder.vhd"
add_file -type vhdl "src/65C816/MCode.vhd"
add_file -type vhdl "src/65C816/P65816_pkg.vhd"
add_file -type vhdl "src/65C816/P65C816.vhd"
add_file -type verilog "src/CPU.v"
add_file -type verilog "src/dual_clk_fifo.v"
add_file -type verilog "src/dualshock_controller.v"
add_file -type verilog "src/gowin_dpb_cgram.v"
add_file -type verilog "src/gowin_sp_hoam.v"
add_file -type verilog "src/gowin_dpb_oam.v"
add_file -type verilog "src/hdmi2/audio_clock_regeneration_packet.sv"
add_file -type verilog "src/hdmi2/audio_info_frame.sv"
add_file -type verilog "src/hdmi2/audio_sample_packet.sv"
add_file -type verilog "src/hdmi2/auxiliary_video_information_info_frame.sv"
add_file -type verilog "src/hdmi2/hdmi.sv"
add_file -type verilog "src/hdmi2/packet_assembler.sv"
add_file -type verilog "src/hdmi2/packet_picker.sv"
add_file -type verilog "src/hdmi2/serializer.sv"
add_file -type verilog "src/hdmi2/source_product_description_info_frame.sv"
add_file -type verilog "src/hdmi2/tmds_channel.sv"
add_file -type verilog "src/main.v"
add_file -type verilog "src/ppucgram.v"
add_file -type verilog "src/ppuoam.v"
add_file -type verilog "src/ppuhoam.v"
add_file -type verilog "src/ppusprbuf.v"
add_file -type vhdl "src/PPU_PKG.vhd"
add_file -type vhdl "src/PPU.vhd"
add_file -type verilog "src/smc_parser.v"
add_file -type vhdl "src/CPU_components.vhd"
add_file -type vhdl "src/SNES.vhd"
add_file -type verilog "src/controller_adapter.sv"
add_file -type verilog "src/controller_ds2.sv"
add_file -type verilog "src/controller_snes.v"
add_file -type verilog "src/usb_hid_host/rtl/usb_hid_host.sv"
add_file -type verilog "src/usb_hid_host/rtl/ukp.sv"
add_file -type verilog "src/usb_hid_host/rtl/hid.sv"
add_file -type verilog "src/usb_hid_host/rtl/usb_hid_host_rom.v"
add_file -type vhdl "src/SMP.vhd"
add_file -type vhdl "src/SPC700/ALU.vhd"
add_file -type vhdl "src/SPC700/AddSub.vhd"
add_file -type vhdl "src/SPC700/AddrGen.vhd"
add_file -type vhdl "src/SPC700/BCDAdj.vhd"
add_file -type vhdl "src/SPC700/MCode.vhd"
add_file -type vhdl "src/SPC700/MulDiv.vhd"
add_file -type vhdl "src/SPC700/SPC700.vhd"
add_file -type vhdl "src/SPC700/SPC700_pkg.vhd"
add_file -type vhdl "src/CEGen.vhd"
add_file -type vhdl "src/DSP.vhd"
add_file -type vhdl "src/DSP_PKG.vhd"
add_file -type vhdl "src/chip/DSP/DSP_LHRomMap.vhd"
add_file -type vhdl "src/chip/DSP/DSPn.vhd"
add_file -type vhdl "src/chip/DSP/OBC1.vhd"
add_file -type vhdl "src/chip/SRTC.vhd"
add_file -type vhdl "src/chip/GSU/GSUMap.vhd"
add_file -type vhdl "src/chip/GSU/GSU_PKG.vhd"
add_file -type vhdl "src/chip/GSU/GSU.vhd"
add_file -type vhdl "src/SWRAM.vhd"
add_file -type verilog "src/uart_tx_V2.v"

if {$nano} {
    add_file -type sdc "$config_dir/snestang.sdc"
} elseif {$controller eq "mistle"} {
    add_file -type sdc "src/snestang_mistle.sdc"
} elseif {$dev eq "console60k"} {
    add_file -type sdc "src/console60k/snestang.sdc"
} else {
    add_file -type sdc "src/snestang.sdc"
}

set_option -synthesis_tool gowinsynthesis
set_option -top_module snestang_top
set_option -verilog_std sysv2017
set_option -rw_check_on_ram 1
if {$dev eq "nano20k_gsu"} {
    # Keep the PPU lookahead path to the SDRAM command register within budget.
    set_option -place_option [expr {$controller eq "mistle" ? 2 : 0}]
    set_option -route_option 1
} else {
    set_option -place_option 2
}
set_option -use_mspi_as_gpio 1
set_option -use_sspi_as_gpio 1
set_option -use_ready_as_gpio 1
set_option -use_done_as_gpio 1
set_option -use_i2c_as_gpio 1
set_option -use_cpu_as_gpio 1
set_option -multi_boot 1

run all
