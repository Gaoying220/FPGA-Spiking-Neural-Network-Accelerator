`include "snn_params.vh"
`timescale 1ns/1ps
module snn_hidden_pe #(parameter integer PE_ID=0) (
    input wire clk,rst,clear,frame_start,
    input wire [5:0] frame_tag,
    input wire [143:0] frame_codes,
    output wire [3:0] spike_valid,
    output wire [15:0] spike_neuron,
    output wire [23:0] spike_frame,
    output wire [3:0] spike_bits,
    output wire [35:0] trace_membrane,
    output wire [3:0] trace_current_valid,
    output wire [51:0] trace_current
);
    localparam integer ROWS=5,COLS=3,SKEW=2,DEPTH=24;
    wire reset=rst|clear;
    reg issue_valid;
    reg [3:0] issue_neuron;
    reg [5:0] issue_frame;
    reg [4:0] frame_start_pipe;
    reg [DEPTH-1:0] vp;
    reg [3:0] np [0:DEPTH-1];
    reg [5:0] fp [0:DEPTH-1];
    integer i;
    always @(posedge clk) begin
        if(reset) begin
            issue_valid<=0;issue_neuron<=0;issue_frame<=0;frame_start_pipe<=0;vp<=0;
            for(i=0;i<DEPTH;i=i+1) begin np[i]<=0;fp[i]<=0;end
        end else begin
            if(frame_start) begin
                issue_valid<=1;issue_neuron<=0;issue_frame<=frame_tag;
            end else if(issue_valid) begin
                if(issue_neuron==15) issue_valid<=0;
                else issue_neuron<=issue_neuron+1'b1;
            end
            frame_start_pipe<={frame_start_pipe[3:0],frame_start};
            vp[0]<=issue_valid;
            if(issue_valid) begin np[0]<=issue_neuron;fp[0]<=issue_frame;end
            for(i=1;i<DEPTH;i=i+1) begin
                vp[i]<=vp[i-1];
                if(vp[i-1]) begin np[i]<=np[i-1];fp[i]<=fp[i-1];end
            end
        end
    end
    wire [63:0] row_weight [0:ROWS-1];
    wire [7:0] row_signs [0:ROWS-1];
    wire [31:0] row_codes [0:ROWS-1];
    genvar pair,r,c,k;
    generate for(r=0;r<ROWS;r=r+1) begin:g_sign
        reg [31:0] cp [0:r];
        wire [31:0] incoming;
        for(k=0;k<8;k=k+1) begin:g_input_code
            if(8*r+k<36) assign incoming[k*4+:4]=frame_codes[(8*r+k)*4+:4];
            else assign incoming[k*4+:4]=0;
        end
        integer cd;
        always @(posedge clk) begin
            if(frame_start) cp[0]<=incoming;
            for(cd=1;cd<=r;cd=cd+1) if(frame_start_pipe[cd-1]) cp[cd]<=cp[cd-1];
        end
        assign row_codes[r]=cp[r];
        for(k=0;k<8;k=k+1) begin:g_bit
            if(8*r+k<36) assign row_signs[r][k]=row_codes[r][k*4+2];
            else assign row_signs[r][k]=0;
        end
    end
    for(pair=0;pair<5;pair=pair+1) begin:g_bram
        wire va,vb;
        wire [3:0] na,nb;
        if(pair==0) begin assign va=issue_valid;assign na=issue_neuron;end
        else begin assign va=vp[pair-1];assign na=np[pair-1];end
        assign vb=va;assign nb=na;
        wire [31:0] unused_qb;
        if(pair<4) begin
            snn_bram_pair #(.PE_ID(PE_ID),.PAIR_ID(pair)) u_rom(
                .clk(clk),.ena(va),.enb(vb),
                .addra({1'b0,na,row_signs[pair][3:0]}),.addrb({1'b1,nb,row_signs[pair][7:4]}),
                .qa(row_weight[pair][31:0]),.qb(row_weight[pair][63:32]));
        end else begin
            snn_bram_pair #(.PE_ID(PE_ID),.PAIR_ID(pair)) u_rom(
                .clk(clk),.ena(va),.enb(1'b0),
                .addra({1'b0,na,row_signs[4][3:0]}),.addrb(9'd0),
                .qa(row_weight[4][31:0]),.qb(unused_qb));
            assign row_weight[4][63:32]=32'd0;
        end
    end endgenerate
    wire [47:0] pc [0:COLS-1][0:ROWS];
    wire [47:0] psum [0:COLS-1][0:ROWS];
    generate for(r=0;r<ROWS;r=r+1) begin:g_row
        reg [23:0] events0;
        wire [23:0] event_decode;
        for(c=0;c<COLS;c=c+1) begin:g_decode
            for(k=0;k<8;k=k+1) begin:g_k
                if(8*r+k<36) assign event_decode[c*8+k]=row_codes[r][k*4+3] && row_codes[r][k*4+:2]==c;
                else assign event_decode[c*8+k]=0;
            end
        end
        wire rom_valid;
        if(r==0) assign rom_valid=issue_valid;
        else assign rom_valid=vp[r-1];
        always @(posedge clk) if(rom_valid) events0<=event_decode;
        reg [63:0] horizontal_w [0:3];
        reg [23:0] horizontal_e [0:3];
        integer h;
        always @(posedge clk) begin
            if(vp[r]) begin horizontal_w[0]<=row_weight[r];horizontal_e[0]<=events0;end
            for(h=1;h<4;h=h+1) if(vp[r+h]) begin
                horizontal_w[h]<=horizontal_w[h-1];horizontal_e[h]<=horizontal_e[h-1];
            end
        end
        for(c=0;c<COLS;c=c+1) begin:g_col
            localparam integer D=r+1+SKEW*c;
            wire [63:0] weights;
            wire [7:0] events;
            if(c==0) begin assign weights=row_weight[r];assign events=events0[0+:8];end
            else begin assign weights=horizontal_w[SKEW*c-1];assign events=horizontal_e[SKEW*c-1][c*8+:8];end
            snn_input_dsp #(.FIRST_ROW(r==0)) u_row(
                .clk(clk),.rst(reset),.in_valid(vp[D-1]),.weights(weights),.events(events),
                .pcin(pc[c][r]),.pcout(pc[c][r+1]),.result(psum[c][r+1]));
        end
    end endgenerate
    reg signed [12:0] bias_rom [0:15];
    reg [8:0] threshold_rom [0:15];
    reg [8:0] state_mem [0:15];
    initial begin
        $readmemh($sformatf("%sh%0d_bias.mem",`SNN_MEM_DIR,PE_ID),bias_rom);
        $readmemh($sformatf("%sh%0d_threshold.mem",`SNN_MEM_DIR,PE_ID),threshold_rom);
    end
    wire [8:0] lif_state [0:3];
    wire [3:0] lif_neuron [0:3];
    wire [5:0] lif_frame [0:3];
    generate for(c=0;c<COLS;c=c+1) begin:g_reduce_lif
        localparam integer D=ROWS+1+SKEW*c;
        assign pc[c][0]=48'd0;assign psum[c][0]=48'd0;
        wire signed [11:0] a=psum[c][ROWS][0+:12],b=psum[c][ROWS][12+:12];
        wire signed [11:0] d=psum[c][ROWS][24+:12],e=psum[c][ROWS][36+:12];
        reg signed [12:0] pair01,pair23,bias1,current2;
        reg [8:0] th1,th2;
        reg rv1,rv2;
        reg [3:0] rn1,rn2;
        reg [5:0] rf1,rf2;
        always @(posedge clk) begin
            if(reset) begin rv1<=0;rv2<=0;pair01<=0;pair23<=0;bias1<=0;current2<=0;th1<=0;th2<=0;rn1<=0;rn2<=0;rf1<=0;rf2<=0;end
            else begin
                rv1<=vp[D-1];rv2<=rv1;
                if(vp[D-1]) begin
                    pair01<=$signed({a[11],a})+$signed({b[11],b});
                    pair23<=$signed({d[11],d})+$signed({e[11],e});
                    bias1<=bias_rom[np[D-1]];th1<=threshold_rom[np[D-1]];
                    rn1<=np[D-1];rf1<=fp[D-1];
                end
                if(rv1) begin current2<=pair01+pair23+bias1;th2<=th1;rn2<=rn1;rf2<=rf1;end
            end
        end
        wire [8:0] mem_in;
        if(c==0) assign mem_in=state_mem[rn2];
        else assign mem_in=lif_state[c-1];
        snn_lif_one u_lif(.clk(clk),.rst(reset),.in_valid(rv2),.in_neuron(rn2),.in_frame(rf2),
            .current(current2),.membrane(mem_in),.threshold(th2),.out_valid(spike_valid[c]),
            .out_neuron(lif_neuron[c]),.out_frame(lif_frame[c]),.spike(spike_bits[c]),.membrane_next(lif_state[c]));
        assign spike_neuron[c*4+:4]=lif_neuron[c];assign spike_frame[c*6+:6]=lif_frame[c];
        assign trace_membrane[c*9+:9]=lif_state[c];
        assign trace_current_valid[c]=rv2;assign trace_current[c*13+:13]=current2;
    end endgenerate
    snn_lif_one u_lif_phase3(.clk(clk),.rst(reset),.in_valid(spike_valid[2]),
        .in_neuron(lif_neuron[2]),.in_frame(lif_frame[2]),
        .current(bias_rom[lif_neuron[2]]),.membrane(lif_state[2]),.threshold(threshold_rom[lif_neuron[2]]),
        .out_valid(spike_valid[3]),.out_neuron(lif_neuron[3]),.out_frame(lif_frame[3]),
        .spike(spike_bits[3]),.membrane_next(lif_state[3]));
    assign spike_neuron[12+:4]=lif_neuron[3];assign spike_frame[18+:6]=lif_frame[3];
    assign trace_membrane[27+:9]=lif_state[3];
    assign trace_current_valid[3]=spike_valid[2];assign trace_current[39+:13]=bias_rom[lif_neuron[2]];
    always @(posedge clk) begin
        if(reset) for(i=0;i<16;i=i+1) state_mem[i]<=0;
        else if(spike_valid[3]) state_mem[lif_neuron[3]]<=lif_state[3];
    end
endmodule
