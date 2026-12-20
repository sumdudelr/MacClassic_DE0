module sd_spi
(
	input         clk,
	input         reset,
	output reg    sd_clk,
	output reg    sd_mosi,
	input         sd_miso,
	output reg    sd_cs_n,

	input         rd,
	input  [31:0] rd_lba,
	input         wr,
	input  [31:0] wr_lba,
	input  [15:0] write_word_data,
	input         write_word_valid,
	output        write_word_ready,
	output reg    ready,
	output reg    busy,
	output reg    error,
	output reg [3:0] error_code,
	output reg [15:0] word_data,
	output reg        word_valid,
	input             word_ready,
	output reg        sector_done
);

localparam [5:0] ST_POWER_START = 6'd0,
                 ST_POWER_WAIT  = 6'd1,
                 ST_CMD_START   = 6'd2,
                 ST_CMD_SEND    = 6'd3,
                 ST_CMD_WAIT    = 6'd4,
                 ST_RESP_START  = 6'd5,
                 ST_RESP_WAIT   = 6'd6,
                 ST_CMD_RESULT  = 6'd7,
                 ST_EXTRA_START = 6'd8,
                 ST_EXTRA_WAIT  = 6'd9,
                 ST_IDLE        = 6'd10,
                 ST_TOKEN_START = 6'd11,
                 ST_TOKEN_WAIT  = 6'd12,
                 ST_DATA_HI_START = 6'd13,
                 ST_DATA_HI_WAIT  = 6'd14,
                 ST_DATA_LO_START = 6'd15,
                 ST_DATA_LO_WAIT  = 6'd16,
                 ST_WORD_HOLD    = 6'd17,
                 ST_CRC1_START   = 6'd18,
                 ST_CRC1_WAIT    = 6'd19,
                 ST_CRC2_START   = 6'd20,
                 ST_CRC2_WAIT    = 6'd21,
                 ST_RELEASE_WAIT = 6'd22,
                 ST_FAILED       = 6'd23,
                 ST_CMD_GAP_WAIT = 6'd24,
                 ST_WRITE_TOKEN_START = 6'd25,
                 ST_WRITE_TOKEN_WAIT  = 6'd26,
                 ST_WRITE_WORD_WAIT   = 6'd27,
                 ST_WRITE_HI_START   = 6'd28,
                 ST_WRITE_HI_WAIT    = 6'd29,
                 ST_WRITE_LO_START   = 6'd30,
                 ST_WRITE_LO_WAIT    = 6'd31,
                 ST_WRITE_CRC1_START = 6'd32,
                 ST_WRITE_CRC1_WAIT  = 6'd33,
                 ST_WRITE_CRC2_START = 6'd34,
                 ST_WRITE_CRC2_WAIT  = 6'd35,
                 ST_WRITE_RESP_START = 6'd36,
                 ST_WRITE_RESP_WAIT  = 6'd37,
                 ST_WRITE_BUSY_START = 6'd38,
                 ST_WRITE_BUSY_WAIT  = 6'd39,
                 ST_WRITE_RELEASE_WAIT = 6'd40;

localparam [3:0] AFTER_CMD0  = 4'd0,
                 AFTER_CMD8  = 4'd1,
                 AFTER_CMD55 = 4'd2,
                 AFTER_ACMD41 = 4'd3,
                 AFTER_CMD58 = 4'd4,
                 AFTER_CMD16 = 4'd5,
                 AFTER_CMD17 = 4'd6,
                 AFTER_CMD1  = 4'd7,
                 AFTER_CMD24 = 4'd8;
localparam [31:0] INIT_VOLTAGE_WINDOW = 32'h00FF8000;

