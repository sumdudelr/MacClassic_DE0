`timescale 1ns/1ps

module ps2_kbd_host_tb;

reg clk = 1'b0;
always #5 clk = ~clk;

reg reset = 1'b1;
reg clock_drive_low = 1'b0;
reg data_drive_low = 1'b0;
reg capslock = 1'b0;
tri1 ps2_clk;
tri1 ps2_data;
wire [10:0] ps2_key;

assign ps2_clk = clock_drive_low ? 1'b0 : 1'bz;
assign ps2_data = data_drive_low ? 1'b0 : 1'bz;

ps2_kbd_host
#(
	.FILTER_CYCLES (2),
	.INHIBIT_CYCLES(8),
	.TIMEOUT_CYCLES(5000)
)
 dut (
	.clk       (clk),
	.reset     (reset),
	.capslock  (capslock),
	.PS2_KBCLK (ps2_clk),
	.PS2_KBDAT (ps2_data),
	.ps2_key   (ps2_key)
);

task pulse_host_clock;
	begin
		clock_drive_low = 1'b1;
		repeat (24) @(posedge clk);
		clock_drive_low = 1'b0;
		repeat (24) @(posedge clk);
	end
endtask

task send_bit;
	input bit_value;
	begin
		data_drive_low = !bit_value;
		repeat (12) @(posedge clk);
		clock_drive_low = 1'b1;
		repeat (12) @(posedge clk);
		clock_drive_low = 1'b0;
		repeat (12) @(posedge clk);
	end
endtask

task send_byte;
	input [7:0] value;
	input corrupt_parity;
	input corrupt_stop;
	reg parity_bit;
	integer i;
	begin
		parity_bit = ~^value;
		if (corrupt_parity) parity_bit = ~parity_bit;
		send_bit(1'b0);
		for (i = 0; i < 8; i = i + 1)
			send_bit(value[i]);
		send_bit(parity_bit);
		send_bit(corrupt_stop ? 1'b0 : 1'b1);
		data_drive_low = 1'b0;
		repeat (12) @(posedge clk);
	end
endtask

task receive_host_byte;
	output [7:0] value;
	reg [10:0] frame;
	integer bit_number;
	begin
		wait (ps2_clk === 1'b1 && ps2_data === 1'b0);
		repeat (8) @(posedge clk);
		for (bit_number = 0; bit_number < 11; bit_number = bit_number + 1) begin
			pulse_host_clock();
			frame[bit_number] = ps2_data;
		end
		if (frame[0] !== 1'b0 || frame[9] !== ~^frame[8:1] || frame[10] !== 1'b1) begin
			$display("FAIL: invalid host command frame %h", frame);
			$finish;
		end
		value = frame[8:1];
	end
endtask

task acknowledge_host_byte;
	begin
		data_drive_low = 1'b1;
		pulse_host_clock();
		data_drive_low = 1'b0;
		repeat (12) @(posedge clk);
		send_byte(8'hFA, 1'b0, 1'b0);
	end
endtask

task service_led_command;
	input [2:0] expected_mask;
	input resend_once;
	reg [7:0] command;
	begin
		receive_host_byte(command);
		if (command !== 8'hED) begin
			$display("FAIL: expected LED command, got %h", command);
			$finish;
		end
		if (resend_once) begin
			send_byte(8'hFE, 1'b0, 1'b0);
			receive_host_byte(command);
			if (command !== 8'hED) begin
				$display("FAIL: expected resent LED command, got %h", command);
				$finish;
			end
		end
		acknowledge_host_byte();

		receive_host_byte(command);
		if (command !== {5'b00000, expected_mask}) begin
			$display("FAIL: expected LED mask %h, got %h", {5'b00000, expected_mask}, command);
			$finish;
		end
		acknowledge_host_byte();
	end
endtask

task expect_event;
	input [10:0] expected;
	begin
		wait (ps2_key[10] == expected[10]);
		#1;
		if (ps2_key !== expected) begin
			$display("FAIL: expected event %h, got %h", expected, ps2_key);
			$finish;
		end
	end
endtask

integer toggle_before_error;
initial begin
	repeat (4) @(posedge clk);
	reset = 1'b0;
	repeat (8) @(posedge clk);

	service_led_command(3'b000, 1'b1);
	wait (dut.tx_state == 3'd0);

	send_byte(8'h1C, 1'b0, 1'b0);
	expect_event(11'b11000011100);

	send_byte(8'hF0, 1'b0, 1'b0);
	send_byte(8'h1C, 1'b0, 1'b0);
	expect_event(11'b00000011100);

	send_byte(8'hE0, 1'b0, 1'b0);
	send_byte(8'h75, 1'b0, 1'b0);
	expect_event(11'b11101110101);

	send_byte(8'hE0, 1'b0, 1'b0);
	send_byte(8'hF0, 1'b0, 1'b0);
	send_byte(8'h75, 1'b0, 1'b0);
	expect_event(11'b00101110101);

	toggle_before_error = ps2_key[10];
	send_byte(8'h32, 1'b1, 1'b0);
	send_byte(8'h32, 1'b0, 1'b1);
	repeat (12) @(posedge clk);
	if (ps2_key[10] !== toggle_before_error[0]) begin
		$display("FAIL: invalid frame generated a key event");
		$finish;
	end

	send_byte(8'hE1, 1'b0, 1'b0);
	send_byte(8'h14, 1'b0, 1'b0);
	send_byte(8'h77, 1'b0, 1'b0);
	send_byte(8'hE1, 1'b0, 1'b0);
	send_byte(8'hF0, 1'b0, 1'b0);
	send_byte(8'h14, 1'b0, 1'b0);
	send_byte(8'hF0, 1'b0, 1'b0);
	send_byte(8'h77, 1'b0, 1'b0);
	repeat (12) @(posedge clk);
	if (ps2_key[10] !== toggle_before_error[0]) begin
		$display("FAIL: Pause sequence generated a key event");
		$finish;
	end

	send_byte(8'h32, 1'b0, 1'b0);
	expect_event({~toggle_before_error[0], 1'b1, 1'b0, 8'h32});

	send_byte(8'h58, 1'b0, 1'b0);
	expect_event({toggle_before_error[0], 1'b1, 1'b0, 8'h58});
	capslock = 1'b1;
	service_led_command(3'b100, 1'b0);
	wait (dut.tx_state == 3'd0);

	capslock = 1'b0;
	service_led_command(3'b000, 1'b0);
	wait (dut.tx_state == 3'd0);

	$display("ps2_kbd_host_tb: PASS");
	$finish;
end

initial begin
	#500000;
	$display("FAIL: test timed out");
	$finish;
end

endmodule
