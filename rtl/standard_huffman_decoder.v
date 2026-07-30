`timescale 1ns/1ps

module standard_huffman_decoder (
    input  wire       clk,
    input  wire       reset,
    input  wire       start,
    input  wire       table_ac,

    input  wire       bit_in,
    input  wire       bit_valid,
    output wire       bit_ready,

    output reg  [7:0] symbol_out,
    output reg        symbol_valid,
    output reg        error,
    output reg        busy
);

    reg        active_table_ac;
    reg [15:0] code_value;
    reg [4:0]  code_length;

    reg [7:0] ac_values [0:161];

    wire [15:0] next_code;
    wire [4:0]  next_length;

    reg         code_match;
    reg [8:0]   symbol_index;

    assign bit_ready = busy;
    assign next_code = (code_value << 1) | bit_in;
    assign next_length = code_length + 1'b1;

    // Standard baseline JPEG luminance AC symbol order.
    initial begin
        ac_values[  0] = 8'h01; ac_values[  1] = 8'h02;
        ac_values[  2] = 8'h03;
        ac_values[  3] = 8'h00; ac_values[  4] = 8'h04; ac_values[  5] = 8'h11;
        ac_values[  6] = 8'h05; ac_values[  7] = 8'h12; ac_values[  8] = 8'h21;
        ac_values[  9] = 8'h31; ac_values[ 10] = 8'h41;
        ac_values[ 11] = 8'h06; ac_values[ 12] = 8'h13; ac_values[ 13] = 8'h51;
        ac_values[ 14] = 8'h61;
        ac_values[ 15] = 8'h07; ac_values[ 16] = 8'h22; ac_values[ 17] = 8'h71;
        ac_values[ 18] = 8'h14; ac_values[ 19] = 8'h32; ac_values[ 20] = 8'h81;
        ac_values[ 21] = 8'h91; ac_values[ 22] = 8'ha1;
        ac_values[ 23] = 8'h08; ac_values[ 24] = 8'h23; ac_values[ 25] = 8'h42;
        ac_values[ 26] = 8'hb1; ac_values[ 27] = 8'hc1;
        ac_values[ 28] = 8'h15; ac_values[ 29] = 8'h52; ac_values[ 30] = 8'hd1;
        ac_values[ 31] = 8'hf0;
        ac_values[ 32] = 8'h24; ac_values[ 33] = 8'h33; ac_values[ 34] = 8'h62;
        ac_values[ 35] = 8'h72;
        ac_values[ 36] = 8'h82;
        ac_values[ 37] = 8'h09; ac_values[ 38] = 8'h0a; ac_values[ 39] = 8'h16;
        ac_values[ 40] = 8'h17; ac_values[ 41] = 8'h18; ac_values[ 42] = 8'h19;
        ac_values[ 43] = 8'h1a; ac_values[ 44] = 8'h25; ac_values[ 45] = 8'h26;
        ac_values[ 46] = 8'h27; ac_values[ 47] = 8'h28; ac_values[ 48] = 8'h29;
        ac_values[ 49] = 8'h2a; ac_values[ 50] = 8'h34; ac_values[ 51] = 8'h35;
        ac_values[ 52] = 8'h36; ac_values[ 53] = 8'h37; ac_values[ 54] = 8'h38;
        ac_values[ 55] = 8'h39; ac_values[ 56] = 8'h3a; ac_values[ 57] = 8'h43;
        ac_values[ 58] = 8'h44; ac_values[ 59] = 8'h45; ac_values[ 60] = 8'h46;
        ac_values[ 61] = 8'h47; ac_values[ 62] = 8'h48; ac_values[ 63] = 8'h49;
        ac_values[ 64] = 8'h4a; ac_values[ 65] = 8'h53; ac_values[ 66] = 8'h54;
        ac_values[ 67] = 8'h55; ac_values[ 68] = 8'h56; ac_values[ 69] = 8'h57;
        ac_values[ 70] = 8'h58; ac_values[ 71] = 8'h59; ac_values[ 72] = 8'h5a;
        ac_values[ 73] = 8'h63; ac_values[ 74] = 8'h64; ac_values[ 75] = 8'h65;
        ac_values[ 76] = 8'h66; ac_values[ 77] = 8'h67; ac_values[ 78] = 8'h68;
        ac_values[ 79] = 8'h69; ac_values[ 80] = 8'h6a; ac_values[ 81] = 8'h73;
        ac_values[ 82] = 8'h74; ac_values[ 83] = 8'h75; ac_values[ 84] = 8'h76;
        ac_values[ 85] = 8'h77; ac_values[ 86] = 8'h78; ac_values[ 87] = 8'h79;
        ac_values[ 88] = 8'h7a; ac_values[ 89] = 8'h83; ac_values[ 90] = 8'h84;
        ac_values[ 91] = 8'h85; ac_values[ 92] = 8'h86; ac_values[ 93] = 8'h87;
        ac_values[ 94] = 8'h88; ac_values[ 95] = 8'h89; ac_values[ 96] = 8'h8a;
        ac_values[ 97] = 8'h92; ac_values[ 98] = 8'h93; ac_values[ 99] = 8'h94;
        ac_values[100] = 8'h95; ac_values[101] = 8'h96; ac_values[102] = 8'h97;
        ac_values[103] = 8'h98; ac_values[104] = 8'h99; ac_values[105] = 8'h9a;
        ac_values[106] = 8'ha2; ac_values[107] = 8'ha3; ac_values[108] = 8'ha4;
        ac_values[109] = 8'ha5; ac_values[110] = 8'ha6; ac_values[111] = 8'ha7;
        ac_values[112] = 8'ha8; ac_values[113] = 8'ha9; ac_values[114] = 8'haa;
        ac_values[115] = 8'hb2; ac_values[116] = 8'hb3; ac_values[117] = 8'hb4;
        ac_values[118] = 8'hb5; ac_values[119] = 8'hb6; ac_values[120] = 8'hb7;
        ac_values[121] = 8'hb8; ac_values[122] = 8'hb9; ac_values[123] = 8'hba;
        ac_values[124] = 8'hc2; ac_values[125] = 8'hc3; ac_values[126] = 8'hc4;
        ac_values[127] = 8'hc5; ac_values[128] = 8'hc6; ac_values[129] = 8'hc7;
        ac_values[130] = 8'hc8; ac_values[131] = 8'hc9; ac_values[132] = 8'hca;
        ac_values[133] = 8'hd2; ac_values[134] = 8'hd3; ac_values[135] = 8'hd4;
        ac_values[136] = 8'hd5; ac_values[137] = 8'hd6; ac_values[138] = 8'hd7;
        ac_values[139] = 8'hd8; ac_values[140] = 8'hd9; ac_values[141] = 8'hda;
        ac_values[142] = 8'he1; ac_values[143] = 8'he2; ac_values[144] = 8'he3;
        ac_values[145] = 8'he4; ac_values[146] = 8'he5; ac_values[147] = 8'he6;
        ac_values[148] = 8'he7; ac_values[149] = 8'he8; ac_values[150] = 8'he9;
        ac_values[151] = 8'hea; ac_values[152] = 8'hf1; ac_values[153] = 8'hf2;
        ac_values[154] = 8'hf3; ac_values[155] = 8'hf4; ac_values[156] = 8'hf5;
        ac_values[157] = 8'hf6; ac_values[158] = 8'hf7; ac_values[159] = 8'hf8;
        ac_values[160] = 8'hf9; ac_values[161] = 8'hfa;
    end

    function [15:0] minimum_code;
        input       ac_table;
        input [4:0] length;
        begin
            if (!ac_table) begin
                case (length)
                    2: minimum_code = 16'd0;
                    3: minimum_code = 16'd2;
                    4: minimum_code = 16'd14;
                    5: minimum_code = 16'd30;
                    6: minimum_code = 16'd62;
                    7: minimum_code = 16'd126;
                    8: minimum_code = 16'd254;
                    9: minimum_code = 16'd510;
                    default: minimum_code = 0;
                endcase
            end else begin
                case (length)
                     2: minimum_code = 16'd0;
                     3: minimum_code = 16'd4;
                     4: minimum_code = 16'd10;
                     5: minimum_code = 16'd26;
                     6: minimum_code = 16'd58;
                     7: minimum_code = 16'd120;
                     8: minimum_code = 16'd248;
                     9: minimum_code = 16'd502;
                    10: minimum_code = 16'd1014;
                    11: minimum_code = 16'd2038;
                    12: minimum_code = 16'd4084;
                    15: minimum_code = 16'd32704;
                    16: minimum_code = 16'd65410;
                    default: minimum_code = 0;
                endcase
            end
        end
    endfunction

    function [15:0] maximum_code;
        input       ac_table;
        input [4:0] length;
        begin
            if (!ac_table) begin
                case (length)
                    2: maximum_code = 16'd0;
                    3: maximum_code = 16'd6;
                    4: maximum_code = 16'd14;
                    5: maximum_code = 16'd30;
                    6: maximum_code = 16'd62;
                    7: maximum_code = 16'd126;
                    8: maximum_code = 16'd254;
                    9: maximum_code = 16'd510;
                    default: maximum_code = 0;
                endcase
            end else begin
                case (length)
                     2: maximum_code = 16'd1;
                     3: maximum_code = 16'd4;
                     4: maximum_code = 16'd12;
                     5: maximum_code = 16'd28;
                     6: maximum_code = 16'd59;
                     7: maximum_code = 16'd123;
                     8: maximum_code = 16'd250;
                     9: maximum_code = 16'd506;
                    10: maximum_code = 16'd1018;
                    11: maximum_code = 16'd2041;
                    12: maximum_code = 16'd4087;
                    15: maximum_code = 16'd32704;
                    16: maximum_code = 16'd65534;
                    default: maximum_code = 0;
                endcase
            end
        end
    endfunction

    function [8:0] value_pointer;
        input       ac_table;
        input [4:0] length;
        begin
            if (!ac_table) begin
                case (length)
                    2: value_pointer = 9'd0;
                    3: value_pointer = 9'd1;
                    4: value_pointer = 9'd6;
                    5: value_pointer = 9'd7;
                    6: value_pointer = 9'd8;
                    7: value_pointer = 9'd9;
                    8: value_pointer = 9'd10;
                    9: value_pointer = 9'd11;
                    default: value_pointer = 0;
                endcase
            end else begin
                case (length)
                     2: value_pointer = 9'd0;
                     3: value_pointer = 9'd2;
                     4: value_pointer = 9'd3;
                     5: value_pointer = 9'd6;
                     6: value_pointer = 9'd9;
                     7: value_pointer = 9'd11;
                     8: value_pointer = 9'd15;
                     9: value_pointer = 9'd18;
                    10: value_pointer = 9'd23;
                    11: value_pointer = 9'd28;
                    12: value_pointer = 9'd32;
                    15: value_pointer = 9'd36;
                    16: value_pointer = 9'd37;
                    default: value_pointer = 0;
                endcase
            end
        end
    endfunction

    function length_has_codes;
        input       ac_table;
        input [4:0] length;
        begin
            if (!ac_table)
                length_has_codes = (length >= 2) && (length <= 9);
            else
                length_has_codes = ((length >= 2) && (length <= 12))
                                || (length == 15) || (length == 16);
        end
    endfunction

    always @(*) begin
        code_match = 0;
        symbol_index = 0;

        if (length_has_codes(active_table_ac, next_length)
                && (next_code >= minimum_code(active_table_ac, next_length))
                && (next_code <= maximum_code(active_table_ac, next_length))) begin
            code_match = 1;
            symbol_index = value_pointer(active_table_ac, next_length)
                         + next_code
                         - minimum_code(active_table_ac, next_length);
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            active_table_ac <= 0;
            code_value <= 0;
            code_length <= 0;
            symbol_out <= 0;
            symbol_valid <= 0;
            error <= 0;
            busy <= 0;
        end else begin
            symbol_valid <= 0;
            error <= 0;

            if (start && !busy) begin
                active_table_ac <= table_ac;
                code_value <= 0;
                code_length <= 0;
                busy <= 1;
            end else if (busy && bit_valid) begin
                if (code_match) begin
                    if (active_table_ac)
                        symbol_out <= ac_values[symbol_index];
                    else
                        symbol_out <= symbol_index[7:0];

                    symbol_valid <= 1;
                    busy <= 0;
                end else if (next_length == 16) begin
                    error <= 1;
                    busy <= 0;
                end else begin
                    code_value <= next_code;
                    code_length <= next_length;
                end
            end
        end
    end

endmodule
