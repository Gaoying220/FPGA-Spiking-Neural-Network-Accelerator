`include "snn_params.vh"
`timescale 1ns/1ps
module mnist_output (
    input wire clk,rst,in_valid,
    input wire [1:0] group_index,
    input wire [47:0] spikes,
    output wire out_valid,
    output wire [159:0] total
);
    reg [15:0] bias [0:9];
    reg [15:0] threshold [0:9];
    reg [159:0] membrane;
    wire [159:0] membrane_next;
    wire [159:0] threshold_flat;
    wire [119:0] contribution [0:2];
    initial begin
        $readmemh(`SNN_MEM_PATH("out_bias.mem"),bias);
        $readmemh(`SNN_MEM_PATH("out_threshold.mem"),threshold);
    end
    genvar stream,class_index;
    generate for(stream=0;stream<3;stream=stream+1) begin:g_lut
        (* rom_style="distributed" *) reg [119:0] lut [0:63];
        initial $readmemh($sformatf("%sout_p%0d_lut.mem",`SNN_MEM_DIR,stream),lut);
        assign contribution[stream]=lut[{group_index,spikes[stream*16+group_index*4+:4]}];
    end endgenerate
    reg current_valid;
    reg [159:0] current;
    generate for(class_index=0;class_index<10;class_index=class_index+1) begin:g_class
        wire signed [11:0] a=contribution[0][class_index*12+:12];
        wire signed [11:0] b=contribution[1][class_index*12+:12];
        wire signed [11:0] d=contribution[2][class_index*12+:12];
        reg signed [15:0] accumulator;
        wire signed [15:0] addition=$signed({{4{a[11]}},a})+$signed({{4{b[11]}},b})+$signed({{4{d[11]}},d});
        wire signed [15:0] next_sum=(group_index==0 ? $signed(bias[class_index]) : accumulator)+addition;
        always @(posedge clk) begin
            if(rst) begin accumulator<=0;current[class_index*16+:16]<=0;end
            else if(in_valid) begin
                accumulator<=next_sum;
                if(group_index==3) current[class_index*16+:16]<=next_sum;
            end
        end
        assign threshold_flat[class_index*16+:16]=threshold[class_index];
    end endgenerate
    always @(posedge clk) begin
        if(rst) begin current_valid<=0;membrane<=0;end
        else begin
            current_valid<=in_valid && group_index==3;
            if(out_valid) membrane<=membrane_next;
        end
    end
    mnist_output_lif u_lif(.clk(clk),.rst(rst),.in_valid(current_valid),.current(current),
        .membrane(membrane),.threshold(threshold_flat),.out_valid(out_valid),.total_out(total),.membrane_next(membrane_next));
endmodule
