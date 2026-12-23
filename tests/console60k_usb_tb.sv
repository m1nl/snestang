// Run with tclsh tests/gowin_boards.tcl for both PMOD types and both MCUs.
`timescale 1ns / 1ps
`include "config.vh"

module console60k_usb_tb;
  reg uclk = 0;
  reg mclk = 0;
  always #8.333 uclk = ~uclk;
  always #23.273 mclk = ~mclk;
  tri0 [1:0] dp;
  tri0 [1:0] dn;

  snestang_top dut (
      .s0_n  (1'b1),
      .usb_dp(dp),
      .usb_dn(dn)
  );

  // A failed $readmemh can leave the ROM uninitialized without failing vvp.
  initial begin
    integer image, address;
    reg [7:0] expected;
    #1;
    image = $fopen("src/usb_hid_host/rom/usb_hid_host_rom.mem", "r");
    if (!image) $fatal(1, "Missing USB host microcode");
    address = 0;
    while ($fscanf(
        image, "%h", expected
    ) == 1) begin
      if (dut.usb_host.single_rom.rom.mem[address] !== expected)
        $fatal(1, "USB host microcode mismatch at %0d", address);
      address = address + 1;
    end
    $fclose(image);
    if (address == 0) $fatal(1, "Empty USB host microcode");
  end

  task automatic check_buttons(input reg [11:0] p1, input reg [11:0] p2);
    #1;
    if (dut.joy1_btns !== p1 || dut.joy2_btns !== p2)
      $fatal(1, "Expected %h/%h, got %h/%h", p1, p2, dut.joy1_btns, dut.joy2_btns);
  endtask

  initial begin
    force dut.uclk = uclk;
    force dut.mclk = mclk;
    force dut.sdram_ready = 1;
    force dut.pll_snes_core_lock = 1;
    force dut.pll_27_lock = 0;
    force dut.usb_host.connected = 2'b11;
    force dut.usb_host.connerr = 0;
    force dut.usb_host.full_report_i = 0;

    // PMOD P1 holds Right, P2 holds Left.
`ifdef CONTROLLER_SNES
    force dut.joy1_snes.buttons = 12'h080;
    force dut.joy2_snes.buttons = 12'h040;
`else
    force dut.joy1_ds2.rx0 = 8'hdf;
    force dut.joy2_ds2.rx0 = 8'h7f;
    force dut.joy1_ds2.rx1 = 8'hff;
    force dut.joy2_ds2.rx1 = 8'hff;
`endif
    repeat (5) @(negedge uclk);
    if (dut.usb_host.reset !== 1) $fatal(1, "USB started before PLL lock");
    force dut.pll_27_lock = 1;
    repeat (4) @(negedge uclk);
    if (dut.usb_host.reset !== 0) $fatal(1, "USB stayed in reset");
    check_buttons(12'h080, 12'h040);

    // Inject held B and A into the host's per-port report registers.
    dut.usb_host.game_b = 2'b01;
    dut.usb_host.game_a = 2'b10;
    check_buttons(12'h081, 12'h140);
    force dut.usb_host.connected = 2'b10;
    @(negedge uclk);
    check_buttons(12'h080, 12'h140);
    force dut.usb_host.connected = 0;
    @(negedge uclk);
    check_buttons(12'h080, 12'h040);

    // Only the transmitting port drives its data pair.
    force dut.usb_dp_o = 2'b01;
    force dut.usb_dm_o = 2'b10;
    force dut.usb_oe = 2'b01;
    #1;
    if ({dp, dn} !== 4'b0100) $fatal(1, "USB-A1 output enable or polarity");
    force dut.usb_oe = 2'b10;
    #1;
    if ({dp, dn} !== 4'b0010) $fatal(1, "USB-A2 output enable or polarity");
    $display("PASS Console 60K USB and PMOD inputs");
    $finish;
  end
endmodule

// @formatter: verible
