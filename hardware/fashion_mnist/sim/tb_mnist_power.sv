`timescale 1ns/1fs
`include "power_clock.vh"
module tb_mnist_power;
    reg clk=0;
    parameter real CLOCK_PERIOD_NS=`MNIST_POWER_PERIOD_NS;
    parameter integer SAMPLE_COUNT=10;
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
    reg [7:0] pixels [0:10*784-1];
    reg [31:0] seeds [0:9];
    reg [399:0] scores [0:9];
    integer sample,pixel,class_index,best_class,clock_index=0;
    integer received_pixels=0,first_pixel_clock=0,previous_first=0,completion_clock=0;
    integer sample_limit=SAMPLE_COUNT,measuring=0;
    reg signed [39:0] best_value;
    always @(posedge clk) begin
        clock_index=clock_index+1;
        if(measuring && received_pixels>0 && (clock_index-first_pixel_clock)%2500==0) begin
            $display("POWER_PROGRESS image=%0d/%0d elapsed_cycles=%0d sim_time=%0t",sample+1,sample_limit,clock_index-first_pixel_clock,$time);
            $fflush();
        end
        if(measuring && pixel_valid && pixel_ready) begin
            if(received_pixels==0) first_pixel_clock=clock_index;
            received_pixels=received_pixels+1;
        end
    end
    initial begin
        $readmemh("sim/power_vectors/pixels.mem",pixels);
        $readmemh("sim/power_vectors/seeds.mem",seeds);
        $readmemh("sim/power_vectors/scores.mem",scores);
        if($value$plusargs("SAMPLES=%d",sample_limit)) begin end
        if(sample_limit!=SAMPLE_COUNT) $fatal(1,"Unexpected power workload sample count");
        repeat(25) @(negedge clk);
        rst_n=1;
        repeat(2) @(negedge clk);
        for(sample=0;sample<sample_limit;sample=sample+1) begin
            $display("POWER_BEGIN image=%0d/%0d sample=%0d sim_time=%0t",sample+1,sample_limit,sample,$time);
            $fflush();
            received_pixels=0;measuring=1;image_seed=seeds[sample];start=1;
            @(negedge clk);start=0;
            for(pixel=0;pixel<784;pixel=pixel+1) begin
                while(!pixel_ready) @(negedge clk);
                pixel_data=pixels[sample*784+pixel];pixel_valid=1;
                @(negedge clk);
            end
            pixel_valid=0;
            $display("POWER_PIXELS_LOADED image=%0d/%0d pixels=784 sim_time=%0t",sample+1,sample_limit,$time);
            $fflush();
            while(!done) @(negedge clk);
            completion_clock=clock_index;
            if(received_pixels!=784 || logits_sum!==scores[sample]) $fatal(1,"Power workload score mismatch sample=%0d",sample);
            best_class=0;best_value=$signed(scores[sample][0+:40]);
            for(class_index=1;class_index<10;class_index=class_index+1)
                if($signed(scores[sample][class_index*40+:40])>best_value) begin
                    best_value=$signed(scores[sample][class_index*40+:40]);best_class=class_index;
                end
            if(pred_class!==best_class[3:0]) $fatal(1,"Power workload class mismatch");
            if(input_to_output_cycles!=completion_clock-first_pixel_clock) $fatal(1,"Netlist latency mismatch");
            $display("POWER_IMAGE sample=%0d first_clock=%0d done_clock=%0d cycles=%0d first_interval=%0d class=%0d load=%0d encoder=%0d snn_active=%0d rejected=%0d start_cycles=%0d",
                sample,first_pixel_clock,completion_clock,input_to_output_cycles,
                sample==0 ? 0 : first_pixel_clock-previous_first,pred_class,
                pixel_load_cycles,encoder_cycles,snn_active_cycles,rejected_cycles,start_to_output_cycles);
            previous_first=first_pixel_clock;
            $display("POWER_SAMPLE_PASS sample=%0d sim_time=%0t",sample,$time);
            $fflush();
        end
        measuring=0;
        $display("POWER_ACTIVE_PASS samples=%0d stop_ns=%0t",sample_limit,$time);
        $stop;
        repeat(10000) @(negedge clk);
        if(busy || pixel_ready) $fatal(1,"Idle benchmark unexpectedly active");
        $display("POWER_IDLE_PASS clocks=10000 stop_ns=%0t",$time);
        $finish;
    end
    initial begin #10000000;$fatal(1,"Power simulation timeout");end
endmodule
