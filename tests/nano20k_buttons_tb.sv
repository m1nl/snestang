// Run with -I src/nano20k or -I src/nano20k/mistle_controller.
// iverilog -g2012 -i -I src/nano20k -s nano20k_buttons_tb -o /tmp/buttons src/snestang_top.v src/iosys/iosys_serv.v tests/nano20k_buttons_tb.sv && vvp /tmp/buttons
module nano20k_buttons_tb;
  reg mclk = 0, s0 = 0, s1 = 0;
  wire [1:0] led;
  always #5 mclk = ~mclk;

  snestang_top dut (
      .s0 (s0),
      .s1 (s1),
      .led(led)
  );

  task automatic check_leds(input reg ready, input reg running);
    // Check every cycle over a full period of the former PWM counter.
    repeat (1024) begin
      @(negedge mclk);
      if (led !== ~{running, ready}) $fatal(1, "LEDs %b, expected %b", led, ~{running, ready});
    end
  endtask

  initial begin
    force dut.mclk = mclk;
    force dut.resetn = 0;
    force dut.loading = 0;
    force dut.joy1_btns = 12'h001;
    check_leds(0, 0);
    force dut.resetn = 1;
    check_leds(1, 0);
    force dut.loading = 1;
    check_leds(1, 0);
    force dut.loading = 0;
    check_leds(1, 1);

    s1 = 1;
    #1;
    if (dut.iosys.joy1 !== 12'h084 || dut.joy1_snes_mapped !== 12'h001)
      $fatal(1, "User button should override only the SERV input");
    s1 = 0;
    #1;
    if (dut.iosys.joy1 !== 12'h001) $fatal(1, "Player 1 input did not return");

    s0 = 1;
    #1;
    if (dut.iosys.resetn !== 0 || dut.snes_resetn !== 0) $fatal(1, "Reset missed");
    check_leds(1, 0);
    s0 = 0;
    check_leds(1, 0);
    $display("PASS Nano buttons and LEDs");
    $finish;
  end
endmodule

// @formatter: verible
