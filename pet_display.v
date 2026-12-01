// pet display (320x240, 9-bit colour)

/*

    pics are stored in on-chip ROMs (loaded from MIF files when board is programmed)
    scan counter (sx, sy) walks over every pixel position,
    one pixel per rising clock edge
    for each position the ROM outputs that pixel's colour
    the whole screen is rewritten every 320 * 240 = 76800 clock cycles (1.5ms at 50MHz)

    picture displayed depends on life stage and appearance (mood, sick, sleeping)

    pictures are oredered in the ROM:
        - 0: egg 
        - 1: dead 
        - 2-7: baby: happy, sad, mad, sleeping, sick, sick+sleeping 
        - 8-13: kid (same 6)
        - 14-19: adult (same 6)
        - 20-25: elder (same 6)

*/

module pet_display #(
    parameter W = 320,
    parameter H = 240
)

// added life stage, mood, sick, sleeping input
(
    input clk,
    input resetn,
    input [2:0] stage,
    input [1:0] mood,
    input sick,
    input sleeping,
    input select_mode,
    input [1:0] character,
    input [1:0 ] choice,
    input choice_valid,
    output reg [8:0] color,
    output reg [8:0] x,
    output reg [7:0] y,
    output write
);

    // life stages (same numbers as life_stage.v)
    localparam EGG   = 3'd0;
    localparam BABY  = 3'd1;
    localparam KID   = 3'd2;
    localparam ADULT = 3'd3;
    localparam ELDER = 3'd4;
    localparam DEAD  = 3'd5;

    // parameters for mood FSM / events
    localparam HAPPY    = 3'd0;
    localparam SAD      = 3'd1;
    localparam MAD      = 3'd2;
    localparam SLEEPING = 3'd3;
    localparam SICK     = 3'd4;
    localparam SICK_SLEEPING = 3'd5;

    localparam NUM_CHARS = 3;
    localparam PICS_PER_CHAR = 26;
    localparam NUM_PICS = NUM_CHARS * PICS_PER_CHAR;
    localparam IMG_SIZE = 4800;
    localparam PAL_SIZE = 32;
    localparam SEL_SIZE = 19200;

    localparam [7:0] SLOT_X0 = 8'd10;
    localparam [7:0] SLOT_X1 = 8'd60;
    localparam [7:0] SLOT_X2 = 8'd110;
    localparam [7:0] SLOT_Y = 8'd40;
    localparam [8:0] HIGHLIGHT_COLOR = 9'b111_111_000;
    
    reg [2:0] appearance;

    // changing images based on mood FSM. sick + sleeping -> sick -> sleeping -> mood
    always @* begin
        // sick and sleeping
        if (sick && sleeping)
            appearance = SICK_SLEEPING;
        // else sick
        else if (sick)
            appearance = SICK;
        // else sleeping
        else if (sleeping)
            appearance = SLEEPING;
        else begin
            // cases for mood
            case (mood)
                2'b00: appearance = HAPPY;
                2'b01: appearance = SAD;
                2'b10: appearance = MAD;
                default: appearance = HAPPY;
            endcase
        end
    end

    reg [4:0] picture;

    always @* begin
        case (stage)
            EGG: picture = 5'd0;
            BABY: picture = 5'd2 + appearance;
            KID: picture = 5'd8 + appearance;
            ADULT: picture = 5'd14 + appearance;
            ELDER: picture = 5'd20 + appearance;
            default: picture = 5'd1;
        endcase 
    end

    // 80x60 pixels per picture, 26 pictures
    // Quartus loads these ROMs from MIF files during compilation.

    wire [6:0] global_picture = character * 7'd26 + picture;

    (* ram_init_file = "MIF/pet_index.mif" *)
    reg [4:0] index_rom [0:NUM_PICS*IMG_SIZE-1];

    (* ram_init_file = "MIF/pet_palette.mif" *)
    reg [8:0] palette_rom [0:NUM_PICS*PAL_SIZE-1];

    (* ram_init_file = "MIF/start_160_9.mif" *)
    reg [8:0] select_rom [0:SEL_SIZE-1];

    (* ram_init_file = "MIF/game_over_160_9.mif" *)
    reg [8:0] game_over_rom [0:SEL_SIZE-1];

    reg [8:0] sx;
    reg [7:0] sy;
    reg [6:0] selected; // pic num for this frame
    reg frame_select;
    reg frame_over;
    reg over1, over2;
    reg [8:0] over_pixel1, over_pixel2;
    reg [1:0] frame_choice;
    reg frame_valid;

    always @(posedge clk) begin
        if (!resetn) begin
            sx <= 9'd0;
            sy <= 8'd0;
            selected <= 7'd0;
            frame_select <= 1'b1;
            frame_over <= 1'b0;
            frame_choice <= 2'd0;
            frame_valid <= 1'b0;

        end else if (sx == W - 1) begin
            sx <= 9'd0;
            if (sy == H - 1) begin
                sy <= 8'd0;
                if (select_mode && choice_valid)
                    selected <= choice * 7'd26 + 7'd14;
                else
                    selected <= global_picture;
                frame_select <= select_mode;
                frame_over <= (stage == DEAD);
                frame_choice <= choice;
                frame_valid <= choice_valid;
            end else
                sy <= sy + 1'b1;
        end else 
            sx <= sx + 1'b1;
    end

     // Dropping two low bits divides each coordinate by four.
    // Each source pixel becomes a 4x4 block on screen.
    wire [6:0] image_x;
    wire [5:0] image_y;
    wire [12:0] addr;

    assign image_x = sx[8:2];
    assign image_y = sy[7:2];

    // Address = image_y * 80 + image_x.
    // 80 = 64 + 16.
    assign addr = {1'b0, image_y, 6'b0} +
                  {3'b0, image_y, 4'b0} +
                  {6'b0, image_x};

    wire in_preview;
    wire [6:0] preview_x;
    wire [5:0] preview_y;
    wire [12:0] preview_addr;
    wire [12:0] pet_addr;
    wire [18:0] index_addr;

    assign in_preview = (sx >= 9'd80) && (sx < 9'd240) &&
                        (sy >= 8'd64) && (sy < 8'd184);

    // Divide screen coordinates by two, then subtract the window origin.
    assign preview_x = (sx >> 1) - 9'd40;
    assign preview_y = (sy >> 1) - 8'd32;

    assign preview_addr = {1'b0, preview_y, 6'b0} +
                        {3'b0, preview_y, 4'b0} +
                        {6'b0, preview_x};

    // Use local coordinates on menu screens and full-screen coordinates in play.
    // Outside the preview window, read address zero to keep ROM reads valid.
    assign pet_addr = (frame_select || frame_over) ?
                    (in_preview ? preview_addr : 13'd0) : addr;

    assign index_addr = selected * 19'd4800 + pet_addr;

    wire [7:0] sel_x = sx[8:1];
    wire [6:0] sel_y = sy[7:1];

    wire [14:0] sel_addr = {1'b0, sel_y, 7'b0} + {3'b0, sel_y, 5'b0} + {7'b0, sel_x};
    
    reg [4:0] colour_num;
    reg [8:0] sel_pixel1, sel_pixel2, pet_pixel;
    reg [6:0] pic1;
    reg mode1, mode2, overlay1, overlay2;
    reg [8:0] x1, x2;
    reg [7:0] y1, y2;
    reg valid1;
    reg valid2;
    reg valid3;

    always @(posedge clk) begin
        colour_num <= index_rom[index_addr];
        sel_pixel1 <= select_rom[sel_addr];
        over_pixel1 <= game_over_rom[sel_addr];
        over1 <= frame_over;
        pic1 <= selected;
        mode1 <= frame_select;

        // Show the pet on Start only when a valid style is selected.
        // Always show the gravestone inside the Game Over window.
        overlay1 <= in_preview && ((frame_select && frame_valid) || frame_over);
        x1 <= sx;
        y1 <= sy;
        valid1 <= resetn;
    end

    // show the pixel + coords
    always @(posedge clk) begin
        pet_pixel <= palette_rom[{pic1, colour_num}];
        sel_pixel2 <= sel_pixel1;
        over_pixel2 <= over_pixel1;
        over2 <= over1;
        mode2 <= mode1;
        overlay2 <= overlay1;
        x2 <= x1;
        y2 <= y1;
        valid2 <= resetn && valid1;
    end

    // Choose the screen after its pixels pass through the pipeline.
    always @(posedge clk) begin
        if (mode2) begin
            if (overlay2) begin
                color <= pet_pixel;
            end else begin
                color <= sel_pixel2;
            end
        end else if (over2) begin
            if (overlay2) begin
                color <= pet_pixel;
            end else begin
                color <= over_pixel2;
            end
        end else begin
            color <= pet_pixel;
        end

        x <= x2;
        y <= y2;
        valid3 <= resetn && valid2;
    end
    
    assign write = resetn && valid3;

    endmodule