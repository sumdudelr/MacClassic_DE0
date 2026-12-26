//============================================================================
//  Macintosh Classic — Standalone Altera/Terasic DE0 Port (Starter Skeleton)
//
//  Derived from MacClassic_MiSTer (originally based on MacPlus MiSTer core).
//  Target board: Terasic/Altera DE0 (Cyclone III EP3C16F484C6, 8 MB SDRAM).
//
//  This starter top-level removes MiSTer's sys/ framework and audio output,
//  connects Cyclone III ALTPLL + DE0 VGA + switches/LEDs, and leaves clearly
//  marked TODO hooks for:
//    - Phase 2: 8 MB SDRAM adaptation (rtl/sdram.v + vramAccess remap)
//    - Phase 2: PS/2 keyboard receiver
//    - Later phase: SCSI/Floppy/PRAM SD-card block storage
//============================================================================

`timescale 1ns/100ps

module MacClassic_DE0
(
	input         CLOCK_50,
	input   [2:0] BUTTON,      // DE0 pushbuttons (active-low on board)
	input   [9:0] SW,          // DE0 slide switches
	output  [9:0] LEDG,        // DE0 green LEDs
	output  [6:0] HEX0_D,
	output  [6:0] HEX1_D,
	output  [6:0] HEX2_D,
	output  [6:0] HEX3_D,

	// VGA 4-bit resistor DAC
	output  [3:0] VGA_R,
	output  [3:0] VGA_G,
	output  [3:0] VGA_B,
	output        VGA_HS,
	output        VGA_VS,

	// 8 MB (4M x 16-bit) SDRAM
	output        DRAM_CLK,
	output        DRAM_CKE,
	inout  [15:0] DRAM_DQ,
	output [11:0] DRAM_ADDR,
	output        DRAM_BA_0,
	output        DRAM_BA_1,
	output        DRAM_CS_N,
	output        DRAM_WE_N,
	output        DRAM_RAS_N,
	output        DRAM_CAS_N,
	output        DRAM_UDQM,
	output        DRAM_LDQM,

	// PS/2 Keyboard & Mouse (via DE0 PS/2 Y-splitter or GPIO)
	inout         PS2_KBCLK,
	inout         PS2_KBDAT,
	inout         PS2_MSCLK,
	inout         PS2_MSDAT,

	// SD Card (SPI mode)
	output        SD_CLK,
	output        SD_CMD,      // MOSI
	input         SD_DAT0,     // MISO
	output        SD_DAT3,     // CS_n

	// Optional serial / debug UART
	input         UART_RXD,
	output        UART_TXD
);

function [6:0] hex7;
	input [3:0] value;
	begin
		case (value)
			4'h0: hex7 = 7'b1000000;
			4'h1: hex7 = 7'b1111001;
			4'h2: hex7 = 7'b0100100;
			4'h3: hex7 = 7'b0110000;
			4'h4: hex7 = 7'b0011001;
			4'h5: hex7 = 7'b0010010;
			4'h6: hex7 = 7'b0000010;
			4'h7: hex7 = 7'b1111000;
			4'h8: hex7 = 7'b0000000;
			4'h9: hex7 = 7'b0010000;
			4'hA: hex7 = 7'b0001000;
			4'hB: hex7 = 7'b0000011;
			4'hC: hex7 = 7'b1000110;
			4'hD: hex7 = 7'b0100001;
			4'hE: hex7 = 7'b0000110;
			default: hex7 = 7'b0001110;
		endcase
	end
endfunction

wire        btn_reset, sw_res640, sw_wp, sw_vgatest;
wire        pll_locked, pram_ready, scsi_bus_hold;
wire        clk8_en_p, _cpuReset_o;
wire        _hblank, _vblank, pixelOut, hsync, vsync;
wire        dio_download, ldr_int_busy, wr_int_busy, ldr_int_readonly;
wire [1:0]  diskMotor;
wire [1:0]  diskAct;
wire        dsk_int_ins;
reg         bist_switch_meta = 1'b0;
reg         sdram_bist_mode = 1'b0;
wire [21:0] bist_addr;
wire [15:0] bist_din;
wire [1:0]  bist_ds;
wire        bist_we, bist_oe;
wire        bist_active, bist_pass_ok, bist_err_flag;
wire [2:0]  bist_stage, bist_pass_cnt;
wire [15:0] sdram_do, sdram_out, extra_rom_data_demux;
wire [15:0] wr_int_sd_buff_din;
wire        unused_cpu_E, unused_cpu_BGn, unused_cpu_HALTEDn;
wire        unused_loadSound, unused_snd_advance, unused_dskLoadAckExt;
wire        unused_serialRTS, unused_snd_alt;
wire [10:0] unused_audioOut;
wire [21:0] unused_dskWriteAddrExt, unused_dskCommitAddrExt;
wire [15:0] unused_dskWriteDataExt, unused_dskCommitBufDataExt;
wire [7:0]  unused_dskCommitBufAddrExt;
wire        unused_dskWriteReqExt, unused_dskCommitDoneExt, unused_dskCommitBufWrExt;
wire signed [15:0] unused_cd_snd_l, unused_cd_snd_r;
reg         rom_loaded = 1'b0;
reg         n_reset = 1'b0;
reg         disk_act = 1'b0;
reg         scsi_storage_seen = 1'b0;
reg [2:0]   scsi_read_count = 3'd0;
reg [1:0]   scsi_active_slot = 2'd0;
reg         scsi_lba1_read_seen = 1'b0;
reg         scsi_lba1_signature_seen = 1'b0;
reg         scsi_lba98_read_seen = 1'b0;
reg         scsi_lba98_signature_seen = 1'b0;
reg [31:0]  scsi_read_lba0 = 32'd0;
reg [31:0]  scsi_read_lba1 = 32'd0;
reg [31:0]  scsi_read_lba2 = 32'd0;
reg [31:0]  scsi_read_lba3 = 32'd0;
reg [15:0]  scsi_read_word0 = 16'd0;
reg [15:0]  scsi_read_word1 = 16'd0;
reg [15:0]  scsi_read_word2 = 16'd0;
reg [15:0]  scsi_read_word3 = 16'd0;
reg         dsk_int_ds = 1'b0, dsk_int_mfm = 1'b0, dsk_int_hd = 1'b0;
reg         old_cyc = 1'b0;
integer     timeout = 0;
wire        sd_ready, sd_busy, sd_error, sd_sector_done;
wire [3:0]  sd_error_code;
wire [15:0] sd_word_data;
wire        sd_word_valid;
wire        sd_loader_word_valid, sd_loader_word_ready;
wire        sd_bridge_word_valid, sd_bridge_word_ready, sd_spi_word_ready;
wire        sd_pram_word_valid, sd_pram_word_ready;
wire [31:0] sd_rom_lba;
wire        sd_rom_read;
wire [31:0] sd_spi_lba, scsi_disk_lba, pram_storage_lba;
wire        sd_spi_rd, sd_spi_wr;
wire [15:0] sd_spi_write_word_data;
wire        sd_spi_write_word_valid, sd_spi_write_word_ready;
wire        rom_download_active, rom_download_done, rom_download_error;
wire        rom_ioctl_write;
wire [24:0] rom_ioctl_addr;
wire [15:0] rom_ioctl_data;
wire        scsi_storage_rd, scsi_storage_wr, scsi_storage_ack, scsi_storage_error;
wire        scsi_storage_busy;
wire        scsi_read_complete;
wire [7:0]  scsi_storage_buff_addr;
wire [15:0] scsi_storage_buff_dout, scsi_storage_write_word_data;
wire        scsi_storage_buff_wr, scsi_storage_write_word_valid;
wire        pram_storage_rd, pram_storage_wr, pram_storage_ack, pram_storage_busy;
wire [15:0] pram_storage_write_word_data, pram_storage_buff_dout;
wire        pram_storage_write_word_valid, pram_storage_buff_wr;
wire [7:0]  pram_storage_buff_addr;
wire        pram_sd_pending;
wire        ioctl_write;
wire [24:0] ioctl_addr;
wire [15:0] ioctl_data;
wire        sd_debug_active = sd_error | rom_download_error | scsi_storage_error;
wire [3:0]  sd_debug_code = sd_error ? sd_error_code :
                            rom_download_error ? 4'hF : 4'hB;
wire [3:0]  scsi_debug_status = {scsi_lba98_signature_seen, scsi_lba98_read_seen,
                                 scsi_lba1_signature_seen, scsi_lba1_read_seen};
wire [15:0] scsi_display_lba = (SW[7:6] == 2'b00) ? scsi_read_lba0[15:0] :
                               (SW[7:6] == 2'b01) ? scsi_read_lba1[15:0] :
                               (SW[7:6] == 2'b10) ? scsi_read_lba2[15:0] :
                                                    scsi_read_lba3[15:0];
wire [15:0] scsi_display_word = (SW[7:6] == 2'b00) ? scsi_read_word0 :
                                (SW[7:6] == 2'b01) ? scsi_read_word1 :
                                (SW[7:6] == 2'b10) ? scsi_read_word2 :
                                                     scsi_read_word3;
wire [15:0] scsi_display_value = SW[5] ? scsi_display_word : scsi_display_lba;
wire [10:0] ps2_key;
wire [24:0] ps2_mouse;
wire        capslock;
reg         ioctl_wait = 1'b0;

localparam [31:0] SCSI_HDD_BASE_LBA = 32'd4096;
localparam [31:0] SCSI_HDD_BLOCKS = 32'd1048576;
localparam [31:0] PRAM_NVR_BASE_LBA = 32'd3072;

// -------------------- Board Controls & Status LEDs --------------------
// SW[1:0] : RAM size (00 = 1 MB, 01 = 2 MB, 10/11 = 4 MB)
// SW[2]   : Resolution (0 = 512x342 Original, 1 = 640x480)
// SW[3]   : Floppy write protect (1 = write-protected, 0 = writable)
// SW[4]   : SDRAM BIST (1 = destructive memory test, 0 = normal operation)
// SW[8]   : SCSI diagnostic display enable
// SW[7:6] : SCSI diagnostic request number
// SW[5]   : SCSI diagnostic value (0 = LBA, 1 = first raw word)
// SW[9]   : VGA hardware smoke-test pattern (1 = test pattern, 0 = Mac video)
// BUTTON[0]: System reset (active-low on DE0)

assign btn_reset  = ~BUTTON[0];
assign sw_res640  = SW[2];
assign sw_wp      = SW[3];
assign sw_vgatest = SW[9];

assign LEDG[0] = pll_locked;
assign LEDG[1] = rom_loaded;
assign LEDG[2] = pram_ready;
assign LEDG[3] = n_reset;
assign LEDG[4] = (disk_act ^ |diskMotor) | scsi_storage_seen;
assign LEDG[8:5] = sd_debug_active ? sd_debug_code :
                   SW[8] ? scsi_debug_status :
                   {bist_pass_ok, bist_active, scsi_bus_hold,
                    ldr_int_busy | wr_int_busy | scsi_read_complete};
assign LEDG[9] = bist_err_flag | sd_error | rom_download_error | scsi_storage_error;
assign HEX0_D = SW[8] ? hex7(scsi_display_value[3:0]) : 7'b1111111;
assign HEX1_D = SW[8] ? hex7(scsi_display_value[7:4]) : 7'b1111111;
assign HEX2_D = SW[8] ? hex7(scsi_display_value[11:8]) : 7'b1111111;
assign HEX3_D = SW[8] ? hex7(scsi_display_value[15:12]) : 7'b1111111;

// -------------------- Clocks (ALTPLL) --------------------
wire clk_mem;     // 65.0 MHz
wire clk_sys;     // 32.5 MHz

pll pll (
	.refclk   (CLOCK_50),
	.outclk_0 (clk_mem),
	.outclk_1 (clk_sys),
	.locked   (pll_locked)
);

always @(posedge clk_sys) begin
	bist_switch_meta <= SW[4];
	sdram_bist_mode  <= bist_switch_meta;
end

// -------------------- Reset & Latched Config --------------------
reg [1:0] status_mem = 2'd0;
reg       status_res640 = 1'b0;

wire      pram_restart;
reg       pram_rst_req = 1'b0;
wire      status_turbo = status_res640;

always @(posedge clk_sys) begin
	if (!pll_locked || sdram_bist_mode)
		rom_loaded <= 1'b0;
	else if (rom_download_done)
		rom_loaded <= 1'b1;
end

always @(posedge clk_sys) begin
	reg [15:0] rst_cnt;

	if (pram_restart) pram_rst_req <= 1'b1;

	if (clk8_en_p) begin
		if (sdram_bist_mode || ~pll_locked || btn_reset || ~_cpuReset_o || ~rom_loaded || ~pram_ready || pram_rst_req) begin
			pram_rst_req  <= 1'b0;
			rst_cnt       <= 16'hFFFF;
			n_reset       <= 1'b0;
			status_res640 <= sw_res640;
		end else if (rst_cnt != 16'd0) begin
			rst_cnt       <= rst_cnt - 1'd1;
			status_mem    <= SW[1:0];
			status_res640 <= sw_res640;
		end else begin
			n_reset       <= 1'b1;
		end
	end
end

// -------------------- VGA Video Output --------------------
// videoTimer.v outputs line-doubled 512x342 at ~48.36 kHz / 60 Hz (VGA compatible).
reg  vid_blank = 1'b1;
reg  vid_px, vid_ln, vid_hb_d;
always @(posedge clk_sys) begin
	vid_hb_d <= _hblank;
	vid_px   <= _hblank ? ~vid_px : 1'b0;
	if (vid_hb_d & ~_hblank) vid_ln <= ~vid_ln;
	if (~_vblank) vid_ln <= 1'b0;
end

reg [3:0] hblank_sr;
always @(posedge clk_sys) hblank_sr <= {hblank_sr[2:0], _hblank};
wire vga_de = _vblank & _hblank & hblank_sr[3];

wire vid_pixel = sw_vgatest              ? (vid_px ^ vid_ln) :
                 (status_res640 & vid_blank) ? (vid_px ^ vid_ln) :
                                           pixelOut;

// Blank RGB outside active display area for clean VGA sync/black level
assign VGA_R  = {4{vga_de & vid_pixel}};
assign VGA_G  = {4{vga_de & vid_pixel}};
assign VGA_B  = {4{vga_de & vid_pixel}};
assign VGA_HS = hsync;
assign VGA_VS = vsync;

// -------------------- PS/2 Keyboard & Mouse Hosts --------------------
ps2_kbd_host keyboard_host (
	.clk       (clk_sys),
	.reset     (~n_reset | sdram_bist_mode | ~pll_locked),
	.capslock  (capslock),
	.PS2_KBCLK (PS2_KBCLK),
	.PS2_KBDAT (PS2_KBDAT),
	.ps2_key   (ps2_key)
);

ps2_mouse_host mouse_host (
	.clk        (clk_sys),
	.reset      (~n_reset | sdram_bist_mode | ~pll_locked),
	.PS2_MSCLK  (PS2_MSCLK),
	.PS2_MSDAT  (PS2_MSDAT),
	.ps2_mouse (ps2_mouse)
);

assign dio_download = rom_download_active;
assign ioctl_write  = rom_ioctl_write;
assign ioctl_addr   = rom_ioctl_addr;
assign ioctl_data   = rom_ioctl_data;

assign sd_spi_rd = rom_download_active ? sd_rom_read :
                   pram_storage_busy ? pram_storage_rd : scsi_storage_rd;
assign sd_spi_wr = rom_download_active ? 1'b0 :
                   pram_storage_busy ? pram_storage_wr : scsi_storage_wr;
assign sd_spi_lba = rom_download_active ? sd_rom_lba :
                    pram_storage_busy ? pram_storage_lba : scsi_disk_lba;
assign sd_spi_word_ready = rom_download_active ? sd_loader_word_ready :
                           pram_storage_busy ? sd_pram_word_ready : sd_bridge_word_ready;
assign sd_spi_write_word_data = rom_download_active ? 16'd0 :
                                pram_storage_busy ? pram_storage_write_word_data :
                                                    scsi_storage_write_word_data;
assign sd_spi_write_word_valid = !rom_download_active &&
                                (pram_storage_busy ? pram_storage_write_word_valid :
                                                     scsi_storage_write_word_valid);
assign sd_loader_word_valid = rom_download_active && sd_word_valid;
assign sd_bridge_word_valid = !rom_download_active && !pram_storage_busy && sd_word_valid;
assign sd_pram_word_valid = !rom_download_active && pram_storage_busy && sd_word_valid;

sd_spi sd_spi (
	.clk         (clk_sys),
	.reset       (!pll_locked || sdram_bist_mode),
	.sd_clk      (SD_CLK),
	.sd_mosi     (SD_CMD),
	.sd_miso     (SD_DAT0),
	.sd_cs_n     (SD_DAT3),
	.rd          (sd_spi_rd),
	.rd_lba      (sd_spi_lba),
	.wr          (sd_spi_wr),
	.wr_lba      (sd_spi_lba),
	.write_word_data  (sd_spi_write_word_data),
	.write_word_valid (sd_spi_write_word_valid),
	.write_word_ready (sd_spi_write_word_ready),
	.ready       (sd_ready),
	.busy        (sd_busy),
	.error       (sd_error),
	.error_code  (sd_error_code),
	.word_data   (sd_word_data),
	.word_valid  (sd_word_valid),
	.word_ready  (sd_spi_word_ready),
	.sector_done (sd_sector_done)
);

sd_rom_loader sd_rom_loader (
	.clk              (clk_sys),
	.reset            (!pll_locked || sdram_bist_mode),
	.sd_ready         (sd_ready),
	.sd_error         (sd_error),
	.sd_rd            (sd_rom_read),
	.sd_lba           (sd_rom_lba),
	.sd_sector_done   (sd_sector_done),
	.sd_word_data     (sd_word_data),
	.sd_word_valid    (sd_loader_word_valid),
	.sd_word_ready    (sd_loader_word_ready),
	.ioctl_wait       (ioctl_wait),
	.download_active  (rom_download_active),
	.ioctl_write      (rom_ioctl_write),
	.ioctl_addr       (rom_ioctl_addr),
	.ioctl_data       (rom_ioctl_data),
	.done             (rom_download_done),
	.error            (rom_download_error)
);

// Set SCSI_DEVS = 1 (internal HDD only) to save 16 M9Ks & ~818 LEs on EP3C16.
localparam SCSI_DEVS   = 1;
localparam SCSI_CD_DEV = SCSI_DEVS;
localparam VDNUM       = 4;
localparam VD_PRAM     = 3;

wire        scsi_disk_mounted = rom_download_done && sd_ready && !sd_error;
reg         pram_mount_sent = 1'b0;
wire        pram_mount_pulse = rom_loaded && sd_ready && !pram_mount_sent;
always @(posedge clk_sys) begin
	if (!pll_locked || sdram_bist_mode)
		pram_mount_sent <= 1'b0;
	else if (pram_mount_pulse)
		pram_mount_sent <= 1'b1;
end

wire [31:0] sd_lba[VDNUM];
wire  [VDNUM-1:0] sd_rd;
wire  [VDNUM-1:0] sd_wr;
wire  [VDNUM-1:0] sd_ack = {pram_storage_ack, 2'b00, scsi_storage_ack};
wire [12:0] sd_buff_addr = {5'd0, scsi_storage_buff_addr};
wire [15:0] sd_buff_dout = scsi_storage_buff_dout;
wire [15:0] sd_buff_din[VDNUM];
wire        sd_buff_wr   = scsi_storage_buff_wr;
wire  [VDNUM-1:0] img_mounted = {pram_mount_pulse, 2'b00, scsi_disk_mounted};
wire [63:0] img_size = {23'd0, SCSI_HDD_BLOCKS, 9'd0};
wire        img_readonly = 1'b0;

// -------------------- Core Interconnects --------------------
wire [1:0] configRAMSize = (status_mem == 2'd0) ? 2'b10 : // 1 MB
                           (status_mem == 2'd1) ? 2'b01 : // 2 MB
                                                  2'b11;  // 4 MB

wire clk8, _cpuReset, _cpuUDS, _cpuLDS, _cpuRW, _cpuAS;
wire clk8_en_n, clk16_en_p, clk16_en_n;
wire _cpuVMA, _cpuVPA, _cpuDTACK;
wire E_rising, E_falling;
wire [2:0] _cpuIPL, cpuFC;
wire [23:0] cpuAddr;
wire [15:0] cpuDataOut;

wire _romOE, _ramOE, _ramWE, _memoryUDS, _memoryLDS;
wire videoBusControl, dioBusControl, cpuBusControl, memoryLatch, vramAccess;
wire [21:0] memoryAddr;
wire [15:0] memoryDataOut;

wire vid_alt, loadPixels;
wire memoryOverlayOn, selectSCSI, selectSCC, selectIWM, selectVIA, selectRAM, selectROM, selectSEOverlay;
wire [15:0] dataControllerDataOut;

// -------------------- 640x480 Turbo DTACK & Blanking --------------------
reg        turbo_dtack_en, cpuBusControl_d;
reg  [2:0] cpu_slot = 3'd0;
wire       turbo_slot_ok = !(cpu_slot[0] & (cpu_slot[2:1] != 2'd0));
wire       turbo_vram    = status_res640 && (cpuAddr[23:16] == 8'h54);

always @(posedge clk_sys) begin
	if (!_cpuReset) begin
		turbo_dtack_en <= 1'b0;
	end else begin
		cpuBusControl_d <= cpuBusControl;
		if (!cpuBusControl_d & cpuBusControl) cpu_slot <= cpu_slot + 1'd1;
		if (_cpuAS) turbo_dtack_en <= 1'b0;
		if (!_cpuAS & ((!cpuBusControl_d & cpuBusControl & turbo_slot_ok) | (!selectROM & !selectRAM & !turbo_vram)))
			turbo_dtack_en <= 1'b1;
	end
end

reg [14:0] vram_wr_cnt = 15'd0;
reg        vid_as_d;
always @(posedge clk_sys) begin
	vid_as_d <= _cpuAS;
	if (!n_reset) begin
		vid_blank   <= 1'b1;
		vram_wr_cnt <= 15'd0;
	end else if (vid_as_d && !_cpuAS && turbo_vram && !_cpuRW) begin
		if (vram_wr_cnt[14]) vid_blank <= 1'b0;
		else vram_wr_cnt <= vram_wr_cnt + 1'd1;
	end
end

assign _cpuVPA   = (cpuFC == 3'b111) ? 1'b0 : ~(!_cpuAS && cpuAddr[23:21] == 3'b111);
assign _cpuDTACK = ~(!_cpuAS && cpuAddr[23:21] != 3'b111) | scsi_bus_hold | (status_turbo & !turbo_dtack_en);

// -------------------- CPU (fx68k) --------------------
wire cpu_en_p = status_turbo ? clk16_en_p : clk8_en_p;
wire cpu_en_n = status_turbo ? clk16_en_n : clk8_en_n;

assign cpuAddr[0] = 1'b0;

fx68k fx68k (
	.clk        (clk_sys),
	.extReset   (!_cpuReset),
	.pwrUp      (!_cpuReset),
	.enPhi1     (cpu_en_p),
	.enPhi2     (cpu_en_n),
	.eRWn       (_cpuRW),
	.ASn        (_cpuAS),
	.LDSn       (_cpuLDS),
	.UDSn       (_cpuUDS),
	.E          (unused_cpu_E),
	.E_div      (status_turbo),
	.E_PosClkEn (E_falling),
	.E_NegClkEn (E_rising),
	.VMAn       (_cpuVMA),
	.FC0        (cpuFC[0]),
	.FC1        (cpuFC[1]),
	.FC2        (cpuFC[2]),
	.BGn        (unused_cpu_BGn),
	.oRESETn    (_cpuReset_o),
	.oHALTEDn   (unused_cpu_HALTEDn),
	.DTACKn     (_cpuDTACK),
	.VPAn       (_cpuVPA),
	.HALTn      (1'b1),
	.BERRn      (1'b1),
	.BRn        (1'b1),
	.BGACKn     (1'b1),
	.IPL0n      (_cpuIPL[0]),
	.IPL1n      (_cpuIPL[1]),
	.IPL2n      (_cpuIPL[2]),
	.iEdb       (dataControllerDataOut),
	.oEdb       (cpuDataOut),
	.eab        (cpuAddr[23:1])
);

// -------------------- Address Controller --------------------
wire [21:0] dskReadAddrInt, dskReadAddrExt;
wire        dskReadAckInt, dskReadAckExt;
wire [21:0] ldr_int_wr_addr, wc_int_wr_addr;
wire        ldr_int_wr_req,  wc_int_wr_req;
wire        ldr_int_wr_ack,  wc_int_wr_ack;
wire [15:0] ldr_int_wr_data, wc_int_wr_data;
wire        dskLoadWrEn, dskLoadSelExt;

wire [21:0] slot3_int_addr = ldr_int_wr_req ? ldr_int_wr_addr : wc_int_wr_addr;
wire        slot3_int_req  = ldr_int_wr_req | wc_int_wr_req;
wire [15:0] slot3_int_data = ldr_int_wr_req ? ldr_int_wr_data : wc_int_wr_data;
wire        slot3_int_ack_raw, slot3_int_ack;
assign slot3_int_ack  = slot3_int_ack_raw & ~dio_download;
assign ldr_int_wr_ack = slot3_int_ack &  ldr_int_wr_req;
assign wc_int_wr_ack  = slot3_int_ack & ~ldr_int_wr_req;

addrController_top ac0 (
	.clk             (clk_sys),
	.clk8            (clk8),
	.clk8_en_p       (clk8_en_p),
	.clk8_en_n       (clk8_en_n),
	.clk16_en_p      (clk16_en_p),
	.clk16_en_n      (clk16_en_n),
	.cpuAddr         (cpuAddr),
	._cpuUDS         (_cpuUDS),
	._cpuLDS         (_cpuLDS),
	._cpuRW          (_cpuRW),
	._cpuAS          (_cpuAS),
	.turbo           (status_turbo),
	.configROMSize   (2'b11),
	.configRAMSize   (configRAMSize),
	.memoryAddr      (memoryAddr),
	.memoryLatch     (memoryLatch),
	._memoryUDS      (_memoryUDS),
	._memoryLDS      (_memoryLDS),
	._romOE          (_romOE),
	._ramOE          (_ramOE),
	._ramWE          (_ramWE),
	.videoBusControl (videoBusControl),
	.dioBusControl   (dioBusControl),
	.cpuBusControl   (cpuBusControl),
	.selectSCSI      (selectSCSI),
	.selectSCC       (selectSCC),
	.selectIWM       (selectIWM),
	.selectVIA       (selectVIA),
	.selectRAM       (selectRAM),
	.selectROM       (selectROM),
	.selectSEOverlay (selectSEOverlay),
	.hsync           (hsync),
	.vsync           (vsync),
	._hblank         (_hblank),
	._vblank         (_vblank),
	.loadPixels      (loadPixels),
	.vid_alt         (vid_alt),
	.res640          (status_res640),
	.vramAccess      (vramAccess),
	.memoryOverlayOn (memoryOverlayOn),
	.snd_alt         (1'b0),
	.loadSound       (unused_loadSound),
	.snd_advance     (unused_snd_advance),
	.dskReadAddrInt  (dskReadAddrInt),
	.dskReadAckInt   (dskReadAckInt),
	.dskReadAddrExt  (dskReadAddrExt),
	.dskReadAckExt   (dskReadAckExt),
	.dskLoadAddrInt  (slot3_int_addr),
	.dskLoadReqInt   (slot3_int_req & ~dio_download),
	.dskLoadAckInt   (slot3_int_ack_raw),
	.dskLoadAddrExt  (22'd0),
	.dskLoadReqExt   (1'b0),
	.dskLoadAckExt   (unused_dskLoadAckExt),
	.dskLoadWrEn     (dskLoadWrEn),
	.dskLoadSelExt   (dskLoadSelExt)
);

// -------------------- Data Controller & Peripherals --------------------
wire [1:0] diskEject;
wire       wc_int_commit_done, wc_int_commit_buf_wr;
wire [21:0] wc_int_commit_addr;
wire [7:0]  wc_int_commit_buf_addr;
wire [15:0] wc_int_commit_buf_data;

wire [31:0] scsi_sd_lba[SCSI_DEVS];
wire [15:0] scsi_sd_buff_din[SCSI_DEVS];
wire [SCSI_DEVS-1:0] scsi_sd_rd, scsi_sd_wr;
assign sd_lba[0]      = scsi_sd_lba[0];
assign sd_buff_din[0] = scsi_sd_buff_din[0];
assign sd_lba[1]      = 32'd0;
assign sd_buff_din[1] = 16'd0;

always @(posedge clk_sys) begin
	if (!pll_locked || sdram_bist_mode || btn_reset) begin
		scsi_storage_seen <= 1'b0;
		scsi_read_count <= 3'd0;
		scsi_active_slot <= 2'd0;
		scsi_lba1_read_seen <= 1'b0;
		scsi_lba1_signature_seen <= 1'b0;
		scsi_lba98_read_seen <= 1'b0;
		scsi_lba98_signature_seen <= 1'b0;
		scsi_read_lba0 <= 32'd0;
		scsi_read_lba1 <= 32'd0;
		scsi_read_lba2 <= 32'd0;
		scsi_read_lba3 <= 32'd0;
		scsi_read_word0 <= 16'd0;
		scsi_read_word1 <= 16'd0;
		scsi_read_word2 <= 16'd0;
		scsi_read_word3 <= 16'd0;
	end else begin
		if (scsi_storage_rd || scsi_storage_wr)
			scsi_storage_seen <= 1'b1;
		if (scsi_storage_rd && (scsi_read_count < 3'd4)) begin
			scsi_active_slot <= scsi_read_count[1:0];
			case (scsi_read_count)
				3'd0: scsi_read_lba0 <= scsi_sd_lba[0];
				3'd1: scsi_read_lba1 <= scsi_sd_lba[0];
				3'd2: scsi_read_lba2 <= scsi_sd_lba[0];
				default: scsi_read_lba3 <= scsi_sd_lba[0];
			endcase
			scsi_read_count <= scsi_read_count + 3'd1;
		end
		if (scsi_storage_buff_wr && (scsi_storage_buff_addr == 8'd0)) begin
			case (scsi_active_slot)
				2'd0: scsi_read_word0 <= sd_word_data;
				2'd1: scsi_read_word1 <= sd_word_data;
				2'd2: scsi_read_word2 <= sd_word_data;
				2'd3: scsi_read_word3 <= sd_word_data;
			endcase
			if (scsi_sd_lba[0] == 32'd1) begin
				scsi_lba1_read_seen <= 1'b1;
				if (sd_word_data == 16'h504D)
					scsi_lba1_signature_seen <= 1'b1;
			end
			if (scsi_sd_lba[0] == 32'd98) begin
				scsi_lba98_read_seen <= 1'b1;
				if (sd_word_data == 16'h4244)
					scsi_lba98_signature_seen <= 1'b1;
			end
		end
	end
end

wire [7:0] pram_ext_addr, pram_ext_wdata, pram_ext_q;
wire       pram_ext_we, pram_ext_ready, pram_wr;
wire       pram_sd_rd, pram_sd_wr, ldr_int_sd_rd, wr_int_sd_wr;

assign sd_rd = {pram_sd_rd, ldr_int_sd_rd, 1'b0, scsi_sd_rd[0]};
assign sd_wr = {pram_sd_wr, wr_int_sd_wr,  1'b0, scsi_sd_wr[0]};

wire wp_int = sw_wp | ldr_int_readonly;

dataController_top #(.SCSI_DEVS(SCSI_DEVS), .SCSI_CD_DEV(SCSI_CD_DEV)) dc0 (
	.clk32              (clk_sys),
	.clk8_en_p          (clk8_en_p),
	.clk8_en_n          (clk8_en_n),
	.clk16_en_n         (clk16_en_n),
	.E_rising           (E_rising),
	.E_falling          (E_falling),
	.machineType        (1'b1),
	.turbo              (status_turbo),
	._systemReset       (n_reset & ~sdram_bist_mode),
	._cpuReset          (_cpuReset),
	._cpuIPL            (_cpuIPL),
	._cpuUDS            (_cpuUDS),
	._cpuLDS            (_cpuLDS),
	._cpuRW             (_cpuRW),
	._cpuVMA            (_cpuVMA),
	.cpuDataIn          (cpuDataOut),
	.cpuDataOut         (dataControllerDataOut),
	.scsi_bus_hold      (scsi_bus_hold),
	.cpuAddrRegHi       (cpuAddr[12:9]),
	.cpuAddrRegMid      (cpuAddr[6:4]),
	.cpuAddrRegLo       (cpuAddr[2:1]),
	.selectSCSI         (selectSCSI),
	.selectSCC          (selectSCC),
	.selectIWM          (selectIWM),
	.selectVIA          (selectVIA),
	.selectSEOverlay    (selectSEOverlay),
	.cpuBusControl      (cpuBusControl),
	.videoBusControl    (videoBusControl),
	.memoryDataOut      (memoryDataOut),
	.memoryDataIn       (sdram_do),
	.memoryLatch        (memoryLatch),
	.ps2_key            (ps2_key),
	.capslock           (capslock),
	.ps2_mouse          (ps2_mouse),
	.mouse_accum        (1'b1),
	.mouse_scale        (7'd32),
	.serialIn           (UART_RXD),
	.serialOut          (UART_TXD),
	.serialCTS          (1'b1),
	.serialRTS          (unused_serialRTS),
	.timestamp          (33'd0),
	.rtc_bcd            (65'd0),
	.pram_ext_addr      (pram_ext_addr),
	.pram_ext_we        (pram_ext_we),
	.pram_ext_wdata     (pram_ext_wdata),
	.pram_ext_ready     (pram_ext_ready),
	.pram_ext_q         (pram_ext_q),
	.pram_wr            (pram_wr),
	._hblank            (_hblank),
	._vblank            (_vblank),
	.pixelOut           (pixelOut),
	.loadPixels         (loadPixels),
	.vid_alt            (vid_alt),
	.memoryOverlayOn    (memoryOverlayOn),
	// Audio dropped intentionally for DE0 port
	.audioOut           (unused_audioOut),
	.snd_alt            (unused_snd_alt),
	.loadSound          (1'b0),
	.snd_advance        (1'b0),
	.insertDisk         ({1'b0, dsk_int_ins}),
	.diskSides          ({1'b0, dsk_int_ds}),
	.mediaSides         (2'b11),
	.diskMFM            ({1'b0, dsk_int_mfm}),
	.diskHD             ({1'b0, dsk_int_hd}),
	.diskEject          (diskEject),
	.dskReadAddrInt     (dskReadAddrInt),
	.dskReadAckInt      (dskReadAckInt),
	.dskReadAddrExt     (dskReadAddrExt),
	.dskReadAckExt      (dskReadAckExt),
	.diskMotor          (diskMotor),
	.diskAct            (diskAct),
	.writeProtect       ({1'b1, wp_int}),
	.dskWriteAddrInt    (wc_int_wr_addr),
	.dskWriteDataInt    (wc_int_wr_data),
	.dskWriteReqInt     (wc_int_wr_req),
	.dskWriteAckInt     (wc_int_wr_ack),
	.dskWriteAddrExt    (unused_dskWriteAddrExt),
	.dskWriteDataExt    (unused_dskWriteDataExt),
	.dskWriteReqExt     (unused_dskWriteReqExt),
	.dskWriteAckExt     (1'b0),
	.dskCommitDoneInt   (wc_int_commit_done),
	.dskCommitAddrInt   (wc_int_commit_addr),
	.dskCommitBufWrInt  (wc_int_commit_buf_wr),
	.dskCommitBufAddrInt(wc_int_commit_buf_addr),
	.dskCommitBufDataInt(wc_int_commit_buf_data),
	.dskCommitDoneExt   (unused_dskCommitDoneExt),
	.dskCommitAddrExt   (unused_dskCommitAddrExt),
	.dskCommitBufWrExt  (unused_dskCommitBufWrExt),
	.dskCommitBufAddrExt(unused_dskCommitBufAddrExt),
	.dskCommitBufDataExt(unused_dskCommitBufDataExt),
	.img_mounted        (img_mounted[0]),
	.img_size           (img_size[40:9]),
	.cd_enable          (1'b0),
	.io_lba             (scsi_sd_lba),
	.io_rd              (scsi_sd_rd),
	.io_wr              (scsi_sd_wr),
	.io_ack             (sd_ack[0]),
	.sd_buff_addr       (sd_buff_addr[7:0]),
	.sd_buff_addr_hi    (sd_buff_addr[12:8]),
	.sd_buff_dout       (sd_buff_dout),
	.sd_buff_din        (scsi_sd_buff_din),
	.sd_buff_wr         (sd_buff_wr),
	.cd_snd_l           (unused_cd_snd_l),
	.cd_snd_r           (unused_cd_snd_r)
);

scsi_sd_bridge
#(
	.DISK_BASE_LBA (SCSI_HDD_BASE_LBA),
	.DISK_BLOCKS   (SCSI_HDD_BLOCKS)
)
scsi_sd_bridge (
	.clk                    (clk_sys),
	.reset                  (!pll_locked || sdram_bist_mode),
	.sd_ready               (sd_ready && !rom_download_active && !pram_sd_pending),
	.sd_error               (sd_error),
	.sd_sector_done         (sd_sector_done),
	.sd_word_data           (sd_word_data),
	.sd_word_valid          (sd_bridge_word_valid),
	.sd_word_ready          (sd_bridge_word_ready),
	.sd_lba                 (scsi_disk_lba),
	.sd_rd                  (scsi_storage_rd),
	.sd_wr                  (scsi_storage_wr),
	.sd_write_word_data     (scsi_storage_write_word_data),
	.sd_write_word_valid    (scsi_storage_write_word_valid),
	.sd_write_word_ready    (sd_spi_write_word_ready),
	.scsi_rd                (scsi_sd_rd[0]),
	.scsi_wr                (scsi_sd_wr[0]),
	.scsi_lba               (scsi_sd_lba[0]),
	.scsi_ack               (scsi_storage_ack),
	.read_complete          (scsi_read_complete),
	.scsi_buff_din          (scsi_sd_buff_din[0]),
	.scsi_buff_addr         (scsi_storage_buff_addr),
	.scsi_buff_dout         (scsi_storage_buff_dout),
	.scsi_buff_wr           (scsi_storage_buff_wr),
	.busy                   (scsi_storage_busy),
	.error                  (scsi_storage_error)
);

// -------------------- PRAM & Floppy Loaders --------------------
pram_nvr
#(
	.IMAGE_BASE_LBA (PRAM_NVR_BASE_LBA)
)
pram_nvr (
	.clk          (clk_sys),
	.reset        (!pll_locked || sdram_bist_mode),
	.rom_loaded   (rom_loaded),
	.mac_reset    (!n_reset),
	.img_mounted  (img_mounted[VD_PRAM]),
	.img_size     (64'd512),
	.sd_lba       (sd_lba[VD_PRAM]),
	.sd_pending   (pram_sd_pending),
	.sd_rd        (pram_sd_rd),
	.sd_wr        (pram_sd_wr),
	.sd_ack       (sd_ack[VD_PRAM]),
	.sd_buff_addr (pram_storage_buff_addr),
	.sd_buff_dout (pram_storage_buff_dout),
	.sd_buff_din  (sd_buff_din[VD_PRAM]),
	.sd_buff_wr   (pram_storage_buff_wr),
	.osd_status   (1'b0),
	.save_req     (1'b0),
	.ext_addr     (pram_ext_addr),
	.ext_we       (pram_ext_we),
	.ext_wdata    (pram_ext_wdata),
	.ext_ready    (pram_ext_ready),
	.ext_q        (pram_ext_q),
	.pram_wr      (pram_wr),
	.ready        (pram_ready),
	.restart      (pram_restart)
);

pram_sd_bridge pram_sd_bridge (
	.clk                    (clk_sys),
	.reset                  (!pll_locked || sdram_bist_mode),
	.sd_ready               (sd_ready && !rom_download_active && !scsi_storage_busy),
	.sd_error               (sd_error),
	.sd_sector_done         (sd_sector_done),
	.sd_word_data           (sd_word_data),
	.sd_word_valid          (sd_pram_word_valid),
	.sd_word_ready          (sd_pram_word_ready),
	.sd_lba                 (pram_storage_lba),
	.sd_rd                  (pram_storage_rd),
	.sd_wr                  (pram_storage_wr),
	.sd_write_word_data     (pram_storage_write_word_data),
	.sd_write_word_valid    (pram_storage_write_word_valid),
	.sd_write_word_ready    (sd_spi_write_word_ready),
	.media_lba              (sd_lba[VD_PRAM]),
	.media_rd               (pram_sd_rd),
	.media_wr               (pram_sd_wr),
	.media_ack              (pram_storage_ack),
	.media_buff_din         (sd_buff_din[VD_PRAM]),
	.media_buff_addr        (pram_storage_buff_addr),
	.media_buff_dout        (pram_storage_buff_dout),
	.media_buff_wr          (pram_storage_buff_wr),
	.busy                   (pram_storage_busy)
);

wire [31:0] ldr_int_sd_lba, wr_int_sd_lba;
assign sd_lba[2]      = ldr_int_busy ? ldr_int_sd_lba : wr_int_sd_lba;
assign sd_buff_din[2] = wr_int_sd_buff_din;

wire       ldr_int_done;
wire [63:0] ldr_int_size;

floppy_loader ldr_int (
	.clk_sys          (clk_sys),
	.reset            (!pll_locked),
	.img_mounted      (img_mounted[2]),
	.img_size         (img_size),
	.img_readonly     (img_readonly),
	.sd_lba           (ldr_int_sd_lba),
	.sd_rd            (ldr_int_sd_rd),
	.sd_ack           (sd_ack[2]),
	.sd_buff_addr     (sd_buff_addr[7:0]),
	.sd_buff_dout     (sd_buff_dout),
	.sd_buff_wr       (sd_buff_wr),
	.wr_addr          (ldr_int_wr_addr),
	.wr_data          (ldr_int_wr_data),
	.wr_req           (ldr_int_wr_req),
	.wr_ack           (ldr_int_wr_ack),
	.done             (ldr_int_done),
	.loaded_size      (ldr_int_size),
	.readonly_latched (ldr_int_readonly),
	.busy             (ldr_int_busy)
);

floppy_sd_writer wr_int (
	.clk             (clk_sys),
	.reset           (!pll_locked),
	.img_mounted     (img_mounted[2]),
	.commit_done     (wc_int_commit_done),
	.commit_addr     (wc_int_commit_addr),
	.commit_buf_wr   (wc_int_commit_buf_wr),
	.commit_buf_addr (wc_int_commit_buf_addr),
	.commit_buf_data (wc_int_commit_buf_data),
	.readonly        (ldr_int_readonly),
	.loader_busy     (ldr_int_busy),
	.size_blocks     (ldr_int_size[21:9]),
	.sd_lba          (wr_int_sd_lba),
	.sd_wr           (wr_int_sd_wr),
	.sd_ack          (sd_ack[2]),
	.sd_buff_addr    (sd_buff_addr[7:0]),
	.sd_buff_din     (wr_int_sd_buff_din),
	.busy            (wr_int_busy)
);

reg dsk_int_ss = 1'b0;
localparam [25:0] DSK_EMPTY_CY = 26'h3FFFFFF;
reg [25:0] dsk_int_empty_cy = DSK_EMPTY_CY;
reg        dsk_int_swap = 1'b0;
wire       dsk_int_empty = (dsk_int_empty_cy != DSK_EMPTY_CY);
assign     dsk_int_ins   = !dsk_int_empty && (dsk_int_ds || dsk_int_ss || dsk_int_mfm);

always @(posedge clk_sys) begin
	if (img_mounted[2] && img_size != 0) begin
		dsk_int_ds   <= 1'b0;
		dsk_int_ss   <= 1'b0;
		dsk_int_mfm  <= 1'b0;
		dsk_int_hd   <= 1'b0;
		dsk_int_swap <= dsk_int_ds || dsk_int_ss || dsk_int_mfm;
		if (dsk_int_ds || dsk_int_ss || dsk_int_mfm) dsk_int_empty_cy <= 26'd0;
	end else if (ldr_int_busy && dsk_int_swap) begin
		dsk_int_empty_cy <= 26'd0;
	end else if (dsk_int_empty_cy != DSK_EMPTY_CY) begin
		dsk_int_empty_cy <= dsk_int_empty_cy + 26'd1;
	end

	if (ldr_int_done) begin
		dsk_int_ds  <= (ldr_int_size == 64'd819200);
		dsk_int_ss  <= (ldr_int_size == 64'd409600);
		dsk_int_mfm <= (ldr_int_size == 64'd737280) || (ldr_int_size == 64'd1474560);
		dsk_int_hd  <= (ldr_int_size == 64'd1474560);
	end

	if (diskEject[0]) begin
		dsk_int_ds  <= 1'b0;
		dsk_int_ss  <= 1'b0;
		dsk_int_mfm <= 1'b0;
		dsk_int_hd  <= 1'b0;
	end
end

always @(posedge clk_sys) begin
	if (timeout != 0) begin
		timeout  <= timeout - 1;
		disk_act <= 1'b1;
	end else begin
		disk_act <= 1'b0;
	end
	if (|diskAct) timeout <= 500000;
end

// -------------------- ROM Download & SDRAM Mapping --------------------
reg [20:0] dio_a = 21'd0;
reg [15:0] dio_data = 16'd0;
reg        dio_write = 1'b0;

always @(posedge clk_sys) begin
	if (!pll_locked || sdram_bist_mode) begin
		dio_write  <= 1'b0;
		ioctl_wait <= 1'b0;
		old_cyc    <= 1'b0;
	end else begin
		if (ioctl_write) begin
			dio_data   <= {ioctl_data[7:0], ioctl_data[15:8]};
			dio_a      <= {3'b000, ioctl_addr[18:1]};
			ioctl_wait <= 1'b1;
		end

		old_cyc <= dioBusControl;
		if (~dioBusControl) dio_write <= ioctl_wait;
		if (old_cyc & ~dioBusControl & dio_write) ioctl_wait <= 1'b0;
	end
end

wire download_cycle = dio_download && dioBusControl;

// TODO (Phase 2): Adapt rtl/sdram.v for 8 MB (12-bit row, 8-bit col, 2-bit bank).
// Notice vramAccess is remapped below 8 MB (byte 0x700000 = word 0x380000) into
// the unused external-floppy region so all of RAM + ROM + Floppy + VRAM fit in 8 MB.
wire [21:0] sdram_addr = download_cycle ? {1'b1, dio_a[20:0]} :
                         ~_romOE        ? {4'b1000, memoryAddr[18:1]} :
                         vramAccess     ? {7'b1110000, memoryAddr[15:1]} :
                                          {(dskReadAckInt || dskLoadWrEn), memoryAddr[21:1]};

wire [15:0] rom_data;
wire [15:0] sdram_din = download_cycle ? dio_data : dskLoadWrEn ? slot3_int_data : memoryDataOut;
wire  [1:0] sdram_ds  = download_cycle ? 2'b11    : dskLoadWrEn ? 2'b11          : {!_memoryUDS, !_memoryLDS};
wire        sdram_we  = download_cycle ? dio_write : dskLoadWrEn ? 1'b1          : !_ramWE;
wire        sdram_oe  = download_cycle ? 1'b0      : (!_ramOE || !_romOE || dskReadAckInt);
assign sdram_do = download_cycle ? 16'hFFFF  : dskReadAckInt ? extra_rom_data_demux :
                  ~_romOE        ? rom_data  : sdram_out;

sdram_bist sdram_bist (
	.clk       (clk_sys),
	.reset     (!pll_locked || !sdram_bist_mode),
	.slot_tick (memoryLatch),
	.sd_dout   (sdram_out),
	.sd_addr   (bist_addr),
	.sd_din    (bist_din),
	.sd_ds     (bist_ds),
	.sd_we     (bist_we),
	.sd_oe     (bist_oe),
	.active    (bist_active),
	.pass_ok   (bist_pass_ok),
	.err_flag  (bist_err_flag),
	.stage_out (bist_stage),
	.pass_cnt  (bist_pass_cnt)
);

wire [21:0] sdram_addr_selected = sdram_bist_mode ? bist_addr : sdram_addr;
wire [15:0] sdram_din_selected  = sdram_bist_mode ? bist_din : sdram_din;
wire [1:0]  sdram_ds_selected   = sdram_bist_mode ? bist_ds : sdram_ds;
wire        sdram_we_selected   = sdram_bist_mode ? bist_we : sdram_we;
wire        sdram_oe_selected   = sdram_bist_mode ? bist_oe : sdram_oe;

rom640_patch rom640_patch (
	.res640 (status_res640),
	.mirror (cpuAddr[19]),
	.addr   (memoryAddr[18:1]),
	.din    (sdram_out),
	.dout   (rom_data)
);

assign extra_rom_data_demux = memoryAddr[0] ? {sdram_out[7:0], sdram_out[7:0]} : {sdram_out[15:8], sdram_out[15:8]};

wire [12:0] sd_addr_full;
wire  [1:0] sd_ba;
assign DRAM_ADDR = sd_addr_full[11:0];
assign DRAM_BA_0 = sd_ba[0];
assign DRAM_BA_1 = sd_ba[1];
assign DRAM_CKE  = 1'b1;

sdram sdram (
	.init   (!pll_locked),
	.clk_64 (clk_mem),
	.clk_8  (clk8),
	.sd_clk (DRAM_CLK),
	.sd_data(DRAM_DQ),
	.sd_addr(sd_addr_full),
	.sd_dqm ({DRAM_UDQM, DRAM_LDQM}),
	.sd_cs  (DRAM_CS_N),
	.sd_ba  (sd_ba),
	.sd_we  (DRAM_WE_N),
	.sd_ras (DRAM_RAS_N),
	.sd_cas (DRAM_CAS_N),
	.din    (sdram_din_selected),
	.addr   ({2'b00, sdram_addr_selected}),
	.ds     (sdram_ds_selected),
	.we     (sdram_we_selected),
	.oe     (sdram_oe_selected),
	.dout   (sdram_out)
);

endmodule
