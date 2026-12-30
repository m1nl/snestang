// Tang Nano 20K: 27 MHz oscillator; PLL ratios match gowin_pll_*.v.
create_clock -name sys_clk -period 37.037037 -waveform {0 18.518519} [get_ports {sys_clk}]

// HDMI PLL: 27 * 55 / 4 = 371.25 MHz; CLKDIV divides by five.
create_generated_clock -name hclk5 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 55 -divide_by 4 [get_nets {hclk5}]
create_generated_clock -name hclk -source [get_nets {hclk5}] -master_clock hclk5 -divide_by 5 [get_nets {hclk}]

// HDMI CLKOUTD feeds the SNES PLL. Both SDRAM and SNES use this reference.
create_generated_clock -name snes_ref -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 55 -divide_by 48 [get_nets {snes_ref}]
create_generated_clock -name fclk -source [get_nets {snes_ref}] -master_clock snes_ref -multiply_by 25 -divide_by 9 [get_nets {fclk}]
create_generated_clock -name mclk -source [get_nets {snes_ref}] -master_clock snes_ref -multiply_by 25 -divide_by 36 [get_nets {mclk}]

// Fractional audio divider: the shortest full period is 1546 pixel clocks.
// Treat this as a base clock because the accumulator has no fixed divide ratio.
create_clock -name clk_audio -period 20821.548822 -waveform {0 10410.774411} [get_nets {s2h/clk_audio}]

create_clock -name mcu_clk -period 50 -waveform {0 25} [get_ports {mcu_clk}] -add

set_clock_groups -asynchronous -group [get_clocks {sys_clk snes_ref mclk fclk}] -group [get_clocks {hclk hclk5}] -group [get_clocks {clk_audio}] -group [get_clocks {mcu_clk}]

// Default transfer budget between the SNES and SDRAM.
set_multicycle_path 3 -setup -end -from [get_clocks {mclk}] -to [get_clocks {fclk}]
set_multicycle_path 2 -hold -end -from [get_clocks {mclk}] -to [get_clocks {fclk}]

// Cycle-4 alignment: refresh checks live VRAM lookahead at cycle 2.
// Request, address and write enable are registered. Write data is sampled live.
set_multicycle_path 2 -setup -end -from [get_nets {vram?_req vram?_addr_sd* vram?_we_n_r}] -to [get_clocks {fclk}]
set_multicycle_path 1 -hold -end -from [get_nets {vram?_req vram?_addr_sd* vram?_we_n_r}] -to [get_clocks {fclk}]

// Cache requests may be captured on the first fast clock after launch.
set_multicycle_path 1 -setup -end -from [get_nets {bsram_*}] -to [get_clocks {fclk}]
set_multicycle_path 0 -hold -end -from [get_nets {bsram_*}] -to [get_clocks {fclk}]

// Default return budget from SDRAM to the SNES.
set_multicycle_path 3 -setup -start -from [get_clocks {fclk}] -to [get_clocks {mclk}]
set_multicycle_path 2 -hold -start -from [get_clocks {fclk}] -to [get_clocks {mclk}]

