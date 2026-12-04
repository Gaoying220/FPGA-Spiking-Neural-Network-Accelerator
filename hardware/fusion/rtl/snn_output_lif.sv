`include "snn_params.vh"
`timescale 1ns/1ps
// Five exact output neurons. Full pre-reset totals remain available for logits.
module snn_output_lif (
    input wire clk,rst,in_valid,
    input wire [79:0] current,
    input wire [79:0] membrane,
    input wire [79:0] threshold,
    output reg out_valid,
    output reg [79:0] total_out,
    output reg [79:0] membrane_next
);
    reg valid1;
    reg [79:0] u1,th1;
    genvar k;
    generate for(k=0;k<5;k=k+1) begin:g_class
        wire signed [15:0] u=u1[k*16+:16];
        wire signed [15:0] th=th1[k*16+:16];
        always @(posedge clk) begin
            if(rst) begin
                u1[k*16+:16]<=0;th1[k*16+:16]<=0;
                total_out[k*16+:16]<=0;membrane_next[k*16+:16]<=0;
            end else begin
                if(in_valid) begin
                    u1[k*16+:16] <= $signed(current[k*16+:16])+$signed(membrane[k*16+:16]);
                    th1[k*16+:16] <= threshold[k*16+:16];
                end
                if(valid1) begin
                    total_out[k*16+:16] <= u;
                    membrane_next[k*16+:16] <= (u<0 || u>=th) ? 16'd0 : u-(u>>>4);
                end
            end
        end
    end endgenerate
    always @(posedge clk) begin
        if(rst) begin valid1<=0;out_valid<=0;end
        else begin valid1<=in_valid;out_valid<=valid1;end
    end
endmodule
