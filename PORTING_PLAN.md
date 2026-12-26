# MacClassic Altera DE0 Porting & Verification Plan

This document lays out a phased, testable roadmap for porting **MacClassic** from MiSTer (Cyclone V + ARM HPS) to a standalone **Altera / Terasic DE0** (`EP3C16F484C6`, 8 MB SDRAM) using **Quartus II 13.1**.

Every phase ends with **concrete verification tests** so you can confirm each subsystem works on real hardware before moving on.

## Current Status

| Phase | State |
|---|---|
| 0. DE0 pin assignments and Quartus build | Complete |
| 1. PLL, VGA, and SDRAM | Hardware verified; SDRAM BIST passes |
| 2. PS/2 keyboard and mouse | Keyboard receiver and mouse host implemented; hardware verification pending |
| 3. SD card and ROM boot | ROM load and question-mark screen verified |
| 4. SCSI hard disk | Implemented; boot from the SD-backed image verified on hardware |
| 5. Floppy and PRAM SD images | PRAM hardware-verified; floppy mounting pending |

SCSI writes are implemented, but guest write and power-cycle persistence have not yet been explicitly tested.

---

## 0. Architecture Summary & Resource Budget

### Baseline FPGA Fit (`EP3C16F484C6`)
Target device capacity: **15,408 LEs**, **56 M9K blocks (516,096 bits)**, **4 PLLs**, **8 MB (4M × 16-bit) SDRAM**.

* **Core baseline (with `SCSI_DEVS = 2`):** ~10,957 LEs (71%) and 42/56 M9Ks (75%).
* **Core with `SCSI_DEVS = 1` (set in `MacClassic_DE0.sv`):** saves **16 M9Ks** and ~**818 LEs**, leaving **~5,200+ LEs** and **~30 M9Ks** for the SD controller, PS/2 hosts, and optional FAT32/menu logic.
* **Additional optional savings if needed later:**
  * Reduce `RING_LOG` in [rtl/scsi.v](rtl/scsi.v) from `5` (8 KB × 2 buffers = 16 M9Ks) to `3` (2 KB × 2 = 4 M9Ks) or `4` (4 KB × 2 = 8 M9Ks).
  * Remove unused `floppyExt` inside [rtl/swim.v](rtl/swim.v) (~531 LEs) and unused legacy Mac Plus `ps2_kbd` / `ps2_mouse` instances in [rtl/dataController_top.sv](rtl/dataController_top.sv).

### 8 MB SDRAM Memory Map (Word-Addressed `addr[21:0]`)
The DE0's 64 Mbit SDRAM (`4M × 16-bit`) has 22 word-address bits (`0x00_0000`–`0x3F_FFFF`, 8 MB):

| Region | Word Address | Byte Address | Size |
|---|---|---|---|
| Mac RAM (1 / 2 / 4 MB) | `0x00_0000` – `0x1F_FFFF` | `0.00` – `4.00 MB` | 4.00 MB |
| Classic ROM (`boot0.rom`) | `0x20_0000` – `0x23_FFFF` | `4.00` – `4.50 MB` | 512 KB |
| Internal Floppy image | `0x28_0000` – `0x33_FFFF` | `5.00` – `6.44 MB` | 1.44 MB |
| 640×480 VRAM window (remapped) | `0x38_0000` – `0x38_7FFF` | `7.00` – `7.06 MB` | 64 KB |

---

## Phase 0 — DE0 Pin Assignments & Quartus Build (Complete)

The board pin assignments and `3.3-V LVTTL` I/O standards are in [MacClassic_DE0.qsf](MacClassic_DE0.qsf), including the four HEX digit outputs used by the SCSI diagnostics. The project targets Quartus II 13.1.

**Verification:** `quartus_sh --flow compile MacClassic_DE0` completes with 0 errors. The current top-level uses `SCSI_DEVS = 1` to fit the DE0.

---

## Phase 1 — PLL, VGA & 8 MB SDRAM (Hardware Verified)

The Cyclone III PLL and DE0 SDRAM interface are integrated. The on-board SDRAM BIST is selected with `SW[4]`; it has passed on hardware. The Mac video output has also been verified on the DE0.

**Verification:** `LEDG[0]` indicates PLL lock. `SW[9]` selects the VGA test pattern; `LEDG[9]` reports BIST or storage errors. The optional 640×480 mode should be checked separately if it is needed for a particular monitor.

---

## Phase 2 — PS/2 Keyboard & Mouse Host Controllers

