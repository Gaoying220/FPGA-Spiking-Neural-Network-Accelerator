`include "snn_params.vh"
`timescale 1ns/1ps
// Two registered stages, original exact hard reset and integer shift leak.
module snn_lif_one (
    input wire clk,rst,in_valid,
    input wire [3:0] in_neuron,
    input wire [5:0] in_frame,
    input wire signed [12:0] current,
    input wire [8:0] membrane,threshold,
    output reg out_valid,
    output reg [3:0] out_neuron,
    output reg [5:0] out_frame,
    output reg spike,
    output reg [8:0] membrane_next
);
    reg valid1;
    reg signed [12:0] u1;
    reg [8:0] threshold1;
    reg [3:0] neuron1;
    reg [5:0] frame1;
    wire signed [12:0] th={4'd0,threshold1};
    wire fire=u1>=th;
    wire signed [12:0] leak=u1-(u1>>>3);
    always @(posedge clk) begin
        if(rst) begin
            valid1<=0;out_valid<=0;u1<=0;threshold1<=0;
            neuron1<=0;frame1<=0;out_neuron<=0;out_frame<=0;
            spike<=0;membrane_next<=0;
        end else begin
            valid1<=in_valid;out_valid<=valid1;
            if(in_valid) begin
                u1<=current+$signed({4'd0,membrane});
                threshold1<=threshold;neuron1<=in_neuron;frame1<=in_frame;
            end
            if(valid1) begin
                out_neuron<=neuron1;out_frame<=frame1;spike<=fire;
                membrane_next<=(fire || u1<0) ? 9'd0 : leak[8:0];
            end
        end
    end
endmodule
