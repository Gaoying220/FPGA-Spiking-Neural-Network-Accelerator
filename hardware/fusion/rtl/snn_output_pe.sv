`include "snn_params.vh"
`timescale 1ns/1ps

// One logical output PE with four time contexts and five exact class states.
// Hidden groups stream in as soon as ready; no wait for the full 48-bit mask.
module snn_output_pe (
    input wire clk,rst,clear,
    input wire [3:0] hidden_valid,
    input wire [7:0] hidden_group,
    input wire [47:0] hidden_spikes,
    output wire [3:0] step_valid,
    output wire [319:0] step_total,
    output wire [319:0] trace_membrane
);
    wire reset=rst|clear;
    reg [15:0] bias [0:4];
    reg [15:0] threshold [0:4];
    reg [79:0] state_previous;
    wire [79:0] mem_next [0:3];
    wire [79:0] threshold_flat;
    initial begin
        $readmemh(`SNN_MEM_PATH("out_bias16.mem"),bias);
        $readmemh(`SNN_MEM_PATH("out_threshold16.mem"),threshold);
    end
    genvar c,k,p;
    generate for(k=0;k<5;k=k+1) begin:g_th
        assign threshold_flat[k*16+:16]=threshold[k];
    end
    for(c=0;c<4;c=c+1) begin:g_time
        wire [59:0] pe_contrib [0:2];
        for(p=0;p<3;p=p+1) begin:g_pe
            // 4-bit spike mask -> sum of the four corresponding weights.
            // 4 neuron groups x 16 masks; all five classes share an address.
            (* rom_style="distributed" *) reg [59:0] lut [0:63];
            initial $readmemh($sformatf("%sout_p%0d_lut.mem",`SNN_MEM_DIR,p),lut);
            assign pe_contrib[p]=lut[{hidden_group[c*2+:2],hidden_spikes[p*16+c*4+:4]}];
        end
        reg valid1;
        reg [1:0] group1;
        reg signed [15:0] contribution [0:4];
        reg signed [15:0] accumulator [0:4];
        reg [79:0] current;
        reg current_valid;
        integer j;
        always @(posedge clk) begin
            if(reset) begin
                valid1<=0;group1<=0;current_valid<=0;current<=0;
                for(j=0;j<5;j=j+1) accumulator[j]<=0;
            end else begin
                valid1<=hidden_valid[c];
                current_valid<=valid1 && group1==3;
                if(hidden_valid[c]) group1<=hidden_group[c*2+:2];
                if(valid1) for(j=0;j<5;j=j+1) begin
                    accumulator[j] <= (group1==0 ? $signed(bias[j]) : accumulator[j]) + contribution[j];
                    if(group1==3) current[j*16+:16]<=accumulator[j]+contribution[j];
                end
            end
        end
        for(k=0;k<5;k=k+1) begin:g_class
            wire signed [11:0] a=pe_contrib[0][k*12+:12];
            wire signed [11:0] b=pe_contrib[1][k*12+:12];
            wire signed [11:0] d=pe_contrib[2][k*12+:12];
            always @(posedge clk) begin
                if(reset) contribution[k]<=0;
                else if(hidden_valid[c]) contribution[k] <= {{4{a[11]}},a}+{{4{b[11]}},b}+{{4{d[11]}},d};
            end
        end
        wire [79:0] mem_in;
        if(c==0) assign mem_in=state_previous;
        else assign mem_in=mem_next[c-1];
        snn_output_lif u_lif(
            .clk(clk),.rst(reset),.in_valid(current_valid),.current(current),
            .membrane(mem_in),.threshold(threshold_flat),
            .out_valid(step_valid[c]),.total_out(step_total[c*80+:80]),
            .membrane_next(mem_next[c])
        );
        assign trace_membrane[c*80+:80]=mem_next[c];
    end endgenerate
    always @(posedge clk) begin
        if(reset) state_previous<=0;
        else if(step_valid[3]) state_previous<=mem_next[3];
    end
endmodule
