`include "snn_params.vh"
`timescale 1ns/1ps
module mnist_tile_pe #(parameter integer PE_ID=0) (
    input wire clk,rst,issue_valid,
    input wire [3:0] issue_neuron,
    input wire [4:0] issue_tile,
    input wire [2375:0] event_masks,
    output wire tile_done,
    input wire [3:0] read_neuron,
    output wire [38:0] currents,
    output reg [2:0] final_valid,
    output reg [11:0] final_neuron,
    output reg [38:0] final_current
);
    localparam integer ROWS=5,COLS=3,DEPTH=12;
    reg [DEPTH-1:0] vp;
    reg [3:0] np [0:DEPTH-1];
    reg [4:0] tp [0:DEPTH-1];
    integer index;
    always @(posedge clk) begin
        if(rst) begin
            vp<=0;
            for(index=0;index<DEPTH;index=index+1) begin np[index]<=0;tp[index]<=0;end
        end else begin
            vp[0]<=issue_valid;
            if(issue_valid) begin np[0]<=issue_neuron;tp[0]<=issue_tile;end
            for(index=1;index<DEPTH;index=index+1) begin
                vp[index]<=vp[index-1];
                if(vp[index-1]) begin np[index]<=np[index-1];tp[index]<=tp[index-1];end
            end
        end
    end
    wire [63:0] row_weight [0:ROWS-1];
    genvar pair,row,column,lane;
    generate for(pair=0;pair<5;pair=pair+1) begin:g_rom
        (* rom_style="block" *) reg [31:0] rom [0:1023];
        initial $readmemh($sformatf("%sh%0d_pair%0d.mem",`SNN_MEM_DIR,PE_ID,pair),rom);
        wire valid_a;
        wire [3:0] neuron_a;
        wire [4:0] tile_a;
        if(pair==0) begin
            assign valid_a=issue_valid;assign neuron_a=issue_neuron;assign tile_a=issue_tile;
        end else begin
            assign valid_a=vp[pair-1];assign neuron_a=np[pair-1];assign tile_a=tp[pair-1];
        end
        reg [31:0] qa;
        always @(posedge clk) if(valid_a) qa<=rom[{tile_a,1'b0,neuron_a}];
        assign row_weight[pair][31:0]=qa;
        if(pair<4) begin:g_second
            reg [31:0] qb;
            always @(posedge clk) if(valid_a) qb<=rom[{tile_a,1'b1,neuron_a}];
            assign row_weight[pair][63:32]=qb;
        end else begin:g_padding
            assign row_weight[pair][63:32]=32'd0;
        end
    end endgenerate
    wire [47:0] partial_sum [0:2][0:ROWS];
    wire [47:0] row_result [0:2][0:ROWS];
    reg signed [12:0] sums [0:2][0:15];
    generate for(row=0;row<ROWS;row=row+1) begin:g_row
        wire row_valid;
        wire [4:0] row_tile;
        if(row==0) begin assign row_valid=issue_valid;assign row_tile=issue_tile;end
        else begin assign row_valid=vp[row-1];assign row_tile=tp[row-1];end
        reg [23:0] events0;
        wire [23:0] decoded;
        for(column=0;column<COLS;column=column+1) begin:g_events
            for(lane=0;lane<8;lane=lane+1) begin:g_lane
                if(row*8+lane<36) begin:g_input
                    assign decoded[column*8+lane]=event_masks[column*792+row_tile*36+row*8+lane];
                end else begin:g_zero
                    assign decoded[column*8+lane]=1'b0;
                end
            end
        end
        always @(posedge clk) if(row_valid) events0<=decoded;
        reg [63:0] horizontal_w [0:3];
        reg [23:0] horizontal_e [0:3];
        integer delay_index;
        always @(posedge clk) begin
            if(vp[row]) begin horizontal_w[0]<=row_weight[row];horizontal_e[0]<=events0;end
            for(delay_index=1;delay_index<4;delay_index=delay_index+1)
                if(vp[row+delay_index]) begin
                    horizontal_w[delay_index]<=horizontal_w[delay_index-1];
                    horizontal_e[delay_index]<=horizontal_e[delay_index-1];
                end
        end
        for(column=0;column<COLS;column=column+1) begin:g_column
            wire [63:0] weights;
            wire [7:0] events;
            if(column==0) begin assign weights=row_weight[row];assign events=events0[7:0];end
            else begin
                assign weights=horizontal_w[column*2-1];
                assign events=horizontal_e[column*2-1][column*8+:8];
            end
            snn_input_dsp #(.FIRST_ROW(row==0)) u_dsp(
                .clk(clk),.rst(rst),.in_valid(vp[row+column*2]),.weights(weights),.events(events),
                .pcin(partial_sum[column][row]),.pcout(partial_sum[column][row+1]),.result(row_result[column][row+1]));
        end
    end
    for(column=0;column<COLS;column=column+1) begin:g_accumulate
        localparam integer DELAY=ROWS+column*2;
        assign partial_sum[column][0]=48'd0;
        wire signed [11:0] lane0=row_result[column][ROWS][0+:12];
        wire signed [11:0] lane1=row_result[column][ROWS][12+:12];
        wire signed [11:0] lane2=row_result[column][ROWS][24+:12];
        wire signed [11:0] lane3=row_result[column][ROWS][36+:12];
        wire signed [12:0] total=$signed({lane0[11],lane0})+$signed({lane1[11],lane1})
                                     +$signed({lane2[11],lane2})+$signed({lane3[11],lane3});
        wire signed [12:0] next_sum=tp[DELAY]==0 ? total : sums[column][np[DELAY]]+total;
        integer neuron_index;
        always @(posedge clk) begin
            if(rst) begin
                final_valid[column]<=0;final_neuron[column*4+:4]<=0;final_current[column*13+:13]<=0;
                for(neuron_index=0;neuron_index<16;neuron_index=neuron_index+1) sums[column][neuron_index]<=0;
            end else begin
                final_valid[column]<=0;
                if(vp[DELAY]) begin
                    sums[column][np[DELAY]]<=next_sum;
                    if(tp[DELAY]==21) begin
                        final_valid[column]<=1;
                        final_neuron[column*4+:4]<=np[DELAY];
                        final_current[column*13+:13]<=next_sum;
                    end
                end
            end
        end
        assign currents[column*13+:13]=sums[column][read_neuron];
    end endgenerate
    assign tile_done=vp[ROWS+4] && tp[ROWS+4]==21 && np[ROWS+4]==15;
endmodule
