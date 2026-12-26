`timescale 1ns/1ps

module pram_nvr_tb;

reg clk = 1'b0;
always #5 clk = ~clk;

reg reset = 1'b1;
reg rom_loaded = 1'b0;
reg mac_reset = 1'b1;
reg img_mounted = 1'b0;
reg [63:0] img_size = 64'd512;
wire [31:0] sd_lba;
wire sd_pending;
wire sd_rd, sd_wr;
reg sd_ack = 1'b0;
reg [7:0] sd_buff_addr = 8'd0;
reg [15:0] sd_buff_dout = 16'd0;
wire [15:0] sd_buff_din;
reg sd_buff_wr = 1'b0;
reg osd_status = 1'b0;
reg save_req = 1'b0;
wire [7:0] ext_addr;
wire ext_we;
wire [7:0] ext_wdata;
reg ext_ready = 1'b1;
reg [7:0] ext_mem [0:255];
wire [7:0] ext_q = ext_mem[ext_addr];
reg pram_wr = 1'b0;
wire ready, restart;
reg [7:0] observed [0:255];
integer write_count = 0;
integer i;

always @(posedge clk) begin
	if (ext_we && ext_ready) begin
		observed[ext_addr] <= ext_wdata;
		ext_mem[ext_addr] <= ext_wdata;
		write_count <= write_count + 1;
	end
end

pram_nvr
#(
	.IMAGE_BASE_LBA (32'd3072)
)
dut (
	.clk          (clk),
	.reset        (reset),
	.rom_loaded   (rom_loaded),
	.mac_reset    (mac_reset),
	.img_mounted  (img_mounted),
	.img_size     (img_size),
	.sd_lba       (sd_lba),
	.sd_pending   (sd_pending),
	.sd_rd        (sd_rd),
	.sd_wr        (sd_wr),
	.sd_ack       (sd_ack),
	.sd_buff_addr (sd_buff_addr),
	.sd_buff_dout (sd_buff_dout),
	.sd_buff_din  (sd_buff_din),
	.sd_buff_wr   (sd_buff_wr),
	.osd_status   (osd_status),
	.save_req     (save_req),
	.ext_addr     (ext_addr),
	.ext_we       (ext_we),
	.ext_wdata    (ext_wdata),
	.ext_ready    (ext_ready),
	.ext_q        (ext_q),
	.pram_wr      (pram_wr),
	.ready        (ready),
	.restart      (restart)
);

initial begin
	repeat (3) @(negedge clk);
	reset = 1'b0;
	rom_loaded = 1'b1;
	img_mounted = 1'b1;
	@(negedge clk);
	img_mounted = 1'b0;

	wait (sd_rd);
	#1;
	if (!sd_pending || sd_lba != 32'd3072)
		begin $display("FAIL: PRAM mount request/LBA"); $finish; end

	@(negedge clk);
	sd_ack = 1'b1;
	sd_buff_wr = 1'b1;
	for (i = 0; i < 256; i = i + 1) begin
		sd_buff_addr = i[7:0];
		sd_buff_dout = {{i[6:0], 1'b1}, {i[6:0], 1'b0}};
		@(posedge clk); #1;
		@(negedge clk);
	end
	sd_buff_wr = 1'b0;
	sd_ack = 1'b0;

	wait (ready);
	#1;
	if (write_count != 256 || sd_pending)
		begin $display("FAIL: PRAM load completion (%0d bytes)", write_count); $finish; end

	for (i = 0; i < 256; i = i + 1)
		if (observed[i] != i[7:0])
			begin $display("FAIL: loaded PRAM byte %0d = %02X", i, observed[i]); $finish; end

	@(negedge clk);
	pram_wr = 1'b1;
	@(negedge clk);
	pram_wr = 1'b0;
	save_req = 1'b1;
	@(negedge clk);
	save_req = 1'b0;
	wait (sd_wr);
	if (!sd_pending)
		begin $display("FAIL: PRAM flush not marked pending"); $finish; end

	for (i = 0; i < 128; i = i + 1) begin
		sd_buff_addr = i[7:0];
		@(posedge clk); #1;
		if (sd_buff_din != {{i[6:0], 1'b1}, {i[6:0], 1'b0}})
			begin $display("FAIL: PRAM sector word %0d = %04X", i, sd_buff_din); $finish; end
		@(negedge clk);
	end
	sd_buff_addr = 8'h80;
	#1;
	if (sd_buff_din != 16'd0)
		begin $display("FAIL: PRAM sector padding"); $finish; end

	sd_ack = 1'b1;
	@(posedge clk); #1;
	sd_ack = 1'b0;
	@(posedge clk); #1;
	if (sd_pending || sd_wr)
		begin $display("FAIL: PRAM flush completion"); $finish; end

	$display("pram_nvr_tb: PASS");
	$finish;
end

initial begin
	#200000;
	$display("FAIL: test timed out");
	$finish;
end

endmodule
