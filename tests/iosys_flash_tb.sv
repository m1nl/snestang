// Run from the repository root with Verilator. Only the CPU and its loader are required.
// $ verilator --binary --timing -Wno-fatal -Wno-MODMISSING --top iosys_flash_tb --Mdir /tmp/serv_flash -DLOADER=iosys_serv src/iosys/iosys_serv.v src/iosys/serv/rtl/serv_*.v src/iosys/serv/servile/servile*.v tests/iosys_flash_tb.sv && /tmp/serv_flash/Viosys_flash_tb
// $ verilator --binary --timing -Wno-fatal -Wno-MODMISSING --top iosys_flash_tb --Mdir /tmp/pico_flash -DLOADER=iosys_picorv32 src/iosys/iosys_picorv32.v src/iosys/picorv32.v tests/iosys_flash_tb.sv && /tmp/pico_flash/Viosys_flash_tb
module iosys_flash_tb;
  reg clk = 0, resetn = 0, ready = 0;
  wire        valid;
  wire [22:0] addr;
  wire [31:0] data;
  wire [ 3:0] lanes;
  always #5 clk = ~clk;

  `LOADER dut (
      .clk     (clk),
      .resetn  (resetn),
      .rv_ready(ready),
      .rv_valid(valid),
      .rv_addr (addr),
      .rv_wdata(data),
      .rv_wstrb(lanes),
      .rv_rdata(32'd0)
  );

  // Inject bytes at the SPI reader output and stall the SDRAM response.
  task send_byte(input [22:0] address, input [7:0] value);
    force dut.flash_dout = value;
    force dut.flash_out_strb = 1;
    @(negedge clk);
    force dut.flash_out_strb = 0;
    for (integer n = 0; n < 6; n++) begin
      if (dut.flash_loaded !== 0 || dut.flash_loading !== 1)
        $fatal(1, "CPU released before write acknowledgement at %h", address);
      if (valid !== (n == 0) || addr !== address || lanes !== (4'b0001 << address[1:0]) || data !== {4{value}})
        $fatal(1, "wrong or unstable firmware write at %h", address);
      @(negedge clk);
    end
    ready = 1;
    @(negedge clk);
    ready = 0;
  endtask

  initial begin
    force dut.flash_out_strb = 0;
    repeat (3) @(negedge clk);
    resetn = 1;
    @(negedge clk);
    send_byte(0, 8'h13);
    // Skip the middle of the image and exercise both final byte lanes.
    dut.flash_addr = 21'h3fffd;
    send_byte(23'h3fffe, 8'h5a);
    send_byte(23'h3ffff, 8'ha7);
    if (dut.flash_loaded !== 1 || dut.flash_loading !== 0) $fatal(1, "missing handoff");
    wait (valid);
    if (addr !== 0 || lanes !== 0) $fatal(1, "expected first instruction fetch at zero");
    $display("iosys_flash_tb PASS");
    $finish;
  end
  initial begin
    #1000;
    $fatal(1, "timeout");
  end
endmodule
// @formatter: verible
