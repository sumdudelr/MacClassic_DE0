`timescale 1ns/100ps

module ps2_kbd_host (
    input wire clk,
    input wire reset,
    input wire capslock,
    inout wire PS2_KBCLK,
    inout wire PS2_KBDAT,
    output reg [10:0] ps2_key
);

    localparam [1:0] LINK_IDLE = 2'd0;
    localparam [1:0] LINK_INHIBIT = 2'd1;
    localparam [1:0] LINK_SEND = 2'd2;
    localparam [1:0] LINK_RECEIVE = 2'd3;

    localparam [2:0] KBD_INIT = 3'd0;
    localparam [2:0] KBD_LED1 = 3'd1;
    localparam [2:0] KBD_LED2 = 3'd2;
    localparam [2:0] KBD_WAIT = 3'd3;

    reg [7:0] clock_samples;
    reg [7:0] data_samples;
    reg clock_filtered;
    reg clock_filtered_d;
    reg data_filtered;
    wire clock_falling = clock_filtered_d && !clock_filtered;

    reg [1:0] link_state;
    reg [10:0] shift_register;
    reg [3:0] shift_count;
    reg [23:0] timeout_count;
    reg [2:0] kbd_state;
    reg [2:0] next_kbd_state;
    reg command_request;
    reg next_command_request;
    reg [7:0] command_byte;
    reg [7:0] next_command_byte;
    reg capslock_applied;
    reg next_capslock_applied;
    reg capslock_snapshot;
    reg next_capslock_snapshot;
    reg extended_prefix;
    reg next_extended_prefix;
    reg break_prefix;
    reg next_break_prefix;
    reg [2:0] pause_remaining;
    reg [2:0] next_pause_remaining;

    wire shift_complete = (shift_count == 4'd0);
    wire timeout = (timeout_count == 24'hff_ffff);
    wire receive_strobe = (link_state == LINK_RECEIVE) && shift_complete;
    wire [7:0] receive_byte = shift_register[8:1];
    wire receive_valid = receive_strobe &&
                         (shift_register[10] == 1'b1) &&
                         (shift_register[9] == ~^receive_byte);
    wire command_parity = ~^command_byte;

    assign PS2_KBCLK = (link_state == LINK_INHIBIT) ? 1'b0 : 1'bz;
    assign PS2_KBDAT = ((link_state == LINK_INHIBIT) ||
                        ((link_state == LINK_SEND) && !shift_register[0])) ?
                       1'b0 : 1'bz;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            clock_samples <= 8'h00;
            data_samples <= 8'h00;
            clock_filtered <= 1'b0;
            clock_filtered_d <= 1'b0;
            data_filtered <= 1'b0;
        end else begin
            clock_filtered_d <= clock_filtered;
            clock_samples <= {clock_samples[6:0], PS2_KBCLK};
            data_samples <= {data_samples[6:0], PS2_KBDAT};

            if (clock_samples[7:2] == 6'b000000)
                clock_filtered <= 1'b0;
            else if (clock_samples[7:2] == 6'b111111)
                clock_filtered <= 1'b1;

            if (data_samples[7:2] == 6'b000000)
                data_filtered <= 1'b0;
            else if (data_samples[7:2] == 6'b111111)
                data_filtered <= 1'b1;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            link_state <= LINK_IDLE;
            shift_register <= 11'd0;
            shift_count <= 4'd10;
            timeout_count <= 24'd0;
        end else begin
            if (timeout && !command_request)
                link_state <= LINK_IDLE;
            else begin
                case (link_state)
                    LINK_IDLE: begin
                        if (command_request)
                            link_state <= LINK_INHIBIT;
                        else if (clock_falling)
                            link_state <= LINK_RECEIVE;
                    end

                    LINK_INHIBIT: begin
                        if (timeout_count[12])
                            link_state <= LINK_SEND;
                    end

                    LINK_SEND: begin
                        if (shift_complete)
                            link_state <= LINK_IDLE;
                    end

                    LINK_RECEIVE: begin
                        if (command_request)
                            link_state <= LINK_INHIBIT;
                        else if (shift_complete)
                            link_state <= LINK_IDLE;
                    end

                    default: link_state <= LINK_IDLE;
                endcase
            end

            if (link_state == LINK_IDLE)
                shift_count <= 4'd10;
            else if (link_state == LINK_INHIBIT)
                shift_count <= 4'd11;
            else if (clock_falling)
                shift_count <= shift_count - 1'b1;

            if (command_request)
                shift_register <= {1'b1, command_parity, command_byte, 1'b0};
            else if (clock_falling && link_state != LINK_INHIBIT)
                shift_register <= {data_filtered, shift_register[10:1]};

            if (clock_falling || command_request)
                timeout_count <= 24'd0;
            else
                timeout_count <= timeout_count + 1'b1;
        end
    end

    always @* begin
        next_kbd_state = kbd_state;
        next_command_request = 1'b0;
        next_command_byte = 8'hFF;
        next_capslock_applied = capslock_applied;
        next_capslock_snapshot = capslock_snapshot;
        next_extended_prefix = extended_prefix;
        next_break_prefix = break_prefix;
        next_pause_remaining = pause_remaining;

        if (timeout && (kbd_state == KBD_INIT ||
                        kbd_state == KBD_LED1 ||
                        kbd_state == KBD_LED2)) begin
            next_kbd_state = KBD_INIT;
            next_command_request = 1'b1;
            next_command_byte = 8'hFF;
        end else if (kbd_state == KBD_WAIT &&
                     !capslock_applied && capslock) begin
            next_kbd_state = KBD_LED1;
            next_command_request = 1'b1;
            next_command_byte = 8'hED;
            next_capslock_snapshot = capslock;
        end else if (kbd_state == KBD_WAIT &&
                     capslock_applied && capslock != capslock_snapshot) begin
            next_kbd_state = KBD_LED1;
            next_command_request = 1'b1;
            next_command_byte = 8'hED;
            next_capslock_snapshot = capslock;
        end else if (receive_valid) begin
            case (kbd_state)
                KBD_INIT: begin
                    if (receive_byte == 8'hAA) begin
                        next_kbd_state = KBD_LED1;
                        next_command_request = 1'b1;
                        next_command_byte = 8'hED;
                        next_capslock_snapshot = capslock;
                    end else if (receive_byte != 8'hFA) begin
                        next_kbd_state = KBD_INIT;
                        next_command_request = 1'b1;
                        next_command_byte = 8'hFF;
                    end
                end

                KBD_LED1: begin
                    if (receive_byte == 8'hFA) begin
                        next_kbd_state = KBD_LED2;
                        next_command_request = 1'b1;
                        next_command_byte = {5'b00000, capslock_snapshot, 2'b10};
                    end else begin
                        next_kbd_state = KBD_INIT;
                        next_command_request = 1'b1;
                        next_command_byte = 8'hFF;
                    end
                end

                KBD_LED2: begin
                    if (receive_byte == 8'hFA) begin
                        next_kbd_state = KBD_WAIT;
                        next_capslock_applied = 1'b1;
                    end else begin
                        next_kbd_state = KBD_INIT;
                        next_command_request = 1'b1;
                        next_command_byte = 8'hFF;
                    end
                end

                KBD_WAIT: begin
                    if (pause_remaining != 3'd0) begin
                        next_pause_remaining = pause_remaining - 1'b1;
                    end else begin
                        case (receive_byte)
                            8'hE0: next_extended_prefix = 1'b1;
                            8'hF0: next_break_prefix = 1'b1;
                            8'hE1: begin
                                next_extended_prefix = 1'b0;
                                next_break_prefix = 1'b0;
                                next_pause_remaining = 3'd7;
                            end
                            default: begin
                                next_extended_prefix = 1'b0;
                                next_break_prefix = 1'b0;
                                next_pause_remaining = 3'd0;
                            end
                        endcase
                    end
                end

                default: next_kbd_state = KBD_INIT;
            endcase
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            kbd_state <= KBD_INIT;
            command_request <= 1'b0;
            command_byte <= 8'h00;
            capslock_applied <= 1'b0;
            capslock_snapshot <= 1'b0;
            extended_prefix <= 1'b0;
            break_prefix <= 1'b0;
            pause_remaining <= 3'd0;
            ps2_key <= 11'd0;
        end else begin
            kbd_state <= next_kbd_state;
            command_request <= next_command_request;
            command_byte <= next_command_byte;
            capslock_applied <= next_capslock_applied;
            capslock_snapshot <= next_capslock_snapshot;
            extended_prefix <= next_extended_prefix;
            break_prefix <= next_break_prefix;
            pause_remaining <= next_pause_remaining;

            if (receive_valid && kbd_state == KBD_WAIT &&
                pause_remaining == 3'd0) begin
                if (receive_byte != 8'hE0 &&
                    receive_byte != 8'hF0 &&
                    receive_byte != 8'hE1) begin
                    ps2_key <= {
                        ~ps2_key[10],
                        ~break_prefix,
                        extended_prefix,
                        receive_byte
                    };
                end
            end
        end
    end

endmodule
