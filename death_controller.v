module death_controller (input wire clk, input wire resetn, input wire tick, input wire run, 
input wire [3:0] energy, input wire [3:0] fullness, input wire [3:0] happiness, input wire sleeping, output reg dead);

    reg [3:0] energy_count, fullness_count, happiness_count;

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            energy_count <= 4'd0;
            fullness_count <= 4'd0;
            happiness_count <= 4'd0;
            dead <= 1'b0;
        end else if (!dead && run) begin

            // if energy = 0, start incrememnting energy count every tick. if energy count = 4, dead
            if (energy != 4'd0 || sleeping)
                energy_count <= 4'd0;
            else if (tick) begin
                if (energy_count == 4'd4)
                    dead <= 1'b1;
                else
                    energy_count <= energy_count + 4'd1;
            end

            // if fullness = 0, start incrememnting fullness count every tick. if fullness count = 4, dead
            if (fullness != 4'd0)
                fullness_count <= 4'd0;
            else if (tick) begin
                if (fullness_count == 4'd4)
                    dead <= 1'b1;
                else
                    fullness_count <= fullness_count + 4'd1;
            end

            // if happiness = 0, start incrememnting happiness count every tick. if happiness count = 4, dead
            if (happiness != 4'd0)
                happiness_count <= 4'd0;
            else if (tick) begin
                if (happiness_count == 4'd4)
                    dead <= 1'b1;
                else
                    happiness_count <= happiness_count + 4'd1;
            end

        end
    end

endmodule