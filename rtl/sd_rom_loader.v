module sd_rom_loader
#(
	parameter [31:0] ROM_BASE_LBA = 32'd2048
)
(
	input         clk,
	input         reset,
	input         sd_ready,
	input         sd_error,
	output reg    sd_rd,
	output reg [31:0] sd_lba,
	input         sd_sector_done,
	input [15:0]  sd_word_data,
	input         sd_word_valid,
	output reg    sd_word_ready,
	input         ioctl_wait,
	output reg    download_active,
	output reg    ioctl_write,
	output reg [24:0] ioctl_addr,
	output reg [15:0] ioctl_data,
	output reg    done,
	output reg    error
);

localparam [2:0] SECTOR_WAIT_CARD = 3'd0,
                 SECTOR_REQUEST  = 3'd1,
                 SECTOR_WAIT     = 3'd2,
                 SECTOR_DONE     = 3'd3,
                 SECTOR_FAILED   = 3'd4;
localparam [2:0] WORD_WAIT       = 3'd0,
                 WORD_WAIT_ACK   = 3'd1,
                 WORD_WAIT_CLEAR = 3'd2,
                 WORD_WAIT_DROP  = 3'd3;

reg [2:0] sector_state;
reg [2:0] word_state;
reg [9:0] sector_index;
reg [17:0] word_index;

always @(posedge clk) begin
	sd_rd <= 1'b0;

	if (reset) begin
		sector_state   <= SECTOR_WAIT_CARD;
		sector_index   <= 10'd0;
		sd_lba         <= ROM_BASE_LBA;
		download_active <= 1'b0;
		done           <= 1'b0;
		error          <= 1'b0;
	end else begin
		case (sector_state)
		SECTOR_WAIT_CARD: begin
			if (sd_error) begin
				error <= 1'b1;
				sector_state <= SECTOR_FAILED;
			end else if (sd_ready) begin
				download_active <= 1'b1;
				sector_index <= 10'd0;
				sector_state <= SECTOR_REQUEST;
			end
		end
		SECTOR_REQUEST: begin
			sd_lba <= ROM_BASE_LBA + {22'd0, sector_index};
			sd_rd <= 1'b1;
			sector_state <= SECTOR_WAIT;
		end
		SECTOR_WAIT: begin
			if (sd_error) begin
				error <= 1'b1;
				download_active <= 1'b0;
				sector_state <= SECTOR_FAILED;
			end else if (sd_sector_done) begin
				if (sector_index == 10'd1023) begin
					download_active <= 1'b0;
					done <= 1'b1;
					sector_state <= SECTOR_DONE;
				end else begin
					sector_index <= sector_index + 10'd1;
					sector_state <= SECTOR_REQUEST;
				end
			end
		end
		SECTOR_DONE: begin
			download_active <= 1'b0;
		end
		SECTOR_FAILED: begin
			download_active <= 1'b0;
		end
		default: begin
			error <= 1'b1;
			download_active <= 1'b0;
			sector_state <= SECTOR_FAILED;
		end
		endcase
	end
end

always @(posedge clk) begin
	ioctl_write <= 1'b0;
	sd_word_ready <= 1'b0;

	if (reset) begin
		word_state <= WORD_WAIT;
		word_index <= 18'd0;
		ioctl_addr <= 25'd0;
		ioctl_data <= 16'd0;
	end else if (sd_error || error) begin
		word_state <= WORD_WAIT;
	end else begin
		case (word_state)
		WORD_WAIT: if (sd_word_valid) begin
			ioctl_addr <= {6'd0, word_index, 1'b0};
			ioctl_data <= {sd_word_data[7:0], sd_word_data[15:8]};
			ioctl_write <= 1'b1;
			word_state <= WORD_WAIT_ACK;
		end
		WORD_WAIT_ACK: if (ioctl_wait) word_state <= WORD_WAIT_CLEAR;
		WORD_WAIT_CLEAR: if (!ioctl_wait) begin
			sd_word_ready <= 1'b1;
			word_index <= word_index + 18'd1;
			word_state <= WORD_WAIT_DROP;
		end
		WORD_WAIT_DROP: if (!sd_word_valid) word_state <= WORD_WAIT;
		default: word_state <= WORD_WAIT;
		endcase
	end
end

endmodule
