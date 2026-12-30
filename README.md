# SNESTang / SNESPi

This project is based on [SNESTang by nand2mario](https://github.com/nand2mario/snestang). The [IcePi-Zero](src/icepi-zero) variant is nicknamed **SNESPi** and provides in-FPGA USB 2.0 HID support using the [usb_hid_host core](https://github.com/m1nl/usb_hid_host).

For the full MiSTle framework, follow the build guide in [MiSTle-Dev/snescore](https://github.com/MiSTle-Dev/snescore/).

### Tang Nano 20K controllers and cartridge chips

| Cartridge chip | Controllers | Build command | Output in `impl/pnr/` |
| --- | --- | --- | --- |
| DSPn | SNES and DS2 | `gw_sh build.tcl nano20k` | `snestang_nano20k.fs` |
| DSPn | MiSTle Companion | `gw_sh build.tcl nano20k mistle` | `snestang_nano20k_mistle.fs` |
| Super FX | SNES and DS2 | `gw_sh build.tcl nano20k_gsu` | `snestang_nano20k_gsu.fs` |
| Super FX | MiSTle Companion | `gw_sh build.tcl nano20k_gsu mistle` | `snestang_nano20k_gsu_mistle.fs` |

The experimental [Nano 20K GSU](src/nano20k_gsu) builds enable Super FX and its BSRAM cache and disable cartridge DSPn. Both have outstanding timing violations and are excluded from `./build.sh`. All four builds retain SNES audio and use SERV for the menu, ROM loading, SD card and flash.

The [Companion pin assignments](src/nano20k/mistle_controller/snestang.cst) use FPGA pins 41 (MOSI), 42 (MISO), 54 (clock), 56 (chip select) and 51 (inactive IRQ).

All Nano builds use the NanoMig button layout. Reset (pin 87) restarts SERV and the SNES. User (pin 88) sends **Select + Right** to SERV only. Tap it to toggle the OSD with the default firmware shortcut.

LED 0 (pin 15) lights when the board is ready. LED 1 (pin 16) lights when a cartridge is loaded and the SNES is out of reset. Both LEDs are active-low and stay steadily lit while their status is active.

### USB support

On IcePi-Zero and Tang Console 60K boards, [usb_hid_host](https://github.com/m1nl/usb_hid_host) runs in the FPGA and supports low-speed and full-speed USB HID gamepads. See the [IcePi-Zero Minimig USB support notes](https://github.com/m1nl/icepi-zero-minimig#usb-support) for details about device compatibility and limitations.

On Console 60K, both builds include the two onboard USB-A ports. Run `gw_sh build.tcl console60k snes` for USB and SNES controllers or `gw_sh build.tcl console60k ds2` for USB and DualShock 2. USB-A1 (J15) controls player 1 and USB-A2 (J16) controls player 2. Each player can use either pad or press buttons on both at once.

On IcePi-Zero, the first player uses the second USB port, the one closer to the PCB edge, for easier physical access. The other USB port is for the second player.

### IcePi-Zero and IcePi-Zero XL LEDs

| LED | Indication |
| --- | --- |
| 0 | SDRAM initialized |
| 1 | Cartridge loading |
| 2 | Cartridge loaded and SNES out of reset |
| 3 | Player 2 gamepad reported on USB port 0 |
| 4 | Player 1 gamepad reported on USB port 1 |

The player LEDs light on the first complete USB gamepad report and clear on disconnect or USB reset. All five LEDs use 25% duty cycle, including in the menu.

## GSU (Super FX) support

[MiSTle GW5A-25](src/mistle_gw5a_25), [IcePi-Zero](src/icepi-zero) and [IcePi-Zero XL](src/icepi-zero-xl) use the same [BSRAM cache](src/verilator/README.bsram_cache.md) for Super FX games such as **Star Fox** and **Super Mario World 2: Yoshi's Island**. The GSU save region bypasses the cache so SERV can read it directly from SDRAM.

## Controller buttons

Controllers without dedicated Start and Select buttons can use these chords:

| Hold | Press | SNES button |
| --- | --- | --- |
| X + Y | A | Start |
| X + Y | B | Select |

The mapping applies to both players and all controller inputs. Dedicated Start and Select buttons still work. While either chord is held, its face buttons are not sent to the game; directions and shoulder buttons still work.

Press **Select + Right** to open the on-screen display (OSD).

## Changes from the original core

At a high level, the work since [`fbd8217`](https://github.com/m1nl/snestang/compare/fbd8217a7ca9d3c620bd548c8d19c91c71009c3e...mistle) includes:

1. Changed the I/O soft CPU to SERV in its 4-bit QERV mode to reduce FPGA resource use. The I/O system was also refactored and gained streamed ROM loading.
2. Updated the SNES core modules from the upstream [MiSTer SNES core](https://github.com/MiSTer-devel/SNES_MiSTer), keeping the migrated VHDL sources where practical. The 65C816 CPU uses its Verilog implementation because the VHDL version used too many LUTs.
3. Migrated all of nand2mario's improvements, including the existing SNESTang integration and features.
4. Added MiSTle board support and adapted the build, memory, HDMI, and audio paths for Gowin and Lattice ECP5 targets. Simulation was restored for the mixed Verilog/VHDL design.
5. Added an IcePi-Zero project and connected the USB HID host to its USB ports.

## Building the standard SERV bitstreams

Initialize the submodules and run `./build.sh` with Gowin `gw_sh` and Lattice Diamond `diamondc` on your `PATH`. The example uses `gowin_wrap` to supply the Gowin tools.

```sh
git submodule update --init --recursive
~/bin/gowin_wrap ./build.sh
```

The script puts nine bitstreams in `dist/` after all builds succeed. It does not program any hardware.

| Board | Controller variants | Format |
| --- | --- | --- |
| Nano 20K | SNES and DS2 together, or external MiSTle Companion | `.fs` |
| Primer 25K | SNES or DS2 | `.fs` |
| Console 60K | USB HID + SNES or USB HID + DS2 | `.fs` |
| MiSTle GW5A-25 | MiSTle | `.fs` |
| IcePi-Zero | USB HID | `.bit` |
| IcePi-Zero XL | USB HID and MiSTle together | `.bit` |

Filenames use `git describe --tags --always --dirty` by default. Pass `--version NAME` to set the filename label or `--copy-only` to package existing outputs without running the build tools. Copy-only mode cannot verify the version or MCU of existing files.

## Flashing IcePi-Zero

First, get `firmware.bin` from the forked [SNESTang firmware repository](https://github.com/m1nl/snestang-firmware) and flash it at offset `0x500000`:

```sh
openFPGALoader -b icepi-zero --write-flash --offset 0x500000 firmware.bin
```

Then flash the IcePi-Zero core bitstream:

```sh
openFPGALoader -b icepi-zero --write-flash path/to/core.bit
```

Replace `path/to/core.bit` with the path to the built bitstream. Flash the firmware before using the core.

On IcePi-Zero and IcePi-Zero XL, SERV can reload the FPGA from SPI flash
by writing `1` to the write-only register at `0x40000090`. Only the low
address byte is decoded on the peripheral bus. This requires v1.4 wiring
or a 470 Ω resistor between TP7 and R48 pad 2 on v1.3.

## Development and credits

The [design notes](doc/design.md) describe the original SNESTang architecture. The [Verilator harness](verilator) provides simulation support.

SNESTang was created by [nand2mario](https://github.com/nand2mario/snestang) as part of [TangCore](https://github.com/nand2mario/tangcore). Its SNES core derives from [SNES_FPGA](https://github.com/gyurco/SNES_FPGA) by Sergiy Dvodnenko (srg320) and gyurco and the [MiSTer SNES core](https://github.com/MiSTer-devel/SNES_MiSTer). HDMI support uses [hdl-util/hdmi](https://github.com/hdl-util/hdmi) by Sameer Puri.
