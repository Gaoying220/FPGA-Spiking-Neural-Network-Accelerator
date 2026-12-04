`include "snn_params.vh"
`timescale 1ns/1ps
// Standalone 81-DSP, block-ROM, overlapped-frame SNN. Same external protocol.
module snn_opt_top (
    input wire clk,rst_n,start,
    input wire frame_valid,
    input wire [143:0] frame_codes,
    output wire frame_ready,
    output reg busy,done,out_valid,
    output reg [2:0] pred_class,
    output reg [199:0] logits_sum,
    output reg [31:0] cycle_count
);
    localparam IDLE=0,RUN=1,ARG_INIT=2,ARG_SCAN=3,FINISH=4;
    reg [2:0] state;
    wire rst=~rst_n;
    wire clear=state==IDLE && start;
    // Local registered clear branches remove the start -> thousands of
    // datapath reset endpoints path. They clear one clock before first launch.
    (* dont_touch="yes" *) reg [3:0] local_clear;
    always @(posedge clk) begin
        if(rst) local_clear<=0;
        else local_clear<={4{clear}};
    end
    reg pending_valid;
    reg [143:0] pending_codes;
    reg [6:0] accepted,launched;
    reg [3:0] launch_gap;
    wire frame_start=state==RUN && pending_valid && launch_gap==0 && launched<64;
    assign frame_ready=state==RUN && accepted<64 && (!pending_valid || frame_start);
    wire [3:0] nv [0:2],ns [0:2],jv [0:2];
    wire [15:0] nn [0:2];
    wire [23:0] nf [0:2],hf [0:2];
    wire [35:0] nm [0:2];
    wire [51:0] jc [0:2];
    wire [3:0] hv [0:2];
    wire [7:0] hg [0:2];
    wire [15:0] hs [0:2];
    wire [143:0] hm [0:2];
    genvar p;
    generate for(p=0;p<3;p=p+1) begin:g_hidden
        snn_hidden_pe #(.PE_ID(p)) u_pe(
            .clk(clk),.rst(rst),.clear(local_clear[p]),.frame_start(frame_start),
            .frame_tag(launched[5:0]),.frame_codes(pending_codes),
            .spike_valid(nv[p]),.spike_neuron(nn[p]),.spike_frame(nf[p]),
            .spike_bits(ns[p]),.trace_membrane(nm[p]),.trace_current_valid(jv[p]),.trace_current(jc[p]));
        snn_spike_pack u_pack(.clk(clk),.rst(rst|local_clear[p]),.in_valid(nv[p]),.in_neuron(nn[p]),.in_frame(nf[p]),
            .in_spikes(ns[p]),.in_membrane(nm[p]),.out_valid(hv[p]),.out_group(hg[p]),
            .out_frame(hf[p]),.out_spikes(hs[p]),.out_membrane(hm[p]));
    end endgenerate
    wire [3:0] ov;
    wire [319:0] ot,om;
    snn_output_pe u_output(.clk(clk),.rst(rst),.clear(local_clear[3]),.hidden_valid(hv[0]),
        .hidden_group(hg[0]),.hidden_spikes({hs[2],hs[1],hs[0]}),
        .step_valid(ov),.step_total(ot),.trace_membrane(om));
    reg [6:0] completed;
    reg signed [39:0] logit [0:4];
    reg [2:0] arg_index,best_class;
    reg signed [39:0] best_value;
    integer i,c;
    always @(posedge clk) begin
        if(rst) begin
            state<=IDLE;pending_valid<=0;pending_codes<=0;accepted<=0;launched<=0;launch_gap<=0;
            busy<=0;done<=0;out_valid<=0;pred_class<=0;logits_sum<=0;cycle_count<=0;completed<=0;
            arg_index<=0;best_class<=0;best_value<=0;
            for(i=0;i<5;i=i+1) logit[i]<=0;
        end else begin
            done<=0;
            if(busy) cycle_count<=cycle_count+1'b1;
            if(launch_gap!=0) launch_gap<=launch_gap-1'b1;
            if(frame_start) begin
                pending_valid<=0;launched<=launched+1'b1;launch_gap<=15;
            end
            if(frame_ready && frame_valid) begin
                pending_codes<=frame_codes;pending_valid<=1;accepted<=accepted+1'b1;
            end
            for(c=0;c<4;c=c+1) if(ov[c])
                for(i=0;i<5;i=i+1) logit[i]<=logit[i]+{{24{ot[c*80+i*16+15]}},ot[c*80+i*16+:16]};
            if(ov[3]) completed<=completed+1'b1;
            case(state)
                IDLE: if(start) begin
                    busy<=1;out_valid<=0;cycle_count<=0;completed<=0;
                    accepted<=0;launched<=0;pending_valid<=0;launch_gap<=0;
                    for(i=0;i<5;i=i+1) logit[i]<=0;
                    state<=RUN;
                end
                RUN: if(ov[3] && completed==63) state<=ARG_INIT;
                ARG_INIT: begin
                    best_class<=0;best_value<=logit[0];arg_index<=1;state<=ARG_SCAN;
                end
                ARG_SCAN: begin
                    if(logit[arg_index]>best_value) begin best_value<=logit[arg_index];best_class<=arg_index;end
                    if(arg_index==4) state<=FINISH;else arg_index<=arg_index+1'b1;
                end
                FINISH: begin
                    for(i=0;i<5;i=i+1) logits_sum[i*40+:40]<=logit[i];
                    pred_class<=best_class;busy<=0;out_valid<=1;done<=1;state<=IDLE;
                end
                default:state<=IDLE;
            endcase
        end
    end
endmodule
