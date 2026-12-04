`timescale 1ns/1ps
module mnist_poisson_encoder #(parameter integer MODEL_STEPS=32) (
    input wire clk,rst_n,start,
    input wire [31:0] image_seed,
    input wire pixel_valid,
    output wire pixel_ready,
    input wire [7:0] pixel_data,
    output wire group_valid,
    input wire group_ready,
    output wire [2351:0] group_events,
    output wire [1:0] group_steps,
    output wire group_last,
    output reg done,
    output reg [31:0] encode_cycles,rejected_cycles,
    output wire encoding_active
);
    localparam IDLE=0,LOAD=1,WAIT_FREE=2,PRIME=3,ENCODE=4,WAIT_LAST=5;
    localparam integer GROUPS=(MODEL_STEPS+2)/3;
    reg [2:0] state;
    (* ram_style="block" *) reg [7:0] pixels [0:783];
    reg [7:0] pixel_q;
    reg [9:0] load_index,pixel_index;
    reg [5:0] group_index;
    reg write_bank,read_bank;
    reg [1:0] full;
    reg [783:0] bank0 [0:2];
    reg [783:0] bank1 [0:2];
    reg [1:0] bank_steps [0:1];
    reg [1:0] bank_last;
    reg [31:0] random_state [0:2];
    wire [31:0] random_next [0:2];
    wire [8:0] random_value [0:2];
    wire [2:0] accept_lane,spike_lane;
    wire [1:0] active_steps=(group_index==GROUPS-1) ? MODEL_STEPS-(GROUPS-1)*3 : 3;
    wire draw_accepted=&accept_lane;
    wire [9:0] read_address=(state==PRIME) ? 10'd0 :
        ((draw_accepted && pixel_index<783) ? pixel_index+1'b1 : pixel_index);
    assign pixel_ready=state==LOAD;
    assign group_valid=full[read_bank];
    assign group_events=read_bank ? {bank1[2],bank1[1],bank1[0]} : {bank0[2],bank0[1],bank0[0]};
    assign group_steps=bank_steps[read_bank];
    assign group_last=bank_last[read_bank];
    assign encoding_active=state==PRIME || state==ENCODE;
    function [31:0] next_random;
        input [31:0] value;
        reg [31:0] mixed;
        begin
            mixed=value^(value<<13);
            mixed=mixed^(mixed>>17);
            next_random=mixed^(mixed<<5);
        end
    endfunction
    genvar lane;
    generate for(lane=0;lane<3;lane=lane+1) begin:g_random
        assign random_next[lane]=next_random(random_state[lane]);
        assign random_value[lane]=random_next[lane][31:23];
        assign accept_lane[lane]=(lane>=active_steps) || random_value[lane]<510;
        assign spike_lane[lane]=(lane<active_steps) && random_value[lane] < {1'b0,pixel_q};
    end endgenerate
    always @(posedge clk) begin
        if(pixel_valid && pixel_ready) pixels[load_index]<=pixel_data;
        if(state==PRIME || state==ENCODE) pixel_q<=pixels[read_address];
    end
    integer lane_index;
    reg [31:0] seeded;
    always @(posedge clk) begin
        if(!rst_n) begin
            state<=IDLE;load_index<=0;pixel_index<=0;group_index<=0;
            write_bank<=0;read_bank<=0;full<=0;bank_last<=0;done<=0;
            bank_steps[0]<=0;bank_steps[1]<=0;encode_cycles<=0;rejected_cycles<=0;
            for(lane_index=0;lane_index<3;lane_index=lane_index+1) random_state[lane_index]<=lane_index+1;
        end else begin
            done<=0;
            if(encoding_active) encode_cycles<=encode_cycles+1'b1;
            if(group_valid && group_ready) begin
                full[read_bank]<=0;read_bank<=~read_bank;
                if(group_last) begin done<=1;state<=IDLE;end
            end
            case(state)
                IDLE: if(start) begin
                    state<=LOAD;load_index<=0;pixel_index<=0;group_index<=0;
                    write_bank<=0;read_bank<=0;full<=0;encode_cycles<=0;rejected_cycles<=0;
                    seeded=image_seed^32'h9e3779b9;random_state[0]<=seeded==0 ? 32'd1 : seeded;
                    seeded=image_seed^32'h243f6a88;random_state[1]<=seeded==0 ? 32'd2 : seeded;
                    seeded=image_seed^32'hb7e15162;random_state[2]<=seeded==0 ? 32'd3 : seeded;
                end
                LOAD: if(pixel_valid) begin
                    if(load_index==783) state<=WAIT_FREE;
                    else load_index<=load_index+1'b1;
                end
                WAIT_FREE: if(!full[write_bank]) begin pixel_index<=0;state<=PRIME;end
                PRIME: state<=ENCODE;
                ENCODE: begin
                    for(lane_index=0;lane_index<3;lane_index=lane_index+1) random_state[lane_index]<=random_next[lane_index];
                    if(draw_accepted) begin
                        for(lane_index=0;lane_index<3;lane_index=lane_index+1) begin
                            if(write_bank) bank1[lane_index]<={spike_lane[lane_index],bank1[lane_index][783:1]};
                            else bank0[lane_index]<={spike_lane[lane_index],bank0[lane_index][783:1]};
                        end
                        if(pixel_index==783) begin
                            full[write_bank]<=1;bank_steps[write_bank]<=active_steps;
                            bank_last[write_bank]<=group_index==GROUPS-1;
                            write_bank<=~write_bank;
                            if(group_index==GROUPS-1) state<=WAIT_LAST;
                            else begin group_index<=group_index+1'b1;state<=WAIT_FREE;end
                        end else pixel_index<=pixel_index+1'b1;
                    end else rejected_cycles<=rejected_cycles+1'b1;
                end
                WAIT_LAST: begin end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
