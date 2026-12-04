`include "snn_params.vh"
`timescale 1ns/1ps
module mnist_snn_top (
    input wire clk,rst_n,start,
    input wire group_valid,
    output wire group_ready,
    input wire [2351:0] group_events,
    input wire [1:0] group_steps,
    input wire group_last,
    output reg busy,done,
    output reg [3:0] pred_class,
    output reg [399:0] logits_sum,
    output reg [31:0] cycle_count
);
    localparam IDLE=0,WAIT_GROUP=1,ISSUE=2,WAIT_COMPLETE=3,ARG_INIT=4,ARG_SCAN=5,FINISH=6;
    localparam OUT_IDLE=0,OUT_WAIT_MASK=1,OUT_ISSUE=2,OUT_WAIT_RESULT=3;
    reg [2:0] state;
    reg [1:0] output_state;
    wire rst=~rst_n;
    wire clear=rst || (state==IDLE && start);
    wire accept_group=group_valid && group_ready;
    reg [2375:0] masks;
    reg [1:0] active_steps,output_phase;
    reg [5:0] group_base_step;
    reg last_group;
    reg [3:0] neuron;
    reg [4:0] tile;
    wire [2:0] final_valid [0:2];
    wire [11:0] final_neuron [0:2];
    wire [38:0] final_current [0:2];
    wire [2:0] lif_valid [0:2];
    wire [3:0] lif_neuron [0:2][0:2];
    wire [5:0] lif_frame [0:2][0:2];
    wire [8:0] lif_next [0:2][0:2];
    wire [2:0] lif_spikes [0:2];
    reg [47:0] spike_masks [0:2];
    reg [2:0] masks_ready;
    reg [1:0] output_group;
    reg signed [39:0] score [0:9];
    reg [3:0] arg_index,best_class;
    reg signed [39:0] best_value;
    wire output_valid;
    wire [159:0] output_total;
    wire group_complete=output_valid && output_phase+1'b1==active_steps;
    assign group_ready=state==WAIT_GROUP;
    genvar stream,phase;
    generate for(stream=0;stream<3;stream=stream+1) begin:g_stream
        mnist_tile_pe #(.PE_ID(stream)) u_pe(
            .clk(clk),.rst(clear),.issue_valid(state==ISSUE),.issue_neuron(neuron),.issue_tile(tile),
            .event_masks(masks),.tile_done(),.read_neuron(4'd0),.currents(),
            .final_valid(final_valid[stream]),.final_neuron(final_neuron[stream]),.final_current(final_current[stream]));
        reg [8:0] hidden_state [0:15];
        reg signed [12:0] bias [0:15];
        reg [8:0] threshold [0:15];
        initial begin
            $readmemh($sformatf("%sh%0d_bias.mem",`SNN_MEM_DIR,stream),bias);
            $readmemh($sformatf("%sh%0d_threshold.mem",`SNN_MEM_DIR,stream),threshold);
        end
        for(phase=0;phase<3;phase=phase+1) begin:g_lif
            wire [3:0] input_neuron=final_neuron[stream][phase*4+:4];
            wire signed [12:0] current=$signed(final_current[stream][phase*13+:13])+$signed(bias[input_neuron]);
            wire [8:0] membrane;
            wire input_valid;
            wire [5:0] input_frame=group_base_step+phase;
            if(phase==0) begin
                assign membrane=hidden_state[input_neuron];
                assign input_valid=final_valid[stream][phase];
            end else begin
                assign membrane=lif_next[stream][phase-1];
                assign input_valid=final_valid[stream][phase] && active_steps>phase;
            end
            snn_lif_one u_lif(
                .clk(clk),.rst(clear),.in_valid(input_valid),.in_neuron(input_neuron),
                .in_frame(input_frame),.current(current),.membrane(membrane),.threshold(threshold[input_neuron]),
                .out_valid(lif_valid[stream][phase]),.out_neuron(lif_neuron[stream][phase]),
                .out_frame(lif_frame[stream][phase]),.spike(lif_spikes[stream][phase]),.membrane_next(lif_next[stream][phase]));
        end
        integer hidden_index;
        always @(posedge clk) begin
            if(clear) for(hidden_index=0;hidden_index<16;hidden_index=hidden_index+1) hidden_state[hidden_index]<=0;
            else if(lif_valid[stream][active_steps-1'b1])
                hidden_state[lif_neuron[stream][active_steps-1'b1]]<=lif_next[stream][active_steps-1'b1];
        end
    end endgenerate
    mnist_output u_output(.clk(clk),.rst(clear),.in_valid(output_state==OUT_ISSUE),
        .group_index(output_group),.spikes(spike_masks[output_phase]),.out_valid(output_valid),.total(output_total));
    integer class_index,phase_index,stream_index;
    always @(posedge clk) begin
        if(clear) begin
            masks_ready<=0;
            for(phase_index=0;phase_index<3;phase_index=phase_index+1) spike_masks[phase_index]<=0;
        end else if(accept_group) begin
            masks_ready<=0;
            for(phase_index=0;phase_index<3;phase_index=phase_index+1) spike_masks[phase_index]<=0;
        end else begin
            for(phase_index=0;phase_index<3;phase_index=phase_index+1) begin
                for(stream_index=0;stream_index<3;stream_index=stream_index+1)
                    if(lif_valid[stream_index][phase_index])
                        spike_masks[phase_index][stream_index*16+lif_neuron[stream_index][phase_index]]<=lif_spikes[stream_index][phase_index];
                if(lif_valid[2][phase_index] && lif_neuron[2][phase_index]==15) masks_ready[phase_index]<=1;
            end
        end
    end
    always @(posedge clk) begin
        if(clear) begin output_state<=OUT_IDLE;output_phase<=0;output_group<=0;end
        else begin
            case(output_state)
                OUT_IDLE: if(accept_group) begin output_phase<=0;output_state<=OUT_WAIT_MASK;end
                OUT_WAIT_MASK: if(masks_ready[output_phase]) begin output_group<=0;output_state<=OUT_ISSUE;end
                OUT_ISSUE: begin
                    if(output_group==3) output_state<=OUT_WAIT_RESULT;
                    else output_group<=output_group+1'b1;
                end
                OUT_WAIT_RESULT: if(output_valid) begin
                    if(output_phase+1'b1<active_steps) begin output_phase<=output_phase+1'b1;output_state<=OUT_WAIT_MASK;end
                    else output_state<=OUT_IDLE;
                end
                default: output_state<=OUT_IDLE;
            endcase
        end
    end
    always @(posedge clk) begin
        if(rst) begin
            state<=IDLE;masks<=0;active_steps<=0;last_group<=0;neuron<=0;tile<=0;group_base_step<=0;
            busy<=0;done<=0;pred_class<=0;logits_sum<=0;cycle_count<=0;
            arg_index<=0;best_class<=0;best_value<=0;
            for(class_index=0;class_index<10;class_index=class_index+1) score[class_index]<=0;
        end else begin
            done<=0;
            if(busy) cycle_count<=cycle_count+1'b1;
            if(output_valid) for(class_index=0;class_index<10;class_index=class_index+1)
                score[class_index]<=score[class_index]+{{24{output_total[class_index*16+15]}},output_total[class_index*16+:16]};
            case(state)
                IDLE: if(start) begin
                    state<=WAIT_GROUP;busy<=1;cycle_count<=0;logits_sum<=0;group_base_step<=0;
                    for(class_index=0;class_index<10;class_index=class_index+1) score[class_index]<=0;
                end
                WAIT_GROUP: if(group_valid) begin
                    masks<={8'd0,group_events[1568+:784],8'd0,group_events[784+:784],8'd0,group_events[0+:784]};
                    active_steps<=group_steps;last_group<=group_last;neuron<=0;tile<=0;state<=ISSUE;
                end
                ISSUE: begin
                    if(neuron==15) begin
                        neuron<=0;
                        if(tile==21) state<=WAIT_COMPLETE;else tile<=tile+1'b1;
                    end else neuron<=neuron+1'b1;
                end
                WAIT_COMPLETE: if(group_complete) begin
                    group_base_step<=group_base_step+active_steps;
                    if(last_group) state<=ARG_INIT;else state<=WAIT_GROUP;
                end
                ARG_INIT: begin best_value<=score[0];best_class<=0;arg_index<=1;state<=ARG_SCAN;end
                ARG_SCAN: begin
                    if(score[arg_index]>best_value) begin best_value<=score[arg_index];best_class<=arg_index;end
                    if(arg_index==9) state<=FINISH;else arg_index<=arg_index+1'b1;
                end
                FINISH: begin
                    for(class_index=0;class_index<10;class_index=class_index+1) logits_sum[class_index*40+:40]<=score[class_index];
                    pred_class<=best_class;busy<=0;done<=1;state<=IDLE;
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