[rtl/adb.sv](rtl/adb.sv) already expects `ps2_key[10:0]` and `ps2_mouse[24:0]`, so you do not need to touch the ADB protocol layer itself.

### Tasks
1. **PS/2 Keyboard host (`rtl/ps2_kbd_host.sv`) — receiver implemented:**
   * The receiver releases both open-drain lines, synchronizes them to `clk_sys` (32.5 MHz), filters glitches, and validates start, odd parity, and stop bits.
   * Decode Set-2 scan code stream (`0xE0` extended prefix, `0xF0` break prefix, plus special `Pause`/`PrtSc` if desired) into `ps2_key[10:0]`:
     * `ps2_key[10]`: toggle bit on every completed make/break event
     * `ps2_key[9]`: `1` = make (pressed), `0` = break (released)
     * `ps2_key[8]`: `1` = extended (`0xE0`), `0` = normal
     * `ps2_key[7:0]`: Set-2 scan code byte
   * The `Pause` sequence is discarded. The host sends `0xED` and the Caps Lock LED mask when the core's Caps Lock state changes.
   * Verify make/break, extended keys, and error-frame rejection on hardware before booting Mac OS.
2. **PS/2 Mouse host (`rtl/ps2_mouse_host.sv`) — implemented:**
   * On reset, inhibit the clock for at least 100 µs, send `0xFF` (Reset), wait for the `0xFA` ACK, `0xAA` BAT result, and device ID, then send `0xF4` (Enable Data Reporting).
   * Receive and validate PS/2 frames on filtered falling clock edges. Collect 3-byte movement packets (`byte0 = status`, `byte1 = dx`, `byte2 = dy`) and update `ps2_mouse[24:0]` (`{toggle, dy, dx, status}`).
   * Map either the left or right PS/2 button to ADB's single button bit; the middle button is ignored.
   * Verify physical Y-splitter or GPIO wiring for mouse (`PS2_MSCLK`/`PS2_MSDAT`) on your DE0.
3. **Optional cleanup:** Remove unused Mac Plus `ps2_kbd` and `ps2_mouse` instances from [rtl/dataController_top.sv](rtl/dataController_top.sv).

### Periodic Test 2 — Standalone PS/2 Verification (Before Mac Boot)
* **Test 2A (Keyboard):** Temporarily map `ps2_key[9:0]` to `LEDG[9:0]` (or DE0 7-segment display `HEX3..HEX0`).
  * **Pass:** Pressing/releasing keys updates the hex/LED display with the expected Set-2 scan code, `ps2_key[9]` goes `1` on press and `0` on release, `ps2_key[8]` lights for arrow/Windows (`E0`) keys, and `ps2_key[10]` toggles cleanly once per event. Confirm Left/Right `Windows` (Command `E0 1F`/`E0 27`) and `Alt` (Option `11`/`E0 11`) work.
* **Test 2B (Mouse):** Verify initialization, movement, and button reporting using a real PS/2 mouse connected through the DE0's Y-splitter. The previous mouse testbench was removed because it modeled the receive/acknowledgement framing incorrectly.
  * **Pass:** The Mac cursor responds to X/Y movement, and either the left or right mouse button activates the Mac's single button.

---

## Phase 3 — SD Card Controller & ROM Boot Milestone (System 6.0.3 ROM Disk)

This is the major Mac Classic milestone: booting the real Classic 512 KB ROM into its built-in **System 6.0.3 ROM disk** (`⌘⌥XO`) with no SCSI or floppy disk needed yet.

### Implementation
1. **SDSC SPI controller (`rtl/sd_spi.v`) — implemented:**
   * Initializes a standard-capacity SD card using SPI mode (`CMD0`, optional `CMD8`, `CMD55`/`ACMD41`, `CMD58`, `CMD16`) at ≤400 kHz, then reads and writes single sectors with `CMD17` / `CMD24` at `SD_CLK = clk_sys / 2` (16.25 MHz).
   * Uses byte-addressed SDSC LBAs, tries legacy MMC `CMD1` initialization if `CMD55` is rejected, and rejects cards reporting the SDHC/SDXC block-addressing CCS bit. The same controller supports runtime SCSI reads and writes described in Phase 4.
2. **Fixed-offset ROM image — implemented:**
   * Store the 512 KB `boot0.rom` at LBA 2048 (byte offset 1 MiB; sectors 2048–3071). The startup loader reads all 1,024 sectors and feeds the existing SDRAM download handshake, respecting `ioctl_wait`.
   * See the README's **Preparing the SD Card ROM** section for the raw-card write command. Do not use the LBA range for another purpose.
