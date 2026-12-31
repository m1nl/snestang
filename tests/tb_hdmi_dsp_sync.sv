// Run from the repository root with the desired board config directory.
// iverilog -g2012 -i -I src/nano20k/mistle_controller -s tb_hdmi_dsp_sync -o /tmp/tb_dsp src/{snestang_top,snes2hdmi,main}.v tests/tb_hdmi_dsp_sync.sv && vvp /tmp/tb_dsp
`timescale 1ps / 1ps

module tb_hdmi_dsp_sync #(
    // Override with 357366 for a near-full-frame pause.
    parameter integer STARTUP_PAUSE = 2350
);
  localparam PIXEL_HZ = `PIXEL_FREQ;
  localparam PPM = 50;
  reg mclk = 0, pixel = 0, resetn = 0, active = 0, paused = 0;
  // Use the PLL's 21.484375 MHz master clock and the board's pixel clock.
  always #(21484375 / 15625) pixel = ~pixel;
  always #(PIXEL_HZ / 15625) mclk = ~mclk;

  wire started, ce, live;
  reg        ready = 0;
  reg [15:0] sample_id = 0;
  snestang_top dut ();
  wire [15:0] right_sample = ~sample_id;
  initial begin
    force dut.mclk = mclk;
    force dut.hclk = pixel;
    force dut.hclk_resetn = resetn;
    force dut.resetn = resetn;
    force dut.snes_resetn = active;
    force dut.loaded = active;
    force dut.pause_snes_for_frame_sync = paused;
    force dut.audio_ready = ready;
    force dut.audio_l = sample_id;
    force dut.audio_r = right_sample;
  end
  assign ce      = dut.dsp_ce_mclk;
  assign live    = dut.dsp_live;
  assign started = dut.dsp_started;
  // Model the DSP's 128 enabled steps per stereo output.
  integer cycle = 0, last_ce = -10, count = 0, received = 0;
  integer requests = 0, issued = 0;
  always @(posedge mclk) begin
    cycle = cycle + 1;
    ready <= 0;
    // The PPU divider runs even when ENABLE is low. Release reset only at DSP startup.
    if (dut.main.RESET_N !== (active && started)) $fatal(1, "incorrect core reset during DSP synchronization");
    if (!active) begin
      count = 0;
      sample_id <= 0;
      requests = 0;
      issued   = 0;
    end else begin
      if (started && dut.dsp_request) requests = requests + 1;
      if (ce) begin
        if (paused || !started || cycle - last_ce < 5) $fatal(1, "invalid CE");
        last_ce = cycle;
        issued  = issued + 1;
        count   = (count + 1) % 128;
        if (count == 0) begin
          sample_id <= sample_id + 1'b1;
          ready     <= 1;
          if (live && dut.s2h.aclk_acc[26:19] > 8'd32) $fatal(1, "late DSP sample");
        end
      end
    end
  end

  reg [15:0] previous = 0;
  always @(posedge dut.s2h.clk_audio) begin
    if (!active || !live) previous = 0;
    else if (dut.s2h.audio_sample_word[0] !== 0 || previous != 0) begin
      if (dut.s2h.audio_sample_word[1] !== ~dut.s2h.audio_sample_word[0]) $fatal(1, "torn stereo pair");
      if (previous != 0 && dut.s2h.audio_sample_word[0] !== previous + 16'd1) $fatal(1, "skipped or repeated sample");
      previous = dut.s2h.audio_sample_word[0];
      received = received + 1;
    end
  end

  integer i, base, discarded;
  // Check that one further increment would exceed +1000 ppm at the assumed clock limit.
  localparam [63:0] LIMIT = (64'd32000 << 27) * 1001000;
  localparam [63:0] CLOCK_MAX = (64'd1000000 + PPM) * PIXEL_HZ;
  initial begin
    if (dut.s2h.AUDIO_RATE != 32000 || dut.s2h.AUDIO_INC * CLOCK_MAX > LIMIT ||
        (dut.s2h.AUDIO_INC + 1) * CLOCK_MAX <= LIMIT)
      $fatal(1, "incorrect audio increment");
    $display("%0d Hz +%0d ppm AUDIO_INC=%0d offset=%0d", PIXEL_HZ, PPM, dut.s2h.AUDIO_INC,
             dut.s2h.AUDIO_INC - ((64'd32000 << 27) / PIXEL_HZ));
    repeat (8) @(negedge mclk);
    resetn = 1;
    // Restart once to check phase acquisition after a game reload.
    repeat (2) begin
      repeat (1111) @(negedge mclk);
      active = 1;
      wait (started);
      repeat (1500) @(negedge mclk);
      paused = 1;
      // Initial frame alignment can span multiple complete sample periods.
      repeat (STARTUP_PAUSE) @(negedge mclk);
      paused = 0;
      wait (live);
      @(negedge mclk);
      discarded = requests - issued;
      if (discarded < 128 || discarded % 128 != 0)
        $fatal(
            1,
            "lost startup phase requests %d issued %d discarded %d pending %d cooldown %d",
            requests,
            issued,
            discarded,
            dut.dsp_ce_mclk_lag,
            dut.dsp_wait
        );
      base = received;
      for (i = 0; i < 32; i = i + 1) begin
        repeat (1800 + i) @(negedge mclk);
        paused = 1;
        repeat (34 + 2 * (i % 14)) @(negedge mclk);
        paused = 0;
        repeat (1700) @(negedge mclk);
        if (requests - issued != discarded) $fatal(1, "unrecovered ticks");
      end
      if (received - base < 150) $fatal(1, "missing samples");
      active = 0;
    end
    $display("PASS %0d Hz, %0d stereo samples", PIXEL_HZ, received);
    $finish;
  end
  initial begin
    repeat (2 * STARTUP_PAUSE + 350000) @(negedge mclk);
    $fatal(1, "timeout");
  end
endmodule

// @formatter: verible
