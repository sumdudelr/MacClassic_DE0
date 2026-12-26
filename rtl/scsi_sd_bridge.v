module scsi_sd_bridge
#(
	parameter [31:0] DISK_BASE_LBA = 32'd4096,
	parameter [31:0] DISK_BLOCKS = 32'd1048576
)
(
	input         clk,
	input         reset,
	input         sd_ready,
	input         sd_error,
	input         sd_sector_done,
	input  [15:0] sd_word_data,
	input         sd_word_valid,
	output        sd_word_ready,
	output [31:0] sd_lba,
	output reg    sd_rd,
	output reg    sd_wr,
	output [15:0] sd_write_word_data,
	output        sd_write_word_valid,
	input         sd_write_word_ready,
	input         scsi_rd,
	input         scsi_wr,
	input  [31:0] scsi_lba,
	output        scsi_ack,
	output reg    read_complete,
	input  [15:0] scsi_buff_din,
	output reg [7:0] scsi_buff_addr,
	output reg [15:0] scsi_buff_dout,
	output reg    scsi_buff_wr,
	output        busy,
	output reg    error
);

localparam [3:0] ST_IDLE          = 4'd0,
                 ST_READ          = 4'd1,
                 ST_READ_DONE     = 4'd2,
                 ST_WRITE_ADDR    = 4'd3,
                 ST_WRITE_SAMPLE  = 4'd4,
                 ST_WRITE_START   = 4'd5,
                 ST_WRITE_STREAM  = 4'd6,
                 ST_WRITE_DONE    = 4'd7,
                 ST_ACK           = 4'd8,
                 ST_ERROR         = 4'd9;

reg [3:0] state;
reg [7:0] word_index;
reg [31:0] request_lba;
reg [15:0] sector_buffer [0:255];

assign sd_lba = DISK_BASE_LBA + request_lba;
assign sd_word_ready = (state == ST_READ);
assign sd_write_word_data = {sector_buffer[word_index][7:0], sector_buffer[word_index][15:8]};
assign sd_write_word_valid = (state == ST_WRITE_STREAM);
assign scsi_ack = (state == ST_ACK);
assign busy = (state != ST_IDLE && state != ST_ERROR);

always @(*) begin
	scsi_buff_addr = 8'd0;
	scsi_buff_dout = 16'd0;
	scsi_buff_wr = 1'b0;

	if (state == ST_READ && sd_word_valid) begin
		scsi_buff_addr = word_index;
		scsi_buff_dout = {sd_word_data[7:0], sd_word_data[15:8]};
		scsi_buff_wr = 1'b1;
	end else if (state == ST_WRITE_ADDR || state == ST_WRITE_SAMPLE) begin
		scsi_buff_addr = word_index;
	end
end

always @(posedge clk) begin
	sd_rd <= 1'b0;
	sd_wr <= 1'b0;

	if (reset) begin
		state       <= ST_IDLE;
		word_index  <= 8'd0;
		request_lba <= 32'd0;
		error       <= 1'b0;
		read_complete <= 1'b0;
	end else if (sd_error && state != ST_IDLE && state != ST_ACK) begin
		error <= 1'b1;
		state <= ST_ERROR;
	end else begin
		case (state)
			ST_IDLE: begin
				if (sd_ready && (scsi_rd || scsi_wr)) begin
					if (scsi_lba >= DISK_BLOCKS) begin
						error <= 1'b1;
						state <= ST_ERROR;
					end else begin
						request_lba <= scsi_lba;
						word_index <= 8'd0;
						if (scsi_wr)
							state <= ST_WRITE_ADDR;
						else begin
							sd_rd <= 1'b1;
							state <= ST_READ;
						end
					end
				end
			end

			ST_READ: begin
				if (sd_word_valid) begin
					if (word_index == 8'hFF)
						state <= ST_READ_DONE;
					else
						word_index <= word_index + 8'd1;
				end
			end

			ST_READ_DONE: begin
				if (sd_sector_done) begin
					read_complete <= 1'b1;
					state <= ST_ACK;
				end
			end

			ST_WRITE_ADDR: state <= ST_WRITE_SAMPLE;
			ST_WRITE_SAMPLE: begin
				sector_buffer[word_index] <= scsi_buff_din;
				if (word_index == 8'hFF)
					state <= ST_WRITE_START;
				else begin
					word_index <= word_index + 8'd1;
					state <= ST_WRITE_ADDR;
				end
			end

			ST_WRITE_START: begin
				word_index <= 8'd0;
				sd_wr <= 1'b1;
				state <= ST_WRITE_STREAM;
			end

			ST_WRITE_STREAM: begin
				if (sd_write_word_ready) begin
					if (word_index == 8'hFF)
						state <= ST_WRITE_DONE;
					else
						word_index <= word_index + 8'd1;
				end
			end

			ST_WRITE_DONE: begin
				if (sd_sector_done)
					state <= ST_ACK;
			end

			ST_ACK: begin
				if (!scsi_rd && !scsi_wr)
					state <= ST_IDLE;
			end

			ST_ERROR: begin
				error <= 1'b1;
			end

			default: begin
				error <= 1'b1;
				state <= ST_ERROR;
			end
		endcase
	end
end

endmodule
