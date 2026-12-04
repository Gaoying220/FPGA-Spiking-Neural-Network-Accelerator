`include "snn_params.vh"
`timescale 1ns/1ps
module snn_input_dsp #(parameter integer FIRST_ROW=0) (
    input wire clk,rst,in_valid,
    input wire [63:0] weights,
    input wire [7:0] events,
    input wire [47:0] pcin,
    output wire [47:0] pcout,result
);
    wire [47:0] operand_a,operand_c;
    genvar k;
    generate for(k=0;k<4;k=k+1) begin:g_lane
        assign operand_a[k*12+:12]=events[k] ? {{4{weights[k*8+7]}},weights[k*8+:8]} : 12'd0;
        assign operand_c[k*12+:12]=events[k+4] ? {{4{weights[(k+4)*8+7]}},weights[(k+4)*8+:8]} : 12'd0;
    end endgenerate
    DSP48E1 #(
        .AREG(0),.ACASCREG(0),.BREG(0),.BCASCREG(0),.CREG(0),
        .DREG(0),.ADREG(0),.MREG(0),.PREG(1),
        .ALUMODEREG(0),.OPMODEREG(0),.INMODEREG(0),
        .CARRYINREG(0),.CARRYINSELREG(0),
        .USE_MULT("NONE"),.USE_SIMD("FOUR12"),.USE_DPORT("FALSE")
    ) u_dsp (
        .CLK(clk),.A(operand_a[47:18]),.B(operand_a[17:0]),.C(operand_c),.D(25'd0),
        .PCIN(pcin),.ACIN(30'd0),.BCIN(18'd0),
        .OPMODE(FIRST_ROW ? 7'b0001111 : 7'b0011111),
        .ALUMODE(4'd0),.INMODE(5'd0),.CARRYIN(1'b0),
        .CARRYINSEL(3'd0),.CARRYCASCIN(1'b0),.MULTSIGNIN(1'b0),
        .CEA1(1'b0),.CEA2(1'b0),.CEB1(1'b0),.CEB2(1'b0),.CEC(1'b0),
        .CEP(in_valid),.CEAD(1'b0),.CED(1'b0),.CEM(1'b0),
        .CEALUMODE(1'b0),.CECTRL(1'b0),.CEINMODE(1'b0),.CECARRYIN(1'b0),
        .RSTA(rst),.RSTB(rst),.RSTC(rst),.RSTD(rst),.RSTM(rst),.RSTP(rst),
        .RSTCTRL(rst),.RSTINMODE(rst),.RSTALUMODE(rst),.RSTALLCARRYIN(rst),
        .PCOUT(pcout),.P(result),.CARRYOUT(),.ACOUT(),.BCOUT(),
        .CARRYCASCOUT(),.MULTSIGNOUT(),.OVERFLOW(),.UNDERFLOW(),
        .PATTERNDETECT(),.PATTERNBDETECT()
    );
endmodule
