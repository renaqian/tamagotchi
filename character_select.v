// character selection + game start / end control
/*

    three states:
    SELECT: character selection screen is shown
            flip SW6, SW7, or SW8 to choose character 
            once SW9 is flipped, 6-8 are locked (no function)

    PLAY: SW6-8 are ignored

    OVER: SW6-8 are ignored

    KEY0 resets, SW6-8 have functionality

*/

module character_select(
    input clk,
    input resetn,
    input [2:0] char_sw,
    input go,
    input dead,
    output reg [1:0] character,
    output reg [1:0] choice,
    output reg choice_valid,
    output select_mode,
    output reg game_on
);

    localparam [1:0] SELECT = 2'd0, PLAY = 2'd1, OVER = 2'd2;

    reg [1:0] state;

    reg [2:0] sw_sync1, sw_sync2;
    reg go_sync1, go_sync2, go_prev;

    wire go_rise = go_sync2 && !go_prev;

    // one-hot decoder
    always @* begin
        case (sw_sync2)
            3'b001: begin choice = 2'd0; choice_valid = 1'b1; end
            3'b010: begin choice = 2'd1; choice_valid = 1'b1; end
            3'b100: begin choice = 2'd2; choice_valid = 1'b1; end 
            default: begin choice = 2'd0; choice_valid = 1'b0; end
        endcase
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
        state <= SELECT;
        game_on <= 1'b0;
        character <= 2'd0;
        sw_sync1 <= 3'b000;
        sw_sync2 <= 3'b000;
        go_sync1 <= 1'b1;
        go_sync2 <= 1'b1;
        go_prev <= 1'b1;
        end else begin
            sw_sync1 <= char_sw;
            sw_sync2 <= sw_sync1;
            go_sync1 <= go;
            go_sync2 <= go_sync1;
            go_prev <= go_sync2;

            case (state)
                SELECT: begin 
                    game_on <= 1'b0;
                    if (go_rise && choice_valid) begin
                        character <= choice;
                        state <= PLAY;
                        game_on <= 1'b1;
                    end
                end

                PLAY: begin 
                    game_on <= 1'b1;
                    if (dead) 
                        state <= OVER;
                end

                OVER: begin 
                    game_on <= 1'b1;
                    if (!go_sync2) begin
                        state <= SELECT;
                        game_on <= 1'b0;
                    end
                end

                default: begin
                    state <= SELECT;
                    game_on <= 1'b0;
                end
            endcase
        end
    end

    assign select_mode = (state == SELECT);
    
endmodule