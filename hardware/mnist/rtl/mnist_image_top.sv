`timescale 1ns/1ps
module mnist_image_top (
    input wire clk,rst_n,start,
    input wire [31:0] image_seed,
    input wire pixel_valid,
    output wire pixel_ready,
    input wire [7:0] pixel_data,
    output reg busy,done,
    output reg [3:0] pred_class,
    output reg [399:0] logits_sum,
    output reg [31:0] input_to_output_cycles,start_to_output_cycles,
    output reg [31:0] pixel_load_cycles,encoder_cycles,snn_active_cycles,rejected_cycles
);
    wire accepted_start=start && !busy;
    wire group_valid,group_ready,group_last;
    wire [2351:0] group_events;
    wire [1:0] group_steps;
    wire encoder_done,encoding_active;
    wire [31:0] encode_count,reject_count;
    mnist_poisson_encoder u_encoder(.clk(clk),.rst_n(rst_n),.start(accepted_start),.image_seed(image_seed),
        .pixel_valid(pixel_valid),.pixel_ready(pixel_ready),.pixel_data(pixel_data),
        .group_valid(group_valid),.group_ready(group_ready),.group_events(group_events),
        .group_steps(group_steps),.group_last(group_last),.done(encoder_done),
        .encode_cycles(encode_count),.rejected_cycles(reject_count),.encoding_active(encoding_active));
    wire core_busy,core_done;
    wire [3:0] core_class;
    wire [399:0] core_scores;
    wire [31:0] core_cycles;
    wire core_waiting;
    mnist_snn_top u_core(.clk(clk),.rst_n(rst_n),.start(accepted_start),
        .group_valid(group_valid),.group_ready(group_ready),.group_events(group_events),
        .group_steps(group_steps),.group_last(group_last),.busy(core_busy),.done(core_done),
        .pred_class(core_class),.logits_sum(core_scores),.cycle_count(core_cycles));
    assign core_waiting=group_ready;
    reg seen_pixel;
    reg [31:0] elapsed_from_start,elapsed_from_pixel,load_count,active_count;
    always @(posedge clk) begin
        if(!rst_n) begin
            busy<=0;done<=0;pred_class<=0;logits_sum<=0;seen_pixel<=0;
            input_to_output_cycles<=0;start_to_output_cycles<=0;pixel_load_cycles<=0;
            encoder_cycles<=0;snn_active_cycles<=0;rejected_cycles<=0;
            elapsed_from_start<=0;elapsed_from_pixel<=0;load_count<=0;active_count<=0;
        end else begin
            done<=0;
            if(accepted_start) begin
                busy<=1;seen_pixel<=0;elapsed_from_start<=0;elapsed_from_pixel<=0;
                load_count<=0;active_count<=0;
            end else if(busy) begin
                elapsed_from_start<=elapsed_from_start+1'b1;
                if(pixel_valid && pixel_ready && !seen_pixel) begin
                    seen_pixel<=1;elapsed_from_pixel<=0;load_count<=1;
                end else if(seen_pixel) begin
                    elapsed_from_pixel<=elapsed_from_pixel+1'b1;
                    if(pixel_ready) load_count<=load_count+1'b1;
                end
                if(core_busy && !core_waiting) active_count<=active_count+1'b1;
                if(core_done) begin
                    busy<=0;done<=1;pred_class<=core_class;logits_sum<=core_scores;
                    input_to_output_cycles<=elapsed_from_pixel+1'b1;
                    start_to_output_cycles<=elapsed_from_start+1'b1;
                    pixel_load_cycles<=load_count;encoder_cycles<=encode_count;
                    snn_active_cycles<=active_count;rejected_cycles<=reject_count;
                end
            end
        end
    end
endmodule