function [7:0] sd_crc7;
	input [39:0] frame;
	integer i;
	reg [6:0] crc;
	reg feedback;
	begin
		crc = 7'd0;
		for (i = 39; i >= 0; i = i - 1) begin
			feedback = frame[i] ^ crc[6];
			crc = {crc[5:0], 1'b0};
			if (feedback) crc = crc ^ 7'h09;
		end
		sd_crc7 = {crc, 1'b1};
	end
endfunction

reg [5:0] state;
reg [3:0] after_cmd;
reg [5:0] cmd_number;
reg [31:0] cmd_argument;
reg [7:0] cmd_crc;
reg [2:0] cmd_index;
reg [7:0] power_count;
reg [7:0] response_count;
reg [20:0] wait_count;
reg [11:0] init_attempts;
reg [7:0] r1;
reg [1:0] extra_count;
reg [31:0] extra_shift;
reg [7:0] high_byte;
reg [7:0] word_index;
reg [15:0] write_word_hold;
reg [7:0] byte_tx;
reg       byte_start;
reg       byte_busy;
reg       byte_done;
reg [7:0] byte_rx;
reg [7:0] tx_shift;
reg [7:0] rx_shift;
reg [2:0] bit_count;
reg [6:0] slow_divider;
reg       fast_clock;

wire spi_tick = fast_clock || (slow_divider == 7'd40);
assign write_word_ready = state == ST_WRITE_WORD_WAIT;

always @(posedge clk) begin
	if (reset || fast_clock) begin
		slow_divider <= 7'd0;
	end else if (slow_divider == 7'd40) begin
		slow_divider <= 7'd0;
	end else begin
		slow_divider <= slow_divider + 7'd1;
	end
end

always @(posedge clk) begin
	byte_done <= 1'b0;

	if (reset) begin
		sd_clk     <= 1'b0;
		sd_mosi    <= 1'b1;
		byte_busy  <= 1'b0;
		byte_rx    <= 8'd0;
		tx_shift   <= 8'd0;
		rx_shift   <= 8'd0;
		bit_count  <= 3'd0;
	end else if (byte_start && !byte_busy) begin
		byte_busy <= 1'b1;
		bit_count <= 3'd7;
		tx_shift  <= byte_tx;
		rx_shift  <= 8'd0;
		sd_mosi   <= byte_tx[7];
	end else if (byte_busy && spi_tick) begin
		if (!sd_clk) begin
			sd_clk   <= 1'b1;
			rx_shift <= {rx_shift[6:0], sd_miso};
		end else begin
			sd_clk <= 1'b0;
			if (bit_count == 3'd0) begin
				byte_busy <= 1'b0;
				byte_done <= 1'b1;
				byte_rx   <= rx_shift;
				sd_mosi   <= 1'b1;
			end else begin
				bit_count <= bit_count - 3'd1;
				tx_shift  <= {tx_shift[6:0], 1'b1};
				sd_mosi   <= tx_shift[6];
			end
		end
	end
end

always @(posedge clk) begin
	byte_start <= 1'b0;
	sector_done <= 1'b0;

	if (reset) begin
		state          <= ST_POWER_START;
		after_cmd      <= AFTER_CMD0;
		cmd_number     <= 6'd0;
		cmd_argument   <= 32'd0;
		cmd_crc        <= sd_crc7({8'h40, 32'd0});
		cmd_index      <= 3'd0;
		power_count    <= 8'd0;
		response_count <= 8'd0;
		wait_count     <= 21'd0;
		init_attempts  <= 12'd0;
		r1             <= 8'hFF;
		extra_count    <= 2'd0;
		extra_shift    <= 32'd0;
		high_byte      <= 8'd0;
		word_index     <= 8'd0;
		byte_tx        <= 8'hFF;
		ready          <= 1'b0;
		busy           <= 1'b0;
		error          <= 1'b0;
		error_code     <= 4'd0;
		word_data      <= 16'd0;
		word_valid     <= 1'b0;
		write_word_hold <= 16'd0;
		sd_cs_n        <= 1'b1;
		fast_clock     <= 1'b0;
	end else begin
		case (state)
		ST_POWER_START: begin
			sd_cs_n   <= 1'b1;
			byte_tx   <= 8'hFF;
			byte_start <= 1'b1;
			state     <= ST_POWER_WAIT;
		end

		ST_POWER_WAIT: if (byte_done) begin
			if (power_count == 8'd9) begin
				sd_cs_n      <= 1'b0;
				cmd_number   <= 6'd0;
				cmd_argument <= 32'd0;
				cmd_crc      <= sd_crc7({8'h40, 32'd0});
				after_cmd    <= AFTER_CMD0;
				state        <= ST_CMD_START;
			end else begin
				power_count <= power_count + 8'd1;
				state       <= ST_POWER_START;
			end
		end

		ST_CMD_START: begin
			sd_cs_n <= 1'b1;
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_CMD_GAP_WAIT;
		end
		ST_CMD_GAP_WAIT: if (byte_done) begin
			sd_cs_n <= 1'b0;
			cmd_index <= 3'd0;
			state <= ST_CMD_SEND;
		end

		ST_CMD_SEND: begin
			case (cmd_index)
			3'd0: byte_tx <= {2'b01, cmd_number};
			3'd1: byte_tx <= cmd_argument[31:24];
			3'd2: byte_tx <= cmd_argument[23:16];
			3'd3: byte_tx <= cmd_argument[15:8];
			3'd4: byte_tx <= cmd_argument[7:0];
			default: byte_tx <= cmd_crc;
			endcase
			byte_start <= 1'b1;
			state <= ST_CMD_WAIT;
		end

		ST_CMD_WAIT: if (byte_done) begin
			if (cmd_index == 3'd5) begin
				response_count <= 8'd0;
				state <= ST_RESP_START;
			end else begin
				cmd_index <= cmd_index + 3'd1;
				state <= ST_CMD_SEND;
			end
		end

		ST_RESP_START: begin
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_RESP_WAIT;
		end

		ST_RESP_WAIT: if (byte_done) begin
			if (!byte_rx[7]) begin
				r1 <= byte_rx;
				state <= ST_CMD_RESULT;
			end else if (response_count == 8'd15) begin
				error <= 1'b1;
				error_code <= 4'd1;
				ready <= 1'b0;
				busy <= 1'b0;
				sd_cs_n <= 1'b1;
				state <= ST_FAILED;
			end else begin
				response_count <= response_count + 8'd1;
				state <= ST_RESP_START;
			end
		end

		ST_CMD_RESULT: begin
			case (after_cmd)
			AFTER_CMD0: begin
				if (r1 != 8'h01) begin
					error <= 1'b1; error_code <= 4'd2;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end else begin
					cmd_number <= 6'd8; cmd_argument <= 32'h000001AA;
					cmd_crc <= sd_crc7({8'h48, 32'h000001AA}); after_cmd <= AFTER_CMD8;
					state <= ST_CMD_START;
				end
			end
			AFTER_CMD8: begin
				if (r1[2]) begin
					cmd_number <= 6'd55; cmd_argument <= 32'd0;
					cmd_crc <= sd_crc7({8'h77, 32'd0}); after_cmd <= AFTER_CMD55;
					state <= ST_CMD_START;
				end else if (r1 != 8'h01) begin
					error <= 1'b1; error_code <= 4'd3;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end else begin
					extra_count <= 2'd0; extra_shift <= 32'd0;
					state <= ST_EXTRA_START;
				end
			end
			AFTER_CMD55: begin
				if (r1[3]) begin
					error <= 1'b1; error_code <= 4'd12;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end else if (r1[2]) begin
					init_attempts <= 12'd0;
					cmd_number <= 6'd1; cmd_argument <= INIT_VOLTAGE_WINDOW;
					cmd_crc <= sd_crc7({8'h41, INIT_VOLTAGE_WINDOW});
					after_cmd <= AFTER_CMD1;
					state <= ST_CMD_START;
				end else if (r1 != 8'd0 && r1 != 8'h01) begin
					error <= 1'b1; error_code <= 4'd4;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end else begin
					cmd_number <= 6'd41; cmd_argument <= INIT_VOLTAGE_WINDOW;
					cmd_crc <= sd_crc7({8'h69, INIT_VOLTAGE_WINDOW}); after_cmd <= AFTER_ACMD41;
					state <= ST_CMD_START;
				end
			end
			AFTER_ACMD41: begin
				if (r1 == 8'd0) begin
					cmd_number <= 6'd58; cmd_argument <= 32'd0;
					cmd_crc <= sd_crc7({8'h7A, 32'd0}); after_cmd <= AFTER_CMD58;
					state <= ST_CMD_START;
				end else if (r1 == 8'h01 && init_attempts != 12'hFFF) begin
					init_attempts <= init_attempts + 12'd1;
					cmd_number <= 6'd55; cmd_argument <= 32'd0;
					cmd_crc <= sd_crc7({8'h77, 32'd0}); after_cmd <= AFTER_CMD55;
					state <= ST_CMD_START;
				end else begin
					error <= 1'b1; error_code <= 4'd5;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end
			end
			AFTER_CMD58: begin
				if (r1 != 8'd0) begin
					error <= 1'b1; error_code <= 4'd6;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end else begin
					extra_count <= 2'd0; extra_shift <= 32'd0;
					state <= ST_EXTRA_START;
				end
			end
			AFTER_CMD16: begin
				if (r1 != 8'd0) begin
					error <= 1'b1; error_code <= 4'd8;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end else begin
					fast_clock <= 1'b1;
					ready <= 1'b1;
					state <= ST_IDLE;
				end
			end
			AFTER_CMD1: begin
				if (r1 == 8'd0) begin
					cmd_number <= 6'd16; cmd_argument <= 32'd512;
					cmd_crc <= sd_crc7({8'h50, 32'd512});
					after_cmd <= AFTER_CMD16;
					state <= ST_CMD_START;
				end else if (r1 == 8'h01 && init_attempts != 12'hFFF) begin
					init_attempts <= init_attempts + 12'd1;
					cmd_number <= 6'd1; cmd_argument <= INIT_VOLTAGE_WINDOW;
					cmd_crc <= sd_crc7({8'h41, INIT_VOLTAGE_WINDOW});
					after_cmd <= AFTER_CMD1;
					state <= ST_CMD_START;
				end else begin
					error <= 1'b1;
					if (r1 == 8'h01) error_code <= 4'd14;
					else error_code <= 4'd13;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end
			end
			AFTER_CMD17: begin
				if (r1 != 8'd0) begin
					error <= 1'b1; ready <= 1'b0; busy <= 1'b0;
					error_code <= 4'd9;
					sd_cs_n <= 1'b1; state <= ST_FAILED;
				end else begin
					wait_count <= 21'd0;
					state <= ST_TOKEN_START;
				end
			end
			AFTER_CMD24: begin
				if (r1 != 8'd0) begin
					error <= 1'b1; ready <= 1'b0; busy <= 1'b0;
					error_code <= 4'd11;
					sd_cs_n <= 1'b1; state <= ST_FAILED;
				end else begin
					wait_count <= 21'd0;
					word_index <= 8'd0;
					state <= ST_WRITE_TOKEN_START;
				end
			end
			default: begin
				error <= 1'b1; error_code <= 4'd15;
				state <= ST_FAILED; sd_cs_n <= 1'b1;
			end
			endcase
		end

		ST_EXTRA_START: begin
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_EXTRA_WAIT;
		end

		ST_EXTRA_WAIT: if (byte_done) begin
			if (extra_count == 2'd3) begin
				if (after_cmd == AFTER_CMD8) begin
					if ({extra_shift[23:0], byte_rx} != 32'h000001AA) begin
						error <= 1'b1; error_code <= 4'd3;
						state <= ST_FAILED; sd_cs_n <= 1'b1;
					end else begin
						cmd_number <= 6'd55; cmd_argument <= 32'd0;
						cmd_crc <= sd_crc7({8'h77, 32'd0}); after_cmd <= AFTER_CMD55;
						state <= ST_CMD_START;
					end
				end else if (after_cmd == AFTER_CMD58) begin
					if (({extra_shift[23:0], byte_rx} & 32'h40000000) != 32'd0) begin
						error <= 1'b1; error_code <= 4'd7;
						state <= ST_FAILED; sd_cs_n <= 1'b1;
					end else begin
						cmd_number <= 6'd16; cmd_argument <= 32'd512;
						cmd_crc <= sd_crc7({8'h50, 32'd512}); after_cmd <= AFTER_CMD16;
						state <= ST_CMD_START;
					end
				end else begin
					error <= 1'b1; error_code <= 4'd15;
					state <= ST_FAILED; sd_cs_n <= 1'b1;
				end
			end else begin
				extra_shift <= {extra_shift[23:0], byte_rx};
				extra_count <= extra_count + 2'd1;
				state <= ST_EXTRA_START;
			end
		end

		ST_IDLE: begin
			if (wr && ready) begin
				sd_cs_n <= 1'b0;
				cmd_number <= 6'd24;
				cmd_argument <= wr_lba << 9;
				cmd_crc <= sd_crc7({8'h58, wr_lba << 9});
				after_cmd <= AFTER_CMD24;
				busy <= 1'b1;
				state <= ST_CMD_START;
			end else if (rd && ready) begin
				sd_cs_n <= 1'b0;
				cmd_number <= 6'd17;
				cmd_argument <= rd_lba << 9;
				cmd_crc <= sd_crc7({8'h51, rd_lba << 9});
				after_cmd <= AFTER_CMD17;
				busy <= 1'b1;
				word_index <= 8'd0;
				state <= ST_CMD_START;
			end
		end

		ST_TOKEN_START: begin
			byte_tx <= 8'hFF; byte_start <= 1'b1;
			state <= ST_TOKEN_WAIT;
		end

		ST_TOKEN_WAIT: if (byte_done) begin
			if (byte_rx == 8'hFE) begin
				word_index <= 8'd0;
				state <= ST_DATA_HI_START;
			end else if (byte_rx == 8'hFF && wait_count != 21'h1FFFFF) begin
				wait_count <= wait_count + 21'd1;
				state <= ST_TOKEN_START;
			end else begin
				error <= 1'b1; ready <= 1'b0; busy <= 1'b0;
				error_code <= 4'd10;
				sd_cs_n <= 1'b1; state <= ST_FAILED;
			end
		end

		ST_DATA_HI_START: begin
			byte_tx <= 8'hFF; byte_start <= 1'b1;
			state <= ST_DATA_HI_WAIT;
		end
		ST_DATA_HI_WAIT: if (byte_done) begin
			high_byte <= byte_rx;
			state <= ST_DATA_LO_START;
		end
		ST_DATA_LO_START: begin
			byte_tx <= 8'hFF; byte_start <= 1'b1;
			state <= ST_DATA_LO_WAIT;
		end
		ST_DATA_LO_WAIT: if (byte_done) begin
			word_data <= {high_byte, byte_rx};
			word_valid <= 1'b1;
			state <= ST_WORD_HOLD;
		end
		ST_WORD_HOLD: if (word_ready) begin
			word_valid <= 1'b0;
			if (word_index == 8'hFF) begin
				state <= ST_CRC1_START;
			end else begin
				word_index <= word_index + 8'd1;
				state <= ST_DATA_HI_START;
			end
		end
		ST_CRC1_START: begin
			byte_tx <= 8'hFF; byte_start <= 1'b1;
			state <= ST_CRC1_WAIT;
		end
		ST_CRC1_WAIT: if (byte_done) state <= ST_CRC2_START;
		ST_CRC2_START: begin
			byte_tx <= 8'hFF; byte_start <= 1'b1;
			state <= ST_CRC2_WAIT;
		end
		ST_CRC2_WAIT: if (byte_done) begin
			sd_cs_n <= 1'b1;
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_RELEASE_WAIT;
		end
		ST_RELEASE_WAIT: if (byte_done) begin
			state <= ST_IDLE;
			busy <= 1'b0;
			sector_done <= 1'b1;
		end

		ST_WRITE_TOKEN_START: begin
			byte_tx <= 8'hFE;
			byte_start <= 1'b1;
			state <= ST_WRITE_TOKEN_WAIT;
		end
		ST_WRITE_TOKEN_WAIT: if (byte_done) state <= ST_WRITE_WORD_WAIT;
		ST_WRITE_WORD_WAIT: if (write_word_valid) begin
			write_word_hold <= write_word_data;
			state <= ST_WRITE_HI_START;
		end
		ST_WRITE_HI_START: begin
			byte_tx <= write_word_hold[15:8];
			byte_start <= 1'b1;
			state <= ST_WRITE_HI_WAIT;
		end
		ST_WRITE_HI_WAIT: if (byte_done) state <= ST_WRITE_LO_START;
		ST_WRITE_LO_START: begin
			byte_tx <= write_word_hold[7:0];
			byte_start <= 1'b1;
			state <= ST_WRITE_LO_WAIT;
		end
		ST_WRITE_LO_WAIT: if (byte_done) begin
			if (word_index == 8'hFF) begin
				state <= ST_WRITE_CRC1_START;
			end else begin
				word_index <= word_index + 8'd1;
				state <= ST_WRITE_WORD_WAIT;
			end
		end
		ST_WRITE_CRC1_START: begin
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_WRITE_CRC1_WAIT;
		end
		ST_WRITE_CRC1_WAIT: if (byte_done) state <= ST_WRITE_CRC2_START;
		ST_WRITE_CRC2_START: begin
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_WRITE_CRC2_WAIT;
		end
		ST_WRITE_CRC2_WAIT: if (byte_done) begin
			wait_count <= 21'd0;
			state <= ST_WRITE_RESP_START;
		end
		ST_WRITE_RESP_START: begin
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_WRITE_RESP_WAIT;
		end
		ST_WRITE_RESP_WAIT: if (byte_done) begin
			if (byte_rx == 8'hFF && wait_count != 21'h1FFFFF) begin
				wait_count <= wait_count + 21'd1;
				state <= ST_WRITE_RESP_START;
			end else if (byte_rx[4:0] == 5'b00101) begin
				wait_count <= 21'd0;
				state <= ST_WRITE_BUSY_START;
			end else begin
				error <= 1'b1; ready <= 1'b0; busy <= 1'b0;
				error_code <= 4'd11;
				sd_cs_n <= 1'b1; state <= ST_FAILED;
			end
		end
		ST_WRITE_BUSY_START: begin
			byte_tx <= 8'hFF;
			byte_start <= 1'b1;
			state <= ST_WRITE_BUSY_WAIT;
		end
		ST_WRITE_BUSY_WAIT: if (byte_done) begin
			if (byte_rx == 8'hFF) begin
				sd_cs_n <= 1'b1;
				byte_tx <= 8'hFF;
				byte_start <= 1'b1;
				state <= ST_WRITE_RELEASE_WAIT;
			end else if (wait_count != 21'h1FFFFF) begin
				wait_count <= wait_count + 21'd1;
				state <= ST_WRITE_BUSY_START;
			end else begin
				error <= 1'b1; ready <= 1'b0; busy <= 1'b0;
				error_code <= 4'd11;
				sd_cs_n <= 1'b1; state <= ST_FAILED;
			end
		end
		ST_WRITE_RELEASE_WAIT: if (byte_done) begin
			state <= ST_IDLE;
			busy <= 1'b0;
			sector_done <= 1'b1;
		end

		ST_FAILED: begin
			sd_cs_n <= 1'b1;
			busy <= 1'b0;
			word_valid <= 1'b0;
		end

		default: begin
			error <= 1'b1; error_code <= 4'd15;
			ready <= 1'b0; busy <= 1'b0;
			sd_cs_n <= 1'b1; state <= ST_FAILED;
		end
		endcase
	end
end

endmodule
