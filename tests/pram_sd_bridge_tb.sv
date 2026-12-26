`timescale 1ns/1ps

module pram_sd_bridge_tb;

reg clk = 1'b0;
always #5 clk = ~clk;

reg reset = 1'b1;
reg sd_ready = 1'b0;
reg sd_error = 1'b0;
reg sd_sector_done = 1'b0;
reg [15:0] sd_word_data = 16'd0;
reg sd_word_valid = 1'b0;
wire sd_word_ready;
wire [31:0] sd_lba;
wire sd_rd, sd_wr;
wire [15:0] sd_write_word_data;
wire sd_write_word_valid;
reg sd_write_word_ready = 1'b0;
reg media_rd = 1'b0;
reg media_wr = 1'b0;
wire media_ack;
reg [15:0] media_buff_din;
wire [7:0] media_buff_addr;
wire [15:0] media_buff_dout;
wire media_buff_wr;
wire busy;

reg [7:0] pram_bytes [0:255];
integer i;

always @(*) begin
	if (media_buff_addr[7])
		media_buff_din = 16'd0;
	else
		media_buff_din = {pram_bytes[{media_buff_addr[6:0], 1'b1}],
		                  pram_bytes[{media_buff_addr[6:0], 1'b0}]};
end

pram_sd_bridge dut (
	.clk                    (clk),
	.reset                  (reset),
	.sd_ready               (sd_ready),
	.sd_error               (sd_error),
	.sd_sector_done         (sd_sector_done),
	.sd_word_data           (sd_word_data),
	.sd_word_valid          (sd_word_valid),
	.sd_word_ready          (sd_word_ready),
	.sd_lba                 (sd_lba),
	.sd_rd                  (sd_rd),
	.sd_wr                  (sd_wr),
	.sd_write_word_data     (sd_write_word_data),
	.sd_write_word_valid    (sd_write_word_valid),
	.sd_write_word_ready    (sd_write_word_ready),
	.media_lba              (32'd3072),
	.media_rd               (media_rd),
	.media_wr               (media_wr),
	.media_ack              (media_ack),
	.media_buff_din         (media_buff_din),
	.media_buff_addr        (media_buff_addr),
	.media_buff_dout        (media_buff_dout),
	.media_buff_wr          (media_buff_wr),
	.busy                   (busy)
);

initial begin
	for (i = 0; i < 256; i = i + 1)
		pram_bytes[i] = i[7:0];

	repeat (3) @(negedge clk);
	reset = 1'b0;

	@(negedge clk);
	media_rd = 1'b1;
	@(posedge clk); #1;
	if (busy || sd_rd || media_ack)
		begin $display("FAIL: request started before SD ready"); $finish; end

	@(negedge clk);
	sd_ready = 1'b1;
	@(posedge clk); #1;
	if (!busy || !sd_rd || !media_ack || sd_lba != 32'd3072)
		begin $display("FAIL: PRAM read request/LBA"); $finish; end
	@(negedge clk);
	media_rd = 1'b0;

	for (i = 0; i < 256; i = i + 1) begin
		sd_word_data = {8'h80 + i[7:0], 8'h40 + i[7:0]};
		sd_word_valid = 1'b1;
		#1;
		if (!sd_word_ready || !media_ack || !media_buff_wr ||
		    media_buff_addr != i[7:0] ||
		    media_buff_dout != {8'h40 + i[7:0], 8'h80 + i[7:0]})
			begin $display("FAIL: read word buffer at %0d", i); $finish; end
		@(posedge clk); #1;
		sd_word_valid = 1'b0;
		@(negedge clk);
	end

	sd_sector_done = 1'b1;
	@(posedge clk); #1;
	if (busy || media_ack)
		begin $display("FAIL: read completion acknowledgement"); $finish; end
	@(negedge clk);
	sd_sector_done = 1'b0;

	media_wr = 1'b1;
	@(posedge clk); #1;
	if (!busy || sd_wr || media_ack)
		begin $display("FAIL: write request phase"); $finish; end
	@(negedge clk);
	media_wr = 1'b0;

	wait (sd_write_word_valid);
	#1;
	if (!sd_wr || !media_ack || sd_lba != 32'd3072)
		begin $display("FAIL: PRAM write request/LBA"); $finish; end

	for (i = 0; i < 256; i = i + 1) begin
		@(negedge clk); #1;
		if (!sd_write_word_valid ||
		    sd_write_word_data != ((i < 128) ?
		        {pram_bytes[i * 2], pram_bytes[i * 2 + 1]} : 16'd0))
			begin $display("FAIL: write word buffer at %0d", i); $finish; end
		sd_write_word_ready = 1'b1;
		@(posedge clk); #1;
		sd_write_word_ready = 1'b0;
	end

	@(negedge clk);
	sd_sector_done = 1'b1;
	@(posedge clk); #1;
	if (busy || media_ack)
		begin $display("FAIL: write completion acknowledgement"); $finish; end

	$display("pram_sd_bridge_tb: PASS");
	$finish;
end

initial begin
	#200000;
	$display("FAIL: test timed out");
	$finish;
end

endmodule