### Periodic Test 3 — SD Read & ROM-Disk Boot
* **Test 3A (SD ROM load) — passed:** Insert an SDSC card containing the ROM at LBA 2048 and power up.
  * **Pass:** `LEDG[9]` (SD/controller error) stays off, the ROM download completes (`LEDG[1]` turns on), and `n_reset` releases (`LEDG[3]` turns on). SDHC cards are intentionally rejected in this milestone.
* **Test 3B (ROM execution) — passed:** With no bootable SCSI disk, the ROM reaches the blinking `?` floppy screen. This verifies ROM execution and video; keyboard-triggered ROM-disk boot remains pending until PS/2 support is implemented.

---

## Phase 4 — SCSI Hard Disk (`ncr5380`)

### Tasks
1. **Wire Slot 0 (`scsi_sd_*`) to the SD block controller — implemented:**
   * Map `sd_lba[0]` to LBA 4096 plus the SCSI LBA, and multiplex SD access between the boot ROM loader and runtime SCSI requests.
   * Mount a fixed 1,048,576-sector (512 MiB) raw disk after the ROM loads. Dynamic VHD containers and filesystem-based image discovery are not supported.
2. **SCSI sector reads and writes — implemented:**
   * Read SCSI sectors into the core's sector buffer and write completed sectors back with SD `CMD24`.
   * SCSI buffer writes are accepted while the target's read request is active; the bridge acknowledges the sector after its transfer completes.
   * Runtime writes are enabled and modify the raw image in place; preserve a backup of the SD card image.

### Periodic Test 4 — SCSI HDD Boot & Read/Write
* **Test 4A (HDD boot) — passed on hardware:** A 512 MiB raw Mac disk image at LBA 4096 boots on the DE0. Its Apple Partition Map, `Apple_Driver43` partition, and HFS volume signature were checked; the source image and card contents remained identical after boot.
* **Test 4B (Read/Write) — pending:** Make a guest-visible change, shut down, and power-cycle the DE0.
  * **Pass:** Changes persist without filesystem corruption; verify with Disk First Aid or an emulator.

---

## Phase 5 — SuperDrive Floppy, PRAM Persistence & Optional FAT32 (PRAM Hardware-Verified)

### Tasks
1. **Floppy (`floppy_loader` + `floppy_sd_writer`, slot 2):** The core loader/writer are present, but the DE0 does not yet mount a floppy image from the SD card.
   * Wire `sd_rd[2]` / `sd_wr[2]` with `FLOPPY_BASE_LBA + sd_lba[2]` and `img_size` (must match exact raw sizes: `409600`, `819200`, `737280`, or `1474560` bytes).
   * Use a DE0 `BUTTON` edge to pulse `img_mounted[2]` (insert/swap floppy) and `SW[3]` for write-protect.
2. **PRAM (`pram_nvr`, slot 3) — implemented and hardware-verified:**
   * Use fixed LBA 3072 (one 512-byte sector), between the ROM region (LBAs 2048–3071) and HDD region (starting at LBA 4096). `releases/MacClassic.nvr` is the initial all-zero image.
   * Mount once after ROM load and SD initialization. The PRAM bridge serializes the slot's 512-byte buffer to the shared SD controller and arbitrates against SCSI requests; the FPGA does not browse a filesystem.
   * PRAM load/save persistence across a power cycle passed on hardware; automatic saves occur after about two seconds of settling.
3. **(Optional) FAT32 File Browser / Soft-CPU Upgrade:**
   * Once raw-offset operation is rock solid, you can add a small soft core (e.g., PicoRV32 or Nios II/e) in the remaining ~4–5K LEs + freed M9Ks to mount `boot0.rom`, `*.vhd`, `*.dsk`, and `*.nvr` from a FAT32 SD card and select floppy images over UART or `BUTTON`+`HEX` display.

### Periodic Test 5 — Full System Acceptance
* **Floppy Read/Write:** Insert an 800K GCR and a 1.44 MB MFM `.dsk` image, copy a file onto the floppy with `SW[3]=0`, eject from Finder, wait for `LEDG[5]` (`wr_int_busy`) to clear, and verify the modified `.dsk` reads back cleanly after reboot.
* **PRAM Persistence — passed on hardware:** PRAM settings survive a power cycle using the SD-backed sector at LBA 3072.
* **640×480 Mode:** Flip `SW[2] = 1`, press reset (`BUTTON[0]`), and verify 640×480 Finder boots and runs smoothly.
