library ieee;
use ieee.std_logic_1164.all;

package board_config is

    type vendor_t is (
        VENDOR_LATTICE,
        VENDOR_GOWIN
    );

    constant VENDOR : vendor_t := VENDOR_GOWIN;

    constant SDRAM_3CH : boolean := true;
    constant BSRAM_CACHE : boolean := true;

    constant CHIP_DSPn : boolean := true;
    constant CHIP_GSU  : boolean := true;
    constant DSP_PACK_DATA_ROM : boolean := false;

    constant CONTROLLER_SNES   : boolean := true;
    constant CONTROLLER_DS2    : boolean := false;
    constant CONTROLLER_USB_HID : boolean := true;
    constant CONTROLLER_MISTLE : boolean := false;

    constant SDRAM_DATA_WIDTH : integer := 16;
    constant SDRAM_ROW_WIDTH  : integer := 13;
    constant SDRAM_16M        : boolean := false;

    constant SNES_FREQ  : integer := 21_484_400;
    constant PIXEL_FREQ : integer := 74_250_000;

    constant S0_N : boolean := true;
    constant LED_N : boolean := false;

end package board_config;

package body board_config is
end package body board_config;
