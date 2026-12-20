# MacClassic_DE0

Standalone FPGA port of the **Apple Macintosh Classic** (1990) to the **Altera / Terasic DE0** development board (Cyclone III `EP3C16F484C6`, 8 MB SDRAM), derived from [MacClassic_MiSTer](https://github.com/diegov-au/MacClassic_MiSTer).

## Project Status

Bring-up is in progress for **Quartus II 13.1 Web Edition**:
- MiSTer `sys/` framework, HPS interface, and audio path removed.
- Cyclone V `altera_pll` replaced with Cyclone III `ALTPLL` (`65.0 MHz` / `32.5 MHz` from `CLOCK_50`) in [rtl/pll.v](rtl/pll.v).
- Standalone top-level [MacClassic_DE0.sv](MacClassic_DE0.sv) wired for DE0 VGA (`4-bit` RGB), switches/buttons/LEDs, and `SCSI_DEVS = 1` (fitting comfortably inside the EP3C16's LE and M9K budgets).
- Implemented initial **read-only SD SPI controller** for SDSC cards and an automatic 512 KB ROM loader. The ROM is expected at LBA 2048 (see below).
- Remaining bring-up work:
  1. DE0 board pin assignments (import from your Terasic DE0 reference `.qsf`)
  2. 8 MB SDRAM column/timing adaptation in [rtl/sdram.v](rtl/sdram.v)
  3. PS/2 keyboard & mouse host controllers
  4. Runtime SD block storage for SCSI, floppy, and PRAM

See **[PORTING_PLAN.md](PORTING_PLAN.md)** for the full step-by-step roadmap and periodic hardware/simulation testing checkpoints.

## Preparing the SD Card ROM

The current loader supports byte-addressed SDSC cards (and tries legacy MMC `CMD1` initialization if `CMD55` is rejected) and reads a raw 512 KB `boot0.rom` from fixed LBA 2048 (byte offset 1 MiB). Write the ROM to an otherwise unused area of the card; this command overwrites 512 KB starting at that offset:

```sh
sudo dd if=boot0.rom of=/dev/sdX bs=512 seek=2048 conv=notrunc,fsync status=progress
```

Replace `/dev/sdX` with the **whole SD card device**, not a partition such as `/dev/sdX1`, and verify the device name before running `dd`. The ROM must be exactly 512 KB. LBA 2048 through 3071 are reserved for it; the current loader does not read a filesystem or support SDHC cards.

If `LEDG[9]` lights, `LEDG[8:5]` show the SD error code (binary, most-significant bit on LEDG[8]): `1` no command response, `2` CMD0, `3` CMD8/R7, `4` CMD55 status, `5` ACMD41, `6` CMD58, `7` SDHC detected, `8` CMD16, `9` CMD17, `10` data token/read, `12` CMD55 CRC error, `13` legacy MMC `CMD1` rejected, `14` MMC `CMD1` initialization timeout, `15` internal state error.

## Target Machine & Toolchain

- **Board:** Terasic / Altera DE0 (`EP3C16F484C6`, 15,408 LEs, 56 M9Ks, 8 MB SDR SDRAM)
- **Toolchain:** Quartus II 13.1 (last version supporting Cyclone III)
- **Model:** Macintosh Classic (68000 `fx68k`, 512 KB ROM, 1/2/4 MB RAM, 512×342 / 640×480 1-bit video, ADB keyboard/mouse, SWIM 1.44 MB SuperDrive, NCR 5380 SCSI, RTC/PRAM; **sound dropped**)

## Credits & Licence

Based on **MacClassic_MiSTer** by Diego Viso (`@diegov-au`), built on the MiSTer MacPlus core (Sorgelig, Till Harbaum, danielb), Plus Too (Steve Chamberlin), `fx68k` (Jorge Cwik), VIA 6522 (Gideon Zweijtzer), NCR 5380 SCSI (minimigmac / Benjamin Herrenschmidt), and SuperDrive/SWIM (danifunker / Mac LC).

Licensed under **GPL-3.0** (matching the upstream core components). Apple's ROM and system software are not included.
