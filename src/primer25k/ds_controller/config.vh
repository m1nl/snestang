// `define LATTICE
`define GOWIN
`define PRIMER

`define MCU_SERV

`define COVER                 // cover image in the menu (cover_dma.v, uses the idle line buffer)

`define SDRAM_3CH
// `define BSRAM_BRAM
`define BSRAM_CACHE
// `define CHIP_DSPn   // dropped: with COVER + GSU the Primer 25K runs out of logic (23726 > 23040)
`define CHIP_GSU

// `define CONTROLLER_SNES
`define CONTROLLER_DS2
`define UART_NONE
`define CONTROLLER_MISTLE   // USB pad from the dock BL616 (FPGA-Companion over SPI)
// `define CONTROLLER_USB_HID  // requires a board-specific 60 MHz uclk connection

`define SDRAM_DATA_WIDTH 16
`define SDRAM_ROW_WIDTH 13
// `define SDRAM_16M

`define SNES_FREQ 21_484_400
`define PIXEL_FREQ 74_250_000

// `define S0_N
// `define LED_N