// P65C816 registers gated by the CPU enable. Keep RDY_IN_DELAYED,
// OLD_NMI_N, NMI_SYNC, WAIExec and STPExec single-cycle in both directions.
set_multicycle_path 2 -setup -end -from [get_regs {
    main/SNES/CPU/P65C816/A_* main/SNES/CPU/P65C816/X_* main/SNES/CPU/P65C816/Y_* main/SNES/CPU/P65C816/SP_*
    main/SNES/CPU/P65C816/T_* main/SNES/CPU/P65C816/D_* main/SNES/CPU/P65C816/P_* main/SNES/CPU/P65C816/IR_*
    main/SNES/CPU/P65C816/DR_* main/SNES/CPU/P65C816/PBR_* main/SNES/CPU/P65C816/DBR_* main/SNES/CPU/P65C816/STATE_*
    main/SNES/CPU/P65C816/oldXF_s* main/SNES/CPU/P65C816/IsResetInterrupt_s* main/SNES/CPU/P65C816/IsNMIInterrupt_s*
    main/SNES/CPU/P65C816/IsIRQInterrupt_s* main/SNES/CPU/P65C816/GotInterrupt_s* main/SNES/CPU/P65C816/AddrGen/?*
    main/SNES/CPU/P65C816/MCode/ADDR_*
}] -to [get_regs {
    main/SNES/CPU/P65C816/A_* main/SNES/CPU/P65C816/X_* main/SNES/CPU/P65C816/Y_* main/SNES/CPU/P65C816/SP_*
    main/SNES/CPU/P65C816/T_* main/SNES/CPU/P65C816/D_* main/SNES/CPU/P65C816/P_* main/SNES/CPU/P65C816/IR_*
    main/SNES/CPU/P65C816/DR_* main/SNES/CPU/P65C816/PBR_* main/SNES/CPU/P65C816/DBR_* main/SNES/CPU/P65C816/STATE_*
    main/SNES/CPU/P65C816/oldXF_s* main/SNES/CPU/P65C816/IsResetInterrupt_s* main/SNES/CPU/P65C816/IsNMIInterrupt_s*
    main/SNES/CPU/P65C816/IsIRQInterrupt_s* main/SNES/CPU/P65C816/GotInterrupt_s* main/SNES/CPU/P65C816/AddrGen/?*
    main/SNES/CPU/P65C816/MCode/ADDR_*
}]
set_multicycle_path 1 -hold -end -from [get_regs {
    main/SNES/CPU/P65C816/A_* main/SNES/CPU/P65C816/X_* main/SNES/CPU/P65C816/Y_* main/SNES/CPU/P65C816/SP_*
    main/SNES/CPU/P65C816/T_* main/SNES/CPU/P65C816/D_* main/SNES/CPU/P65C816/P_* main/SNES/CPU/P65C816/IR_*
    main/SNES/CPU/P65C816/DR_* main/SNES/CPU/P65C816/PBR_* main/SNES/CPU/P65C816/DBR_* main/SNES/CPU/P65C816/STATE_*
    main/SNES/CPU/P65C816/oldXF_s* main/SNES/CPU/P65C816/IsResetInterrupt_s* main/SNES/CPU/P65C816/IsNMIInterrupt_s*
    main/SNES/CPU/P65C816/IsIRQInterrupt_s* main/SNES/CPU/P65C816/GotInterrupt_s* main/SNES/CPU/P65C816/AddrGen/?*
    main/SNES/CPU/P65C816/MCode/ADDR_*
}] -to [get_regs {
    main/SNES/CPU/P65C816/A_* main/SNES/CPU/P65C816/X_* main/SNES/CPU/P65C816/Y_* main/SNES/CPU/P65C816/SP_*
    main/SNES/CPU/P65C816/T_* main/SNES/CPU/P65C816/D_* main/SNES/CPU/P65C816/P_* main/SNES/CPU/P65C816/IR_*
    main/SNES/CPU/P65C816/DR_* main/SNES/CPU/P65C816/PBR_* main/SNES/CPU/P65C816/DBR_* main/SNES/CPU/P65C816/STATE_*
    main/SNES/CPU/P65C816/oldXF_s* main/SNES/CPU/P65C816/IsResetInterrupt_s* main/SNES/CPU/P65C816/IsNMIInterrupt_s*
    main/SNES/CPU/P65C816/IsIRQInterrupt_s* main/SNES/CPU/P65C816/GotInterrupt_s* main/SNES/CPU/P65C816/AddrGen/?*
    main/SNES/CPU/P65C816/MCode/ADDR_*
}]

// Only the selected DMA sources feeding P, PCr, A, T, X and Y get two cycles.
set_multicycle_path 2 -setup -end -from [get_regs {
    main/SNES/CPU/HDMA_CH_WORK_* main/SNES/CPU/MDMAEN_* main/SNES/CPU/A1T_A1T_RAMREG_*
    main/SNES/CPU/A2A_A2A_RAMREG_* main/SNES/CPU/DAS_DAS_RAMREG_* main/SNES/CPU/HDMA_RUN_s* main/SNES/CPU/DMA_RUN_s*
    main/SNES/CPU/HDS_* main/SNES/CPU/DS_*
}] -to [get_regs {
    main/SNES/CPU/P65C816/P_* main/SNES/CPU/P65C816/AddrGen/PCr_* main/SNES/CPU/P65C816/A_*
    main/SNES/CPU/P65C816/T_* main/SNES/CPU/P65C816/X_* main/SNES/CPU/P65C816/Y_*
}]
set_multicycle_path 1 -hold -end -from [get_regs {
    main/SNES/CPU/HDMA_CH_WORK_* main/SNES/CPU/MDMAEN_* main/SNES/CPU/A1T_A1T_RAMREG_*
    main/SNES/CPU/A2A_A2A_RAMREG_* main/SNES/CPU/DAS_DAS_RAMREG_* main/SNES/CPU/HDMA_RUN_s* main/SNES/CPU/DMA_RUN_s*
    main/SNES/CPU/HDS_* main/SNES/CPU/DS_*
}] -to [get_regs {
    main/SNES/CPU/P65C816/P_* main/SNES/CPU/P65C816/AddrGen/PCr_* main/SNES/CPU/P65C816/A_*
    main/SNES/CPU/P65C816/T_* main/SNES/CPU/P65C816/X_* main/SNES/CPU/P65C816/Y_*
}]

// Header metadata is established while the SNES is held in reset.
set_false_path -from [get_nets {smc_*}]

// Asynchronous board buttons and status LEDs.
set_false_path -from [get_ports {s0 s1}]
set_false_path -to [get_ports {led*}]

// Keep the existing audio CDC exceptions: sample words remain stable while
// the synchronized toggle crosses from the audio domain into the pixel domain.
set_false_path -to [get_regs {*packet_picker*audio_clock_regeneration_packet*clk_audio_counter_wrap_synchronizer_chain*}]
set_false_path -from [get_regs {*packet_picker*audio_sample_word_transfer*}] -to [get_regs {*packet_picker*audio_sample_word_buffer*}]
