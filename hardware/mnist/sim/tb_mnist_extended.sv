`timescale 1ns/1ps
`include "extended_params.vh"
// Uses the unchanged DUT and the official Vivado DSP48E1 model.
module tb_mnist_extended;
    localparam GROUP_PREFIX=22*16+6+2+1+1;
    localparam GROUP3_ACTIVE=GROUP_PREFIX+4+3+2*(1+4+3);
    localparam GROUP2_ACTIVE=GROUP_PREFIX+4+3+1*(1+4+3);
    localparam SNN_ACTIVE=10*GROUP3_ACTIVE+GROUP2_ACTIVE+11;
    localparam FULL_BASE=783+11*785+11+1+GROUP2_ACTIVE+11+1;
    reg clk=0;
    parameter real CLOCK_PERIOD_NS=10.0;
    always #(CLOCK_PERIOD_NS/2.0) clk=~clk;
    reg rst_n=0,start=0,pixel_valid=0;
    reg [31:0] image_seed=0;
    reg [7:0] pixel_data=0;
    wire pixel_ready,busy,done;
    wire [3:0] pred_class;
    wire [399:0] logits_sum;
    wire [31:0] input_to_output_cycles,start_to_output_cycles,pixel_load_cycles;
    wire [31:0] encoder_cycles,snn_active_cycles,rejected_cycles;
    mnist_image_top dut(.*);
    reg [7:0] pixels [0:`EXT_SAMPLES*784-1];
    reg [31:0] seeds [0:`EXT_SAMPLES-1],rejects [0:`EXT_SAMPLES-1];
    reg [2351:0] events [0:`EXT_SAMPLES*11-1];
    reg [399:0] scores [0:`EXT_SAMPLES-1],score_prefix [0:`EXT_SAMPLES*32-1];
    reg [47:0] spikes [0:`EXT_SAMPLES*32-1];
    reg [159:0] output_u [0:`EXT_SAMPLES*32-1],output_v [0:`EXT_SAMPLES*32-1];
    reg [623:0] currents [0:`EXT_SAMPLES*32-1];
    reg [431:0] hidden_v [0:`EXT_SAMPLES*32-1];
    reg [1871:0] tile_sum [0:`EXT_SAMPLES*242-1],tile_prefix [0:`EXT_SAMPLES*242-1];
`ifdef EXT_REPORT_METADATA
    reg [3:0] labels [0:`EXT_SAMPLES-1];
    reg [31:0] official_indices [0:`EXT_SAMPLES-1];
    real first_pixel_time,latency_ns;
`endif
    integer sample,pixel,offset=0,sample_limit=`EXT_SAMPLES,stalls=0;
    integer clock_index=0,first_pixel_clock,last_pixel_clock,start_clock;
    integer previous_first=-1,previous_done=-1,interval_clocks,done_interval;
    integer received_pixels=0,group_index=0,hidden_step=0,output_step=0,overlap=0;
    integer checks=0,hidden_checks=0,output_checks=0,event_checks=0;
    integer tile_checks=0;
    integer class_index,best_class,saved_step;
    reg signed [39:0] best_value;
    reg previous_stall=0;
    reg [2351:0] held_events;
    reg [2:0] held_metadata;
    always @(posedge clk) begin
        clock_index=clock_index+1;
        if(checks && rst_n) begin
            if(start && !busy) start_clock=clock_index;
            if(pixel_valid && pixel_ready) begin
                if(received_pixels==0) begin
                    first_pixel_clock=clock_index;
`ifdef EXT_REPORT_METADATA
                    first_pixel_time=$realtime;
`endif
                end
                last_pixel_clock=clock_index;received_pixels=received_pixels+1;
            end
            if(dut.u_encoder.encoding_active && dut.u_core.busy && !dut.group_ready) overlap=overlap+1;
            if(previous_stall && (!dut.group_valid || dut.group_events!==held_events ||
                {dut.group_last,dut.group_steps}!==held_metadata)) $fatal(1,"Event bank changed under backpressure");
            previous_stall=dut.group_valid && !dut.group_ready;
            held_events=dut.group_events;held_metadata={dut.group_last,dut.group_steps};
            if(dut.group_valid && dut.group_ready) begin
                if(dut.group_events!==events[sample*11+group_index]) $fatal(1,"Encoder mismatch case=%0d group=%0d",sample,group_index);
                if(dut.group_steps!==(group_index==10 ? 2'd2 : 2'd3) || dut.group_last!==(group_index==10))
                    $fatal(1,"Group metadata mismatch");
                event_checks=event_checks+2352;group_index=group_index+1;
            end
            if(dut.u_core.output_valid) begin
                saved_step=output_step;
                if(dut.u_core.output_total!==output_u[sample*32+output_step])
                    $fatal(1,"Output U mismatch case=%0d step=%0d",sample,output_step);
                if(dut.u_core.u_output.membrane_next!==output_v[sample*32+output_step])
                    $fatal(1,"Output V mismatch case=%0d step=%0d",sample,output_step);
                output_step<=output_step+1;output_checks=output_checks+10;
                #1;
                if(dut.u_core.u_output.membrane!==output_v[sample*32+saved_step]) $fatal(1,"Output V write mismatch");
                for(class_index=0;class_index<10;class_index=class_index+1)
                    if(dut.u_core.score[class_index]!==score_prefix[sample*32+saved_step][class_index*40+:40])
                        $fatal(1,"Running score mismatch case=%0d step=%0d class=%0d",sample,saved_step,class_index);
            end
        end else previous_stall=0;
    end
    genvar stream,column,phase;
    generate for(stream=0;stream<3;stream=stream+1) begin:g_hidden
        for(phase=0;phase<3;phase=phase+1) begin:g_stage
        integer neuron_saved,step_saved,global_neuron;
        always @(posedge clk) if(checks && rst_n) begin
            if(dut.u_core.g_stream[stream].g_lif[phase].input_valid) begin
                global_neuron=stream*16+dut.u_core.g_stream[stream].g_lif[phase].input_neuron;
                step_saved=dut.u_core.g_stream[stream].g_lif[phase].input_frame;
                if($signed(dut.u_core.g_stream[stream].g_lif[phase].current)!==$signed(currents[sample*32+step_saved][global_neuron*13+:13]))
                    $fatal(1,"Hidden current mismatch case=%0d step=%0d n=%0d",sample,step_saved,global_neuron);
                if(dut.u_core.g_stream[stream].g_lif[phase].membrane!==
                    (step_saved==0 ? 9'd0 : hidden_v[sample*32+step_saved-1][global_neuron*9+:9]))
                    $fatal(1,"Hidden V forwarding mismatch case=%0d step=%0d n=%0d",sample,step_saved,global_neuron);
            end
            if(dut.u_core.lif_valid[stream][phase]) begin
                hidden_checks=hidden_checks+1;
                neuron_saved=dut.u_core.lif_neuron[stream][phase];step_saved=dut.u_core.lif_frame[stream][phase];
                if(stream==0 && neuron_saved==15) hidden_step<=hidden_step+1;
                if(dut.u_core.lif_spikes[stream][phase]!==spikes[sample*32+step_saved][stream*16+neuron_saved])
                    $fatal(1,"Hidden spike mismatch case=%0d step=%0d",sample,step_saved);
                if(dut.u_core.lif_next[stream][phase]!==hidden_v[sample*32+step_saved][(stream*16+neuron_saved)*9+:9])
                    $fatal(1,"Hidden V next mismatch case=%0d step=%0d",sample,step_saved);
                if(phase+1==dut.u_core.active_steps) begin
                    #1;
                    if(dut.u_core.g_stream[stream].hidden_state[neuron_saved]!==hidden_v[sample*32+step_saved][(stream*16+neuron_saved)*9+:9])
                        $fatal(1,"Hidden V final write mismatch case=%0d step=%0d",sample,step_saved);
                end
            end
        end
        if(phase>0) begin:g_alignment
            always @(posedge clk) if(checks && rst_n && dut.u_core.g_stream[stream].g_lif[phase].input_valid)
                if(!dut.u_core.lif_valid[stream][phase-1] ||
                   dut.u_core.lif_neuron[stream][phase-1]!==dut.u_core.g_stream[stream].g_lif[phase].input_neuron ||
                   dut.u_core.lif_frame[stream][phase-1]+1!==dut.u_core.g_stream[stream].g_lif[phase].input_frame)
                    $fatal(1,"LIF time/neuron alignment mismatch stream=%0d phase=%0d",stream,phase);
        end
        end
        for(column=0;column<3;column=column+1) begin:g_tile
            localparam DELAY=5+column*2;
            integer n_saved,t_saved,ref_index,bit_index;
            integer checked=0;
            always @(posedge clk) if(checks && rst_n && dut.u_core.g_stream[stream].u_pe.vp[DELAY]) begin
                n_saved=dut.u_core.g_stream[stream].u_pe.np[DELAY];
                t_saved=dut.u_core.g_stream[stream].u_pe.tp[DELAY];
                ref_index=sample*242+(group_index-1)*22+t_saved;
                bit_index=(column*48+stream*16+n_saved)*13;
                if($signed(dut.u_core.g_stream[stream].u_pe.g_accumulate[column].total)!==
                    $signed(tile_sum[ref_index][bit_index+:13]))
                    $fatal(1,"Tile sum mismatch case=%0d g=%0d c=%0d s=%0d tile=%0d n=%0d",sample,group_index-1,column,stream,t_saved,n_saved);
                checked=checked+1;
                tile_checks=tile_checks+1;
                #1;
                if($signed(dut.u_core.g_stream[stream].u_pe.sums[column][n_saved])!==
                    $signed(tile_prefix[ref_index][bit_index+:13]))
                    $fatal(1,"Tile prefix write mismatch case=%0d c=%0d s=%0d tile=%0d n=%0d",sample,column,stream,t_saved,n_saved);
            end
        end
    end endgenerate
    initial begin
        $readmemh(`EXT_PATH("pixels.mem"),pixels);$readmemh(`EXT_PATH("seeds.mem"),seeds);
        $readmemh(`EXT_PATH("rejects.mem"),rejects);$readmemh(`EXT_PATH("events.mem"),events);
        $readmemh(`EXT_PATH("scores.mem"),scores);$readmemh(`EXT_PATH("score_prefix.mem"),score_prefix);
        $readmemh(`EXT_PATH("hidden_spikes.mem"),spikes);$readmemh(`EXT_PATH("hidden_currents.mem"),currents);
        $readmemh(`EXT_PATH("hidden_v.mem"),hidden_v);$readmemh(`EXT_PATH("output_u.mem"),output_u);
        $readmemh(`EXT_PATH("output_v.mem"),output_v);$readmemh(`EXT_PATH("tile_sum.mem"),tile_sum);
        $readmemh(`EXT_PATH("tile_prefix.mem"),tile_prefix);
`ifdef EXT_REPORT_METADATA
        $readmemh(`EXT_PATH("labels.mem"),labels);
        $readmemh(`EXT_PATH("official_indices.mem"),official_indices);
        $display("MNIST35_CONFIG samples=%0d period_ns=%0.3f model=784-48-10 encoding=Poisson_T32 weights=int8 engine=Icarus_Verilog",sample_limit,CLOCK_PERIOD_NS);
        $fflush();
`endif
        if($value$plusargs("SAMPLES=%d",sample_limit)) begin end
        if($value$plusargs("OFFSET=%d",offset)) begin end
        if($value$plusargs("STALLS=%d",stalls)) begin end
        if(sample_limit<1 || offset<0 || offset+sample_limit>`EXT_SAMPLES) $fatal(1,"Invalid sample range");
        repeat(25) @(negedge clk);rst_n=1;
        // Abort a dummy inference while encoding and the PE array are both active.
        @(negedge clk);start=1;
        @(negedge clk);start=0;pixel_valid=1;
        repeat(784) @(negedge clk);pixel_valid=0;
        repeat(850) @(negedge clk);rst_n=0;
        repeat(3) @(negedge clk);rst_n=1;
        for(sample=offset;sample<offset+sample_limit;sample=sample+1) begin
`ifdef EXT_REPORT_METADATA
            $display("MNIST35_BEGIN image=%0d/%0d official_index=%0d label=%0d seed=%0d",sample+1,sample_limit,official_indices[sample],labels[sample],seeds[sample]);
            $fflush();
`endif
            received_pixels=0;group_index=0;hidden_step=0;output_step=0;overlap=0;
            checks=1;image_seed=seeds[sample];start=1;
            @(negedge clk);start=0;
            for(pixel=0;pixel<784;pixel=pixel+1) begin
                if(stalls && pixel>0 && pixel%17==0) begin pixel_valid=0;repeat(2) @(negedge clk);end
                // A spurious start during busy must not restart the image or PRNG.
                if(pixel==200) start=1;
                if(pixel==201) start=0;
                while(!pixel_ready) @(negedge clk);
                pixel_data=pixels[sample*784+pixel];pixel_valid=1;
                @(negedge clk);
            end
            pixel_valid=0;
            while(!done) @(negedge clk);
            if(logits_sum!==scores[sample]) $fatal(1,"Final 400-bit score mismatch case=%0d",sample);
            best_class=0;best_value=$signed(scores[sample][0+:40]);
            for(class_index=1;class_index<10;class_index=class_index+1)
                if($signed(scores[sample][class_index*40+:40])>best_value) begin
                    best_value=$signed(scores[sample][class_index*40+:40]);best_class=class_index;
                end
            if(pred_class!==best_class[3:0]) $fatal(1,"Class mismatch case=%0d",sample);
            if(received_pixels!=784 || group_index!=11 || hidden_step!=32 || output_step!=32) $fatal(1,"Missing work");
            if(input_to_output_cycles!=clock_index-first_pixel_clock || start_to_output_cycles!=clock_index-start_clock)
                $fatal(1,"Timestamp mismatch case=%0d",sample);
            if(pixel_load_cycles!=last_pixel_clock-first_pixel_clock+1 || rejected_cycles!==rejects[sample] ||
                encoder_cycles!=11*785+rejects[sample]) $fatal(1,"Encoder counters mismatch case=%0d",sample);
            interval_clocks=previous_first<0 ? 0 : first_pixel_clock-previous_first;
            done_interval=previous_done<0 ? 0 : clock_index-previous_done;
`ifdef EXT_REPORT_METADATA
            if(snn_active_cycles!=SNN_ACTIVE || input_to_output_cycles!=FULL_BASE+rejects[sample]+(stalls ? 2*(783/17) : 0) ||
                start_to_output_cycles!=input_to_output_cycles+1 || pixel_load_cycles!=784+(stalls ? 2*(783/17) : 0) || overlap!=10*GROUP3_ACTIVE)
                $fatal(1,"Independent cycle reference mismatch case=%0d cycles=%0d expected=%0d active=%0d expected_active=%0d overlap=%0d",sample,input_to_output_cycles,FULL_BASE+rejects[sample],snn_active_cycles,SNN_ACTIVE,overlap);
            if(previous_first>=0 && (interval_clocks!=previous_done-previous_first+2 ||
                done_interval!=input_to_output_cycles+2)) $fatal(1,"Continuous restart interval mismatch");
            latency_ns=$realtime-CLOCK_PERIOD_NS/2.0-first_pixel_time;
            if(latency_ns-input_to_output_cycles*CLOCK_PERIOD_NS>0.001 ||
                input_to_output_cycles*CLOCK_PERIOD_NS-latency_ns>0.001) $fatal(1,"Simulation-time mismatch");
            $display("MNIST35_PASS image=%0d/%0d index=%0d label=%0d sw=%0d rtl=%0d seed=%0d scores_exact=10/10 cycles=%0d expected_cycles=%0d latency_ns=%0.3f timing=PASS",sample+1,sample_limit,official_indices[sample],labels[sample],best_class,pred_class,seeds[sample],input_to_output_cycles,FULL_BASE+rejects[sample]+(stalls ? 2*(783/17) : 0),latency_ns);
            $write("MNIST35_SW_SCORES image=%0d values=",sample+1);
            for(class_index=0;class_index<10;class_index=class_index+1)
                $write("%0d%s",$signed(scores[sample][class_index*40+:40]),class_index==9 ? "\n" : ",");
            $write("MNIST35_RTL_SCORES image=%0d values=",sample+1);
            for(class_index=0;class_index<10;class_index=class_index+1)
                $write("%0d%s",$signed(logits_sum[class_index*40+:40]),class_index==9 ? "\n" : ",");
`endif
            $display("PASS_EXT case=%0d cycles=%0d start_cycles=%0d load=%0d encoder=%0d rejects=%0d snn_active=%0d overlap=%0d first_interval=%0d done_interval=%0d class=%0d",
                sample,input_to_output_cycles,start_to_output_cycles,pixel_load_cycles,encoder_cycles,rejected_cycles,snn_active_cycles,
                overlap,interval_clocks,done_interval,pred_class);
            $fflush();
            previous_first=first_pixel_clock;previous_done=clock_index;checks=0;
            // Start the next image at this falling edge: no artificial inter-image idle.
        end
        $display("PASS_EXT_ALL samples=%0d events=%0d hidden=%0d output_values=%0d stalls=%0d reset_abort=1 busy_start=1",
            sample_limit,event_checks,hidden_checks,output_checks,stalls);
`ifdef EXT_REPORT_METADATA
        if(tile_checks!=sample_limit*11*22*3*48 || event_checks!=sample_limit*11*2352 || hidden_checks!=sample_limit*32*48 ||
            output_checks!=sample_limit*32*10) $fatal(1,"Incomplete state checks");
        $display("MNIST35_ALL_PASS images=%0d score_values=%0d score_mismatches=0 class_mismatches=0 timing_mismatches=0 period_ns=%0.3f",sample_limit,sample_limit*10,CLOCK_PERIOD_NS);
        $fflush();
`endif
        $finish;
    end
    initial begin #100000000;$fatal(1,"Extended simulation timeout");end
endmodule
