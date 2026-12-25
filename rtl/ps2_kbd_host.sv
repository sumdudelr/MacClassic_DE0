`timescale 1ns/100ps

module ps2_kbd_host
#(
	parameter FILTER_CYCLES = 8,
	parameter INHIBIT_CYCLES = 3250,
	parameter TIMEOUT_CYCLES = 325000
)
(
	input             clk,
	input             reset,
	input             capslock,
	inout             PS2_KBCLK,
	inout             PS2_KBDAT,
	output reg [10:0] ps2_key
);

localparam [2:0] TX_IDLE         = 3'd0;
localparam [2:0] TX_INHIBIT      = 3'd1;
localparam [2:0] TX_REQUEST      = 3'd2;
localparam [2:0] TX_WAIT_CLOCK   = 3'd3;
localparam [2:0] TX_BITS         = 3'd4;
localparam [2:0] TX_WAIT_ACK     = 3'd5;
localparam [2:0] TX_WAIT_RESPONSE = 3'd6;

reg       clock_drive_low, data_drive_low;
reg       clk_meta, clk_sync, clk_filtered, prev_clk;
reg       data_meta, data_sync, data_filtered;
reg [3:0] clk_filter_count, data_filter_count;
reg [3:0] bit_count;
reg [7:0] rx_shift, rx_byte;
reg       parity_xor, parity_ok, rx_byte_valid;
reg       extended_prefix, break_prefix;
reg [2:0] pause_remaining;
reg [2:0] tx_state;
reg [15:0] inhibit_count;
reg [18:0] timeout_count;
reg [3:0] tx_bit_index;
reg [7:0] tx_byte;
reg       tx_led_phase, capslock_snapshot;
reg       applied_capslock, applied_capslock_valid;

assign PS2_KBCLK = clock_drive_low ? 1'b0 : 1'bz;
assign PS2_KBDAT = data_drive_low ? 1'b0 : 1'bz;

wire clk_falling = prev_clk && !clk_filtered;
wire clk_rising = !prev_clk && clk_filtered;
wire [10:0] tx_frame;

assign tx_frame = {1'b1, ~^tx_byte, tx_byte, 1'b0};

always @(posedge clk) begin
	if (reset) begin
		clk_meta          <= 1'b1;
		clk_sync          <= 1'b1;
		clk_filtered      <= 1'b1;
		prev_clk          <= 1'b1;
		data_meta         <= 1'b1;
		data_sync         <= 1'b1;
		data_filtered     <= 1'b1;
		clk_filter_count  <= 4'd0;
		data_filter_count <= 4'd0;
	end else begin
		clk_meta  <= PS2_KBCLK;
		clk_sync  <= clk_meta;
		data_meta <= PS2_KBDAT;
		data_sync <= data_meta;
		prev_clk  <= clk_filtered;

		if (clk_sync == clk_filtered) begin
			clk_filter_count <= 4'd0;
		end else if (clk_filter_count == FILTER_CYCLES - 1) begin
			clk_filtered <= clk_sync;
			clk_filter_count <= 4'd0;
		end else begin
			clk_filter_count <= clk_filter_count + 1'b1;
		end

		if (data_sync == data_filtered) begin
			data_filter_count <= 4'd0;
		end else if (data_filter_count == FILTER_CYCLES - 1) begin
			data_filtered <= data_sync;
			data_filter_count <= 4'd0;
		end else begin
			data_filter_count <= data_filter_count + 1'b1;
		end
	end
end

always @(posedge clk) begin
	if (reset) begin
		bit_count     <= 4'd0;
		rx_shift      <= 8'd0;
		rx_byte       <= 8'd0;
		parity_xor    <= 1'b0;
		parity_ok     <= 1'b0;
		rx_byte_valid <= 1'b0;
	end else begin
		rx_byte_valid <= 1'b0;
		if (tx_state != TX_IDLE && tx_state != TX_WAIT_RESPONSE) begin
			bit_count  <= 4'd0;
			rx_shift   <= 8'd0;
			parity_xor <= 1'b0;
			parity_ok  <= 1'b0;
		end else if (clk_falling) begin
			case (bit_count)
				4'd0: begin
					if (!data_filtered) begin
						bit_count  <= 4'd1;
						parity_xor <= 1'b0;
						parity_ok  <= 1'b0;
					end
				end
				4'd1, 4'd2, 4'd3, 4'd4,
				4'd5, 4'd6, 4'd7, 4'd8: begin
					rx_shift   <= {data_filtered, rx_shift[7:1]};
					parity_xor <= parity_xor ^ data_filtered;
					bit_count  <= bit_count + 1'b1;
				end
				4'd9: begin
					parity_ok <= parity_xor ^ data_filtered;
					bit_count <= 4'd10;
				end
				4'd10: begin
					if (data_filtered && parity_ok) begin
						rx_byte       <= rx_shift;
						rx_byte_valid <= 1'b1;
					end
					bit_count <= 4'd0;
				end
				default: bit_count <= 4'd0;
			endcase
		end
	end
end

always @(posedge clk) begin
	if (reset) begin
		ps2_key         <= 11'd0;
		extended_prefix <= 1'b0;
		break_prefix    <= 1'b0;
		pause_remaining <= 3'd0;
	end else if (tx_state != TX_IDLE) begin
		extended_prefix <= 1'b0;
		break_prefix    <= 1'b0;
		pause_remaining <= 3'd0;
	end else if (rx_byte_valid) begin
		if (pause_remaining != 3'd0) begin
			pause_remaining <= pause_remaining - 1'b1;
		end else begin
			case (rx_byte)
				8'hE0: extended_prefix <= 1'b1;
				8'hF0: break_prefix <= 1'b1;
				8'hE1: begin
					extended_prefix <= 1'b0;
					break_prefix <= 1'b0;
					pause_remaining <= 3'd7;
				end
				default: begin
					ps2_key <= {
						~ps2_key[10],
						~break_prefix,
						extended_prefix,
						rx_byte
					};
					extended_prefix <= 1'b0;
					break_prefix <= 1'b0;
				end
			endcase
		end
	end
end

always @(posedge clk) begin
	if (reset) begin
		tx_state              <= TX_IDLE;
		clock_drive_low       <= 1'b0;
		data_drive_low        <= 1'b0;
		inhibit_count         <= 16'd0;
		timeout_count         <= 19'd0;
		tx_bit_index          <= 4'd0;
		tx_byte               <= 8'hED;
		tx_led_phase          <= 1'b0;
		capslock_snapshot     <= 1'b0;
		applied_capslock      <= 1'b0;
		applied_capslock_valid <= 1'b0;
	end else begin
		case (tx_state)
			TX_IDLE: begin
				clock_drive_low <= 1'b0;
				data_drive_low  <= 1'b0;
				if (!applied_capslock_valid || capslock != applied_capslock) begin
					capslock_snapshot <= capslock;
					tx_led_phase <= 1'b0;
					tx_byte <= 8'hED;
					inhibit_count <= 16'd0;
					tx_state <= TX_INHIBIT;
				end
			end

			TX_INHIBIT: begin
				clock_drive_low <= 1'b1;
				data_drive_low  <= 1'b0;
				if (inhibit_count == INHIBIT_CYCLES - 1) begin
					inhibit_count <= 16'd0;
					data_drive_low <= 1'b1;
					tx_state <= TX_REQUEST;
				end else begin
					inhibit_count <= inhibit_count + 1'b1;
				end
			end

			TX_REQUEST: begin
				clock_drive_low <= 1'b1;
				data_drive_low  <= 1'b1;
				if (inhibit_count == 16'd1) begin
					inhibit_count <= 16'd0;
					clock_drive_low <= 1'b0;
					timeout_count <= 19'd0;
					tx_state <= TX_WAIT_CLOCK;
				end else begin
					inhibit_count <= inhibit_count + 1'b1;
				end
			end

			TX_WAIT_CLOCK: begin
				clock_drive_low <= 1'b0;
				data_drive_low  <= 1'b1;
				if (clk_falling) begin
					tx_bit_index <= 4'd0;
					timeout_count <= 19'd0;
					tx_state <= TX_BITS;
				end else if (timeout_count == TIMEOUT_CYCLES - 1) begin
					timeout_count <= 19'd0;
					inhibit_count <= 16'd0;
					tx_state <= TX_INHIBIT;
				end else begin
					timeout_count <= timeout_count + 1'b1;
				end
			end

			TX_BITS: begin
				clock_drive_low <= 1'b0;
				if (clk_falling && tx_bit_index != 4'd0)
					data_drive_low <= ~tx_frame[tx_bit_index];

				if (clk_rising) begin
					if (tx_bit_index == 4'd10) begin
						data_drive_low <= 1'b0;
						timeout_count <= 19'd0;
						tx_state <= TX_WAIT_ACK;
					end else begin
						tx_bit_index <= tx_bit_index + 1'b1;
					end
				end
			end

			TX_WAIT_ACK: begin
				clock_drive_low <= 1'b0;
				data_drive_low  <= 1'b0;
				if (clk_rising) begin
					if (!data_filtered) begin
						timeout_count <= 19'd0;
						tx_state <= TX_WAIT_RESPONSE;
					end else begin
						inhibit_count <= 16'd0;
						tx_state <= TX_INHIBIT;
					end
				end else if (timeout_count == TIMEOUT_CYCLES - 1) begin
					timeout_count <= 19'd0;
					inhibit_count <= 16'd0;
					tx_state <= TX_INHIBIT;
				end else begin
					timeout_count <= timeout_count + 1'b1;
				end
			end

			TX_WAIT_RESPONSE: begin
				clock_drive_low <= 1'b0;
				data_drive_low  <= 1'b0;
				if (rx_byte_valid) begin
					timeout_count <= 19'd0;
					if (rx_byte == 8'hFA) begin
						if (!tx_led_phase) begin
							tx_led_phase <= 1'b1;
							tx_byte <= {5'b00000, capslock_snapshot, 2'b00};
							inhibit_count <= 16'd0;
							tx_state <= TX_INHIBIT;
						end else begin
							applied_capslock <= capslock_snapshot;
							applied_capslock_valid <= 1'b1;
							tx_led_phase <= 1'b0;
							tx_state <= TX_IDLE;
						end
					end else if (rx_byte == 8'hFE) begin
						inhibit_count <= 16'd0;
						tx_state <= TX_INHIBIT;
					end
				end else if (timeout_count == TIMEOUT_CYCLES - 1) begin
					timeout_count <= 19'd0;
					inhibit_count <= 16'd0;
					tx_state <= TX_INHIBIT;
				end else begin
					timeout_count <= timeout_count + 1'b1;
				end
			end

			default: begin
				tx_state <= TX_IDLE;
				clock_drive_low <= 1'b0;
				data_drive_low <= 1'b0;
				inhibit_count <= 16'd0;
			end
		endcase
	end
end

endmodule
