# MacClassic_DE0

Standalone FPGA port of the **Apple Macintosh Classic** (1990) to the **Altera / Terasic DE0** development board (Cyclone III `EP3C16F484C6`, 8 MB SDRAM), derived from [MacClassic_MiSTer](https://github.com/diegov-au/MacClassic_MiSTer).

## Project Status

Starter skeleton ready for bring-up in **Quartus II 13.1 Web Edition**:
- MiSTer `sys/` framework, HPS interface, and audio path removed.
- Cyclone V `altera_pll` replaced with Cyclone III `ALTPLL` (`65.0 MHz` / `32.5 MHz` from `CLOCK_50`) in [rtl/pll.v](rtl/pll.v).
- Standalone top-level [MacClassic_DE0.sv](MacClassic_DE0.sv) wired for DE0 VGA (`4-bit` RGB), switches/buttons/LEDs, and `SCSI_DEVS = 1` (fitting comfortably inside the EP3C16's LE and M9K budgets).
- Stubbed hooks (`TODO`) in place for:
  1. DE0 board pin assignments (import from your Terasic DE0 reference `.qsf`)
  2. 8 MB SDRAM column/timing adaptation in [rtl/sdram.v](rtl/sdram.v)
  3. PS/2 keyboard & mouse host controllers
  4. Standalone SD card block controller & ROM/disk loader

See **[PORTING_PLAN.md](PORTING_PLAN.md)** for the full step-by-step roadmap and periodic hardware/simulation testing checkpoints.

## Target Machine & Toolchain

- **Board:** Terasic / Altera DE0 (`EP3C16F484C6`, 15,408 LEs, 56 M9Ks, 8 MB SDR SDRAM)
- **Toolchain:** Quartus II 13.1 (last version supporting Cyclone III)
- **Model:** Macintosh Classic (68000 `fx68k`, 512 KB ROM, 1/2/4 MB RAM, 512×342 / 640×480 1-bit video, ADB keyboard/mouse, SWIM 1.44 MB SuperDrive, NCR 5380 SCSI, RTC/PRAM; **sound dropped**)

## Credits & Licence

Based on **MacClassic_MiSTer** by Diego Viso (`@diegov-au`), built on the MiSTer MacPlus core (Sorgelig, Till Harbaum, danielb), Plus Too (Steve Chamberlin), `fx68k` (Jorge Cwik), VIA 6522 (Gideon Zweijtzer), NCR 5380 SCSI (minimigmac / Benjamin Herrenschmidt), and SuperDrive/SWIM (danifunker / Mac LC).

Licensed under **GPL-3.0** (matching the upstream core components). Apple's ROM and system software are not included.
