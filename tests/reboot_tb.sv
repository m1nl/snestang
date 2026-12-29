// iverilog -g2012 -i -I src/icepi-zero -s reboot_tb -o /tmp/reboot src/snestang_top.v src/iosys/iosys_serv.v tests/reboot_tb.sv && vvp /tmp/reboot
// Exercise the SERV bus through to the two IcePi PROGRAMN pads.
// The LPF maps a logic high to open-drain release.
module reboot_tb;
  snestang_top dut ();
  localparam [31:0] REBOOT = 32'h4000_0090;
  reg        clk = 0;
  reg        resetn = 0;
  reg [31:0] addr = REBOOT;
  reg [31:0] data = 1;
  reg [ 3:0] lanes = 4'hf;
  reg        we = 1;
  reg        stb = 0;
  always #5 clk = ~clk;

  task automatic check_pins(input reg released);
    if ({dut.programn_v13, dut.programn_v14} !== {2{released}})
      $fatal(1, "Unexpected PROGRAMN at %h, data %h, lanes %h, we %b", addr, data, lanes, we);
  endtask

  task automatic access (input reg write_en, input reg [3:0] mask, input reg [31:0] value);
    we    = write_en;
    lanes = mask;
    data  = value;
    stb   = 1;
    @(negedge clk);
    if (dut.iosys.wb_ext_ack !== 1) $fatal(1, "Missing reboot ACK");
    if (!we && dut.iosys.wb_ext_rdt !== 0) $fatal(1, "Unexpected reboot readback");
    stb = 0;
  endtask

  initial begin
    force dut.mclk = clk;
    force dut.iosys.resetn = resetn;
    force dut.iosys.wb_ext_adr = addr;
    force dut.iosys.wb_ext_dat = data;
    force dut.iosys.wb_ext_sel = lanes;
    force dut.iosys.wb_ext_we = we;
    force dut.iosys.wb_ext_stb = stb;
    @(negedge clk);
    check_pins(1);
    resetn = 1;
    @(negedge clk);
    check_pins(1);
    addr = REBOOT + 4;
    stb  = 1;
    @(negedge clk);
    check_pins(1);
    addr = REBOOT;
    access (0, 4'hf, 1);
    access (1, 4'he, 1);
    access (1, 4'hf, 2);
    check_pins(1);
    access (1, 4'hf, 1);
    check_pins(0);
    access (1, 4'hf, 0);
    access (0, 4'hf, 0);
    check_pins(0);
    resetn = 0;
    @(negedge clk);
    check_pins(1);
    resetn = 1;
    // The peripheral decoder uses only the low address byte.
    addr   = REBOOT + 32'h100;
    access (1, 4'h1, 1);
    check_pins(0);
    $display("PASS IcePi SERV reboot");
    $finish;
  end
endmodule
// @formatter: verible
