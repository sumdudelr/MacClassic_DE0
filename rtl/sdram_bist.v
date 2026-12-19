// Temporary 8 MB SDRAM Built-In Self-Test (Periodic Test 1B).
// Exercises all 4M x 16-bit words (4 banks, 4096 rows, 256 cols) plus upper/lower
// byte-enable masking (ds = 2'b10 / 2'b01) on the clk8 memoryLatch slot cadence,
// inserting an idle AUTO REFRESH slot every 16th slot.
module sdram_bist (
	input             clk,         // clk_sys (32.5 MHz)
	input             reset,       // active-high synchronous reset
	input             slot_tick,   // memoryLatch (one clk_sys pulse per 8-clk_mem slot)
	input      [15:0] sd_dout,

	output reg [21:0] sd_addr,
	output reg [15:0] sd_din,
	output reg [1:0]  sd_ds,
	output reg        sd_we,
	output reg        sd_oe,

	output            active,
	output            pass_ok,
	output reg        err_flag,
	output reg [2:0]  stage_out,
	output reg [2:0]  pass_cnt
);

localparam [2:0]
	ST_INIT_WAIT  = 3'd0,
	ST_WRITE_FULL = 3'd1,
	ST_VERIFY_A   = 3'd2,
	ST_WRITE_HI   = 3'd3,
	ST_VERIFY_B   = 3'd4,
	ST_WRITE_LO   = 3'd5,
	ST_VERIFY_C   = 3'd6;

reg  [2:0] stage = ST_INIT_WAIT;
reg [11:0] wait_cnt = 12'd2500;
reg [21:0] addr = 22'd0;
reg  [3:0] ref_cnt = 4'd0;
reg  [7:0] pass_seed = 8'hA3;
reg        rd_pending = 1'b0;
reg [15:0] rd_expected = 16'd0;
reg        pass_done = 1'b0;

assign active  = !reset && (stage != ST_INIT_WAIT);
assign pass_ok = pass_done && !err_flag;

// Invertible address+seed mix covering all 22 address bits across both bytes
wire [7:0] hash_lo = addr[7:0]  ^ {addr[14:8], addr[15]} ^ {addr[21:16], addr[17:16]} ^ pass_seed;
wire [7:0] hash_hi = addr[15:8] ^ {addr[5:0],  addr[7:6]} ^ {addr[18:16], addr[21:17]} ^ {pass_seed[3:0], ~pass_seed[7:4]};

wire [15:0] pat_a = { hash_hi, hash_lo };
wire [15:0] pat_b = { ~hash_hi ^ 8'hA5, hash_lo ^ 8'h5A };

always @(posedge clk) begin
	if (reset) begin
		stage       <= ST_INIT_WAIT;
		wait_cnt    <= 12'd2500; // ~308 us (> 246 us sdram.v init)
		addr        <= 22'd0;
		ref_cnt     <= 4'd0;
		pass_seed   <= 8'hA3;
		rd_pending  <= 1'b0;
		rd_expected <= 16'd0;
		sd_addr     <= 22'd0;
		sd_din      <= 16'd0;
		sd_ds       <= 2'b00;
		sd_we       <= 1'b0;
		sd_oe       <= 1'b0;
		pass_done   <= 1'b0;
		err_flag    <= 1'b0;
		stage_out   <= 3'd0;
		pass_cnt    <= 3'd0;
	end else if (slot_tick) begin
		// Verify previous slot's read data
		if (rd_pending && (sd_dout != rd_expected)) begin
			err_flag <= 1'b1;
		end

		ref_cnt <= ref_cnt + 4'd1;

		if (stage == ST_INIT_WAIT) begin
			sd_we      <= 1'b0;
			sd_oe      <= 1'b0;
			rd_pending <= 1'b0;
			stage_out  <= 3'd0;
			if (wait_cnt != 12'd0)
				wait_cnt <= wait_cnt - 12'd1;
			else
				stage <= ST_WRITE_FULL;
		end else if (ref_cnt == 4'hF) begin
			// Leave an idle slot every 16 slots (~2 us) so sdram.v runs AUTO REFRESH
			sd_we      <= 1'b0;
			sd_oe      <= 1'b0;
			rd_pending <= 1'b0;
		end else begin
			sd_addr <= addr;

			case (stage)
				ST_WRITE_FULL: begin
					sd_we      <= 1'b1;
					sd_oe      <= 1'b0;
					sd_ds      <= 2'b11;
					sd_din     <= pat_a;
					rd_pending <= 1'b0;
					stage_out  <= 3'd1;
				end

				ST_VERIFY_A: begin
					sd_we       <= 1'b0;
					sd_oe       <= 1'b1;
					sd_ds       <= 2'b11;
					rd_pending  <= 1'b1;
					rd_expected <= pat_a;
					stage_out   <= 3'd2;
				end

				ST_WRITE_HI: begin
					// Upper byte only (ds=2'b10); poison lower byte to verify LDQM masking
					sd_we      <= 1'b1;
					sd_oe      <= 1'b0;
					sd_ds      <= 2'b10;
					sd_din     <= { pat_b[15:8], ~pat_a[7:0] };
					rd_pending <= 1'b0;
					stage_out  <= 3'd3;
				end

				ST_VERIFY_B: begin
					sd_we       <= 1'b0;
					sd_oe       <= 1'b1;
					sd_ds       <= 2'b11;
					rd_pending  <= 1'b1;
					rd_expected <= { pat_b[15:8], pat_a[7:0] };
					stage_out   <= 3'd4;
				end

				ST_WRITE_LO: begin
					// Lower byte only (ds=2'b01); poison upper byte to verify UDQM masking
					sd_we      <= 1'b1;
					sd_oe      <= 1'b0;
					sd_ds      <= 2'b01;
					sd_din     <= { ~pat_b[15:8], pat_b[7:0] };
					rd_pending <= 1'b0;
					stage_out  <= 3'd5;
				end

				ST_VERIFY_C: begin
					sd_we       <= 1'b0;
					sd_oe       <= 1'b1;
					sd_ds       <= 2'b11;
					rd_pending  <= 1'b1;
					rd_expected <= pat_b;
					stage_out   <= 3'd6;
				end

				default: begin
					sd_we      <= 1'b0;
					sd_oe      <= 1'b0;
					rd_pending <= 1'b0;
				end
			endcase

			if (addr == 22'h3F_FFFF) begin
				addr <= 22'd0;
				case (stage)
					ST_WRITE_FULL: stage <= ST_VERIFY_A;
					ST_VERIFY_A:   stage <= ST_WRITE_HI;
					ST_WRITE_HI:   stage <= ST_VERIFY_B;
					ST_VERIFY_B:   stage <= ST_WRITE_LO;
					ST_WRITE_LO:   stage <= ST_VERIFY_C;
					ST_VERIFY_C: begin
						stage     <= ST_WRITE_FULL;
						pass_seed <= pass_seed + 8'h37;
						pass_cnt  <= pass_cnt + 3'd1;
						pass_done <= 1'b1;
					end
					default: stage <= ST_WRITE_FULL;
				endcase
			end else begin
				addr <= addr + 22'd1;
			end
		end
	end
end

endmodule
