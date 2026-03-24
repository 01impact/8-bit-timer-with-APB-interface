`timescale 1ps/1ps
module counter (
    input          clk,
    input          rst_n,
    input          enable,		//reg_tcr[4]
    input          up_down,		//reg_tcr[5]
    input          load,		//reg_tcr[7]
    input          clk_ena,
    input  [7:0]   start_counter, 	//reg_tdr [7:0]
    output reg     overflow,
    output reg     underflow
);

    
// generate 1-cycle overflow/underflow.
// Register spec and ports preserved.
reg  [7:0] count;

// Combinational next state and wrap detection
wire [7:0] inc_val = count + 8'd1; //increase value
wire [7:0] dec_val = count - 8'd1; //decrease value
wire [7:0] next_cnt = up_down ? inc_val : dec_val;

wire will_overflow  =  (next_cnt == 8'h00) && (count == 8'hFF); // FF -> 00
wire will_underflow = (next_cnt == 8'hFF) && (count == 8'h00); // 00 -> FF

always @(posedge clk) begin
    if (!rst_n) begin
        count     <= 8'h00;
        overflow  <= 1'b0;
        underflow <= 1'b0;
    end else if (load) begin
        // LOAD has highest priority
        count     <= start_counter;
        overflow  <= 1'b0;
        underflow <= 1'b0;
    end else if (enable && clk_ena) begin
        count     <= next_cnt;
        overflow  <= will_overflow;
        underflow <= will_underflow;
    end else begin
        overflow  <= 1'b0;
        underflow <= 1'b0;
    end
end


endmodule

