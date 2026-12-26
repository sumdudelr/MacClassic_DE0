module pram_sd_bridge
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
	input  [31:0] media_lba,
	input         media_rd,
	input         media_wr,
	output        media_ack,
	input  [15:0] media_buff_din,
	output reg [7:0] media_buff_addr,
	output reg [15:0] media_buff_dout,
	output reg    media_buff_wr,
	output        busy
);

localparam [3:0] ST_IDLE         = 4'd0,
                 ST_READ         = 4'd1,
                 ST_READ_DONE    = 4'd2,
                 ST_WRITE_START  = 4'd3,
                 ST_WRITE_STREAM = 4'd4,
                 ST_WRITE_DONE   = 4'd5,
                 ST_FAILED       = 4'd6;

reg [3:0] state;
reg [7:0] word_index;

assign sd_lba = media_lba;
assign sd_word_ready = (state == ST_READ);
assign sd_write_word_data = {media_buff_din[7:0], media_buff_din[15:8]};
assign sd_write_word_valid = (state == ST_WRITE_STREAM);
assign media_ack = (state == ST_READ || state == ST_READ_DONE ||
                    state == ST_WRITE_STREAM || state == ST_WRITE_DONE);
assign busy = (state != ST_IDLE && state != ST_FAILED);

always @(*) begin
	media_buff_addr = 8'd0;
	media_buff_dout = 16'd0;
	media_buff_wr = 1'b0;

	if (state == ST_READ && sd_word_valid) begin
		media_buff_addr = word_index;
		media_buff_dout = {sd_word_data[7:0], sd_word_data[15:8]};
		media_buff_wr = 1'b1;
	end else if (state == ST_WRITE_START || state == ST_WRITE_STREAM) begin
		media_buff_addr = word_index;
	end
end

always @(posedge clk) begin
	sd_rd <= 1'b0;
	sd_wr <= 1'b0;

	if (reset) begin
		state      <= ST_IDLE;
		word_index <= 8'd0;
	end else if (sd_error && state != ST_IDLE) begin
		state <= ST_FAILED;
	end else begin
		case (state)
			ST_IDLE: begin
				if (sd_ready && media_rd && !media_wr) begin
					word_index <= 8'd0;
					sd_rd <= 1'b1;
					state <= ST_READ;
				end else if (sd_ready && media_wr && !media_rd) begin
					word_index <= 8'd0;
					state <= ST_WRITE_START;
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

			ST_READ_DONE:
				if (sd_sector_done)
					state <= ST_IDLE;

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

			ST_WRITE_DONE:
				if (sd_sector_done)
					state <= ST_IDLE;

			default:
				state <= ST_FAILED;
		endcase
	end
end

endmodule
