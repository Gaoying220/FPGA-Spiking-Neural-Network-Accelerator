`timescale 1ns/1ps
module mnist_output_lif (
    input wire clk,rst,in_valid,
    input wire [159:0] current,membrane,threshold,
    output reg out_valid,
    output reg [159:0] total_out,membrane_next
);
    reg valid1;
    reg [159:0] u1,th1;
    genvar class_index;
    generate for(class_index=0;class_index<10;class_index=class_index+1) begin:g_class
        wire signed [15:0] total=u1[class_index*16+:16];
        wire signed [15:0] limit=th1[class_index*16+:16];
        always @(posedge clk) begin
            if(rst) begin
                u1[class_index*16+:16]<=0;th1[class_index*16+:16]<=0;
                total_out[class_index*16+:16]<=0;membrane_next[class_index*16+:16]<=0;
            end else begin
                if(in_valid) begin
                    u1[class_index*16+:16]<=$signed(current[class_index*16+:16])+$signed(membrane[class_index*16+:16]);
                    th1[class_index*16+:16]<=threshold[class_index*16+:16];
                end
                if(valid1) begin
                    total_out[class_index*16+:16]<=total;
                    membrane_next[class_index*16+:16]<=(total<0 || total>=limit) ? 16'd0 : total-(total>>>4);
                end
            end
        end
    end endgenerate
    always @(posedge clk) begin
        if(rst) begin valid1<=0;out_valid<=0;end
        else begin valid1<=in_valid;out_valid<=valid1;end
    end
endmodule
