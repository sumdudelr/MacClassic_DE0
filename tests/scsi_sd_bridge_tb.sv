`timescale 1ns/1ps

module scsi_sd_bridge_tb;

reg clk = 1'b0;
always #5 clk = ~clk;

reg reset = 1'b1;
reg sd_ready = 1'b1;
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
reg scsi_rd = 1'b0;
reg scsi_wr = 1'b0;
reg [31:0] scsi_lba = 32'd0;
wire scsi_ack;
wire read_complete;
wire busy;
reg [15:0] scsi_buff_din = 16'd0;
wire [7:0] scsi_buff_addr;
wire [15:0] scsi_buff_dout;
wire scsi_buff_wr;
wire error;

scsi_sd_bridge
#(
	.DISK_BASE_LBA (32'd100),
	.DISK_BLOCKS   (32'd4)
)
 dut (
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
	.scsi_rd                (scsi_rd),
	.scsi_wr                (scsi_wr),
	.scsi_lba               (scsi_lba),
	.scsi_ack               (scsi_ack),
	.read_complete          (read_complete),
	.scsi_buff_din          (scsi_buff_din),
	.scsi_buff_addr         (scsi_buff_addr),
	.scsi_buff_dout         (scsi_buff_dout),
	.scsi_buff_wr           (scsi_buff_wr),
	.busy                   (busy),
	.error                  (error)
);

always @(posedge clk)
	scsi_buff_din <= {8'hA5 ^ scsi_buff_addr, 8'h5A ^ scsi_buff_addr};

integer i;
initial begin
	repeat (3) @(negedge clk);
	reset = 1'b0;

	@(negedge clk);
	scsi_lba = 32'd2;
	scsi_rd = 1'b1;
	@(posedge clk); #1;
	if (!sd_rd || sd_lba != 32'd102)
		begin $display("FAIL: read request LBA translation"); $finish; end
	@(negedge clk);
	scsi_rd = 1'b0;

	for (i = 0; i < 256; i = i + 1) begin
		sd_word_data = {8'h10 + i[7:0], 8'h20 + i[7:0]};
		sd_word_valid = 1'b1;
		#1;
		if (!sd_word_ready || !scsi_buff_wr || scsi_buff_addr != i[7:0] ||
		    scsi_buff_dout != {8'h20 + i[7:0], 8'h10 + i[7:0]})
			begin $display("FAIL: read word buffer at %0d", i); $finish; end
		@(posedge clk); #1;
		@(negedge clk);
	end
	sd_word_valid = 1'b0;
	sd_sector_done = 1'b1;
	@(posedge clk); #1;
	if (!scsi_ack || !read_complete)
		begin $display("FAIL: read completion acknowledgement"); $finish; end
	@(negedge clk);
	sd_sector_done = 1'b0;
	@(posedge clk); #1;

	@(negedge clk);
	scsi_lba = 32'd3;
	scsi_wr = 1'b1;
	wait (sd_wr);
	#1;
	if (sd_lba != 32'd103)
		begin $display("FAIL: write request LBA translation"); $finish; end

	sd_write_word_ready = 1'b1;
	for (i = 0; i < 256; i = i + 1) begin
		@(negedge clk); #1;
		if (!sd_write_word_valid ||
		    sd_write_word_data != {8'h5A ^ i[7:0], 8'hA5 ^ i[7:0]})
			begin $display("FAIL: write word buffer at %0d", i); $finish; end
		@(posedge clk);
	end
	@(negedge clk);
	sd_write_word_ready = 1'b0;
	sd_sector_done = 1'b1;
	@(posedge clk); #1;
	if (!scsi_ack)
		begin $display("FAIL: write completion acknowledgement"); $finish; end
	@(negedge clk);
	sd_sector_done = 1'b0;
	scsi_wr = 1'b0;
	@(posedge clk); #1;

	@(negedge clk);
	scsi_lba = 32'd4;
	scsi_rd = 1'b1;
	@(posedge clk); #1;
	if (!error || sd_rd || scsi_ack)
		begin $display("FAIL: out-of-range LBA rejection"); $finish; end

	$display("scsi_sd_bridge_tb: PASS");
	$finish;
end

initial begin
	#200000;
	$display("FAIL: test timed out");
	$finish;
end

endmodule
