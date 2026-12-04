`include "snn_params.vh"
`timescale 1ns/1ps
// Synchronous ROM: one independent port for each of two adjacent DSP rows.
// No reset on memory/data outputs, preserving true block RAM inference.
module snn_bram_pair #(parameter integer PE_ID=0,PAIR_ID=0) (
    input wire clk,ena,enb,
    input wire [8:0] addra,addrb,
    output reg [31:0] qa,qb
);
    (* rom_style="block" *) reg [31:0] rom [0:511];
    initial $readmemh($sformatf("%sh%0d_pair%0d.mem",`SNN_MEM_DIR,PE_ID,PAIR_ID),rom);
    always @(posedge clk) begin
        if(ena) qa<=rom[addra];
        if(enb) qb<=rom[addrb];
    end
endmodule
