`include "snn_params.vh"
`timescale 1ns/1ps
// Four consecutive neuron results -> one 4-bit mask per flow/time step.
// Captures all four individual membrane traces only for the verification port.
module snn_spike_pack (
    input wire clk,rst,
    input wire [3:0] in_valid,
    input wire [15:0] in_neuron,
    input wire [23:0] in_frame,
    input wire [3:0] in_spikes,
    input wire [35:0] in_membrane,
    output reg [3:0] out_valid,
    output reg [7:0] out_group,
    output reg [23:0] out_frame,
    output reg [15:0] out_spikes,
    output reg [143:0] out_membrane
);
    genvar c;
    generate for(c=0;c<4;c=c+1) begin:g_time
        reg [3:0] mask;
        reg [35:0] states;
        wire [3:0] n=in_neuron[c*4+:4];
        always @(posedge clk) begin
            if(rst) begin
                out_valid[c]<=0;out_group[c*2+:2]<=0;out_frame[c*6+:6]<=0;
                out_spikes[c*4+:4]<=0;out_membrane[c*36+:36]<=0;mask<=0;states<=0;
            end else begin
                out_valid[c]<=in_valid[c] && n[1:0]==3;
                if(in_valid[c]) begin
                    mask[n[1:0]]<=in_spikes[c];
                    states[n[1:0]*9+:9]<=in_membrane[c*9+:9];
                    if(n[1:0]==3) begin
                        out_group[c*2+:2]<=n[3:2];out_frame[c*6+:6]<=in_frame[c*6+:6];
                        out_spikes[c*4+:4]<={in_spikes[c],mask[2:0]};
                        out_membrane[c*36+:36]<={in_membrane[c*9+:9],states[26:0]};
                    end
                end
            end
        end
    end endgenerate
endmodule
