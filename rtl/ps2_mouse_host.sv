`timescale 1ns/100ps

module ps2_mouse_host (
    input wire clk,
    input wire reset,
    inout wire PS2_MSCLK,
    inout wire PS2_MSDAT,
    output reg [24:0] ps2_mouse
);

    localparam [1:0] LINK_IDLE = 2'd0;
    localparam [1:0] LINK_INHIBIT = 2'd1;
    localparam [1:0] LINK_SEND = 2'd2;
    localparam [1:0] LINK_RECEIVE = 2'd3;

    localparam [2:0] MOUSE_INIT = 3'd0;
    localparam [2:0] MOUSE_ID = 3'd1;
    localparam [2:0] MOUSE_SETUP = 3'd2;
    localparam [2:0] MOUSE_BYTE0 = 3'd3;
    localparam [2:0] MOUSE_BYTE1 = 3'd4;
    localparam [2:0] MOUSE_BYTE2 = 3'd5;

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
    reg [2:0] mouse_state;
    reg [2:0] next_mouse_state;
    reg command_request;
    reg next_command_request;
    reg [7:0] command_byte;
    reg [7:0] next_command_byte;
    reg [7:0] packet_status;
    reg [7:0] packet_x;
    wire shift_complete = (shift_count == 4'd0);
    wire timeout = (timeout_count == 24'hff_ffff);
    wire receive_strobe = (link_state == LINK_RECEIVE) && shift_complete;
    wire [7:0] receive_byte = shift_register[8:1];
    wire command_parity = ~^command_byte;

    assign PS2_MSCLK = (link_state == LINK_INHIBIT) ? 1'b0 : 1'bz;
    assign PS2_MSDAT = ((link_state == LINK_INHIBIT) ||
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
            clock_samples <= {clock_samples[6:0], PS2_MSCLK};
            data_samples <= {data_samples[6:0], PS2_MSDAT};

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
        next_mouse_state = mouse_state;
        next_command_request = 1'b0;
        next_command_byte = 8'hFF;

        if (timeout && (mouse_state == MOUSE_INIT ||
                        mouse_state == MOUSE_ID ||
                        mouse_state == MOUSE_SETUP)) begin
            next_mouse_state = MOUSE_INIT;
            next_command_request = 1'b1;
        end else if (receive_strobe) begin
            case (mouse_state)
                MOUSE_INIT: begin
                    if (receive_byte == 8'hAA)
                        next_mouse_state = MOUSE_ID;
                    else if (receive_byte != 8'hFA)
                        next_command_request = 1'b1;
                end

                MOUSE_ID: begin
                    next_command_request = 1'b1;
                    if (receive_byte == 8'h00) begin
                        next_command_byte = 8'hF4;
                        next_mouse_state = MOUSE_SETUP;
                    end else begin
                        next_mouse_state = MOUSE_INIT;
                    end
                end

                MOUSE_SETUP: begin
                    if (receive_byte == 8'hFA)
                        next_mouse_state = MOUSE_BYTE0;
                    else begin
                        next_command_request = 1'b1;
                        next_mouse_state = MOUSE_INIT;
                    end
                end

                MOUSE_BYTE0: begin
                    if (receive_byte[3])
                        next_mouse_state = MOUSE_BYTE1;
                end

                MOUSE_BYTE1: next_mouse_state = MOUSE_BYTE2;
                MOUSE_BYTE2: next_mouse_state = MOUSE_BYTE0;

                default: next_mouse_state = MOUSE_INIT;
            endcase
        end else if (timeout &&
                     (mouse_state == MOUSE_BYTE1 ||
                      mouse_state == MOUSE_BYTE2)) begin
            next_mouse_state = MOUSE_BYTE0;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            mouse_state <= MOUSE_INIT;
            command_request <= 1'b0;
            command_byte <= 8'h00;
            packet_status <= 8'h00;
            packet_x <= 8'h00;
            ps2_mouse <= 25'd0;
        end else begin
            mouse_state <= next_mouse_state;
            command_request <= next_command_request;
            command_byte <= next_command_byte;

            if (receive_strobe) begin
                case (mouse_state)
                    MOUSE_BYTE0: begin
                        if (receive_byte[3])
                            packet_status <= receive_byte;
                    end

                    MOUSE_BYTE1: packet_x <= receive_byte;

                    MOUSE_BYTE2: begin
                        ps2_mouse <= {
                            ~ps2_mouse[24],
                            receive_byte,
                            packet_x,
                            packet_status[7:3],
                            2'b00,
                            packet_status[0] | packet_status[1]
                        };
                    end

                    default: begin
                    end
                endcase
            end
        end
    end

endmodule
