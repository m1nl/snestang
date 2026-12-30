# Nano20K SDRAM regression

Run from the repository root:

```sh
make -C src/verilator -f Makefile.sdram_nano test
```

The test uses the production `src/nano20k/sdram_nano.v` and a sparse CL2
32-bit SDRAM pin model. It covers all four initial phases of the divide-by-four
core clock and all combinations of `ROM_DONE_DELAY`, `BSRAM_DONE_DELAY` and
`VRAM_LOOKAHEAD` for 32 cases.

## VRAM and refresh

The Nano top sets `VRAM_LOOKAHEAD` from `USE_GSU` at build time. A rising
`clkref` realigns an idle frame. Busy transfers retain their schedule.

| Target | Idle alignment | Cycle-2 refresh decision | Registered VRAM request to reservation |
| --- | --- | --- | --- |
| `nano20k` (default) | Cycle 3 | Checks request toggles one fast clock after capture | 3 fast clocks |
| `nano20k_gsu` | Cycle 4 | Checks the live PPU request on the capture edge and previously registered toggles | 2 fast clocks |

Both schedules reserve VRAM at cycle 4. In the GSU builds, `vram_pending`
blocks refresh when the PPU is about to toggle a request on the same edge.
The test forces a refresh decision with each port alone, both ports, and
neither port. It checks both newly arriving and already queued requests.
The default schedule runs with `vram_pending` held high to verify that it
can still refresh using only the registered toggles.

## ROM and audio RAM

Channel 0 prioritizes WRAM, SNES ROM, SNES BSRAM, GSU ROM, then GSU BSRAM.
Both GSU ports yield to required refresh. The test issues simultaneous ROM
and BSRAM reads for all four SNES/GSU combinations and checks the first
acknowledgment and both read results.

ROM offsets below `0x3B0000` map directly. The last 320 KiB of a 4 MiB ROM
map to `0x4B0000–0x4FFFFF`, leaving WRAM and BSRAM at their original
addresses. The test checks physical placement and readback across the
boundary, the old RAM overlaps, the last halfword and the 4 MiB mirror.

ARAM reads use the copy at `0x400000` unless channel 0 is using bank 2.
In that case they use `0x3B0000`. Reset discards queued writes and leaves
SDRAM untouched. A byte is unspecified until written. The test seeds both
copies with the same pattern so it can also check untouched byte lanes.

The controller acknowledges an ARAM write when the two-entry FIFO accepts
it. A read can overtake a pending write and receives the newest matching
byte on each lane. When both channels are free, the controller writes bank
2 at cycle 3 and bank 1 at cycle 4. In that frame VRAM still reserves at
cycle 4, activates at cycle 5 and issues its column command at cycle 7.

Directed tests saturate channel 0, fill the FIFO, check forwarding and
backpressure, and exercise a simultaneous enqueue and dequeue. The mixed
test issues audio requests every five core clocks alongside ROM reads,
VRAM reads and writes, RV traffic and refresh. It checks read deadlines,
write progress and both physical copies. This traffic is synthetic and
does not prove a maximum queue depth for all games.

## Timing checks

The bench checks bank recovery, bus contention at writes, refresh timing,
reference alignment and VRAM requests at the refresh boundary. It also
checks BSRAM byte masks and mirroring, WRAM byte lanes and RV arbitration.

The pin model uses the Nano's 225° SDRAM clock shift. Both Nano schedules
register VRAM data directly on the cycle-2 rising edge. The next SNES clock
edge is three fast clocks later on the DSP build and four on the GSU build.
The bench checks these timing budgets.

Ordinary channel 0 writes and their acknowledgments use cycle 2. Paired
ARAM writes still use cycles 3 and 4. The regression checks VRAM capture
and WRAM writes separately because the pin model drives read data through
the cycle-2 write edge. To reproduce the simulated DQ contention after
running the regression, run `vvp /tmp/snestang-sdram-nano/lookahead1-bs0-rom1-phase0 +overlap`.

The model does not validate electrical timing, PLL phase on hardware, video
sampling deadlines inside the PPU, or timing closure. Check the Nano20K Gowin
build and timing report separately after changing the frame or its constraints.
