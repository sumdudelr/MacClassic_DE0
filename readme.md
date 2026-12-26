# MacClassic_DE0

Standalone FPGA port of the **Apple Macintosh Classic** (1990) to the **Altera / Terasic DE0** development board (Cyclone III `EP3C16F484C6`, 8 MB SDRAM), derived from [MacClassic_MiSTer](https://github.com/diegov-au/MacClassic_MiSTer).

## Project Status

The Macintosh Classic now boots from the SD-backed SCSI hard disk on the DE0.

- The project builds with **Quartus II 13.1 Web Edition**. DE0 pin assignments, including `HEX3..HEX0`, are in [MacClassic_DE0.qsf](MacClassic_DE0.qsf).
- The standalone [MacClassic_DE0.sv](MacClassic_DE0.sv) uses a Cyclone III `ALTPLL` (`65.0 MHz` / `32.5 MHz`), the DE0 VGA output, and one SCSI hard-disk target.
- The 8 MB SDRAM BIST has passed on hardware; the 512 KB ROM loads from an SDSC card at LBA 2048.
- A fixed 512 MiB raw SCSI disk at LBA 4096 boots on hardware. SD sector writes are implemented, but guest write/power-cycle persistence has not yet been verified.
- PS/2 keyboard and mouse hosts are implemented and hardware-verified. The mouse's left and right buttons both map to the Mac's single button. PRAM loads from and saves to its SD image at LBA 3072, with persistence verified across power cycles; floppy mounting remains pending. Sound is intentionally omitted.

See **[PORTING_PLAN.md](PORTING_PLAN.md)** for the full step-by-step roadmap and periodic hardware/simulation testing checkpoints.

## Running the Testbenches

From the repository root, with ModelSim or Questa commands available in `PATH`, create the simulation library once (skip this if `work` already exists) and compile the RTL dependencies and all current testbenches:

```text
vlib work
vlog -sv rtl/scsi_sd_bridge.v rtl/pram_sd_bridge.v rtl/pram_nvr.sv rtl/ps2_kbd_host.sv rtl/ps2_mouse_host.sv tests/scsi_sd_bridge_tb.sv tests/pram_sd_bridge_tb.sv tests/pram_nvr_tb.sv
```

Run the testbench:

```text
vsim -c -do "run -all; quit -f" scsi_sd_bridge_tb
```

Run the PRAM sector bridge test as well:

```text
vsim -c -do "run -all; quit -f" pram_sd_bridge_tb
```

Run the PRAM NVR load test as well:

```text
vsim -c -do "run -all; quit -f" pram_nvr_tb
```

The bridge tests cover SD read/write transactions, LBA selection, byte ordering, and zero padding in the unused half-sector. The NVR test verifies sector load into the core and packs those bytes back into the expected save-sector words. Mouse and keyboard initialization and packet behavior still need hardware verification. ModelSim may warn that the storage RTL modules have no `timescale` directive; these warnings do not prevent the tests from passing.

For another testbench, add its test file and any RTL dependencies to the `vlog` command, then run `vsim` with that testbench's top-level module name. These simulations do not replace testing with the DE0 and actual PS/2 devices. ModelSim creates a `work` library and may create `transcript` and `vsim.wlf` files in the current directory.

## Preparing the SD Card ROM

The current loader supports byte-addressed SDSC cards (and tries legacy MMC `CMD1` initialization if `CMD55` is rejected) and reads a raw 512 KB `boot0.rom` from fixed LBA 2048 (byte offset 1 MiB). Write the ROM to an otherwise unused area of the card; this command overwrites 512 KB starting at that offset:

```sh
sudo dd if=boot0.rom of=/dev/sdX bs=512 seek=2048 conv=notrunc,fsync status=progress
```

Replace `/dev/sdX` with the **whole SD card device**, not a partition such as `/dev/sdX1`, and verify the device name before running `dd`. The ROM must be exactly 512 KB. LBA 2048 through 3071 are reserved for it; the current loader does not read a filesystem or support SDHC cards.

If `LEDG[9]` lights, `LEDG[8:5]` show the SD/storage error code (binary, most-significant bit on LEDG[8]): `1` no command response, `2` CMD0, `3` CMD8/R7, `4` CMD55 status, `5` ACMD41, `6` CMD58, `7` SDHC detected, `8` CMD16, `9` CMD17, `10` data token/read, `11` SD write failure or invalid SCSI LBA, `12` CMD55 CRC error, `13` legacy MMC `CMD1` rejected, `14` MMC `CMD1` initialization timeout, `15` internal state error.

## Preparing the SD Card SCSI Hard Disk

The SCSI target is a fixed 512 MiB raw disk image at LBA 4096 (byte offset 2 MiB), with 1,048,576 512-byte sectors. The ROM occupies LBAs 2048–3071. Use a raw image (`.img`), not a VHD container; the FPGA exposes sectors directly and does not interpret VHD metadata or a filesystem on the SD card. The image must be exactly 512 MiB and already contain a Mac-compatible, bootable disk.

If you have a smaller **raw whole-disk** image, make a copy and zero-extend the copy to 512 MiB before writing it:

```sh
cp system7.img system7-512m.img
truncate -s 512M system7-512m.img
stat -c '%s bytes' system7-512m.img
```

The reported size should be `536870912 bytes`. This pads the image but does **not** enlarge its Apple Partition Map partition or HFS volume; those remain the original size and must be expanded separately with a Mac disk utility if you want to use the extra space. A partition-only or floppy image is not necessarily a bootable hard-disk image.

Write the image to the whole SD card device, at the LBA offset shown here:

```sh
sudo dd if=system7-512m.img of=/dev/sdX bs=512 seek=4096 conv=notrunc,fsync status=progress
```

Replace `/dev/sdX` with the correct whole-card device, not a partition. This overwrites the image region on the card; back up anything important first. The controller reads and writes the mounted SCSI image, but the ROM area and the gap before LBA 4096 are separate.

## Preparing the PRAM Image

The 512-byte raw PRAM image is stored at LBA 3072 (byte offset 1.5 MiB), between the ROM at LBAs 2048–3071 and the SCSI image at LBA 4096. Use the provided `releases/MacClassic.nvr` image as the initial all-zero sector. The controller accesses this fixed raw sector directly; it does not find `.nvr` files through a card filesystem.

PRAM load and save persistence have been verified on the DE0 across a power cycle. Automatic saves are delayed until PRAM changes have settled (about two seconds).

In normal mode (`SW[8]=0`), `LEDG[4]` latches on after the first SCSI sector request and clears on system reset. `LEDG[5]` latches on after the first completed SCSI sector read and clears on FPGA reconfiguration or while SDRAM BIST mode is active. If LEDG[4] lights but LEDG[5] stays off, the read is not completing through the SD path.

For a read-data diagnostic, set `SW[8]=1`. `HEX3..HEX0` display a 16-bit value in hexadecimal. `SW[7:6]` selects one of the first four SCSI sector reads, and `SW[5]=0` displays its low 16-bit LBA while `SW[5]=1` displays the first raw SD word. `LEDG[8:5]` show sticky checks: bit 0 (`LEDG[5]`) = LBA 1 was read; bit 1 (`LEDG[6]`) = its first word matched `0x504D` (`PM`); bit 2 (`LEDG[7]`) = LBA 98 was read; bit 3 (`LEDG[8]`) = its first word matched `0x4244` (`BD`). The captured values clear on system reset or while SDRAM BIST mode is active. The displays are blank when `SW[8]=0`.

## Target Machine & Toolchain

- **Board:** Terasic / Altera DE0 (`EP3C16F484C6`, 15,408 LEs, 56 M9Ks, 8 MB SDR SDRAM)
- **Toolchain:** Quartus II 13.1 (last version supporting Cyclone III)
- **Model:** Macintosh Classic (68000 `fx68k`, 512 KB ROM, 1/2/4 MB RAM, 512×342 / 640×480 1-bit video, ADB keyboard/mouse, SWIM 1.44 MB SuperDrive, NCR 5380 SCSI, RTC/PRAM; **sound dropped**)

## Credits & Licence

Based on **MacClassic_MiSTer** by Diego Viso (`@diegov-au`), built on the MiSTer MacPlus core (Sorgelig, Till Harbaum, danielb), Plus Too (Steve Chamberlin), `fx68k` (Jorge Cwik), VIA 6522 (Gideon Zweijtzer), NCR 5380 SCSI (minimigmac / Benjamin Herrenschmidt), and SuperDrive/SWIM (danifunker / Mac LC).

Licensed under **GPL-3.0** (matching the upstream core components). Apple's ROM and system software are not included.
