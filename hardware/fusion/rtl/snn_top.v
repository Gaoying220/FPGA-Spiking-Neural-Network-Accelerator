`timescale 1ns / 1ps

`include "snn_params.vh"

// Frame-stream latency-coded LIF SNN for the DP-S2015-Elite material model.
//
// The bridge performs feature extraction and signed TTFS encoding per frame.
// This core consumes sparse events for a 64-frame stream with 68 input
// channels per local tick, keeping the routing small and regular.  The large
// input-weight table uses a synchronous read so Vivado can map it to BRAM.
module snn_top (
    input  wire                           clk,
    input  wire                           rst_n,

    input  wire                           start,
    input  wire                           event_valid,
    input  wire [11:0]                    event_index,
    input  wire                           tick_done,
    output reg                            event_ready,

    output reg                            busy,
    output reg                            done,
    output reg                            out_valid,
    output reg  [`SNN_CLASS_W-1:0]        pred_class,
    output reg  [`SNN_CLASSES*`SNN_LOGIT_W-1:0] logits_sum
);
    localparam integer INPUT_N  = `SNN_INPUT_SPIKES;
    localparam integer HIDDEN_N = `SNN_HIDDEN_NEURONS;
    localparam integer CLASS_N  = `SNN_CLASSES;
    localparam integer TOTAL_TICKS = `SNN_TOTAL_TICKS;
    localparam integer FC_IN_DEPTH  = INPUT_N * HIDDEN_N;
    localparam integer FC_OUT_DEPTH = HIDDEN_N * CLASS_N;
    localparam integer FC_IN_ADDR_W = $clog2(FC_IN_DEPTH);

    localparam [3:0] S_IDLE        = 4'd0;
    localparam [3:0] S_TICK_INIT   = 4'd1;
    localparam [3:0] S_WAIT_EVENT  = 4'd2;
    localparam [3:0] S_EVENT_APPLY = 4'd3;
    localparam [3:0] S_H_FINISH    = 4'd4;
    localparam [3:0] S_O_INIT      = 4'd5;
    localparam [3:0] S_O_SCAN      = 4'd6;
    localparam [3:0] S_O_FINISH    = 4'd7;
    localparam [3:0] S_TICK_DONE   = 4'd8;
    localparam [3:0] S_DONE        = 4'd9;
    localparam [3:0] S_EVENT_FETCH = 4'd10;
    localparam [3:0] S_ARGMAX_INIT = 4'd11;
    localparam [3:0] S_ARGMAX_SCAN = 4'd12;
    localparam [3:0] S_ARGMAX_FINISH = 4'd13;

    (* rom_style = "block", ram_style = "block" *)
    reg signed [`SNN_WEIGHT_W-1:0] fc_in_weight [0:FC_IN_DEPTH-1];
    (* rom_style = "distributed", ram_style = "distributed" *)
    reg signed [`SNN_WEIGHT_W-1:0] fc_in_bias [0:HIDDEN_N-1];
    (* rom_style = "distributed", ram_style = "distributed" *)
    reg [`SNN_THRESHOLD_W-1:0] fc_in_threshold [0:HIDDEN_N-1];
    (* rom_style = "distributed", ram_style = "distributed" *)
    reg signed [`SNN_WEIGHT_W-1:0] fc_out_weight [0:FC_OUT_DEPTH-1];
    (* rom_style = "distributed", ram_style = "distributed" *)
    reg signed [`SNN_WEIGHT_W-1:0] fc_out_bias [0:CLASS_N-1];
    (* rom_style = "distributed", ram_style = "distributed" *)
    reg [`SNN_THRESHOLD_W-1:0] fc_out_threshold [0:CLASS_N-1];

    reg [3:0] state;
    reg [8:0] tick_idx;
    reg [5:0] hidden_idx;
    reg [`SNN_CLASS_W-1:0] class_idx;
    reg [11:0] event_index_r;
    wire [FC_IN_ADDR_W-1:0] fc_in_weight_addr =
        hidden_idx * INPUT_N + event_index_r;
    reg signed [`SNN_WEIGHT_W-1:0] fc_in_weight_q;

    reg [HIDDEN_N-1:0] hidden_spike;
    reg signed [`SNN_ACC_W-1:0] hidden_acc [0:HIDDEN_N-1];
    reg signed [`SNN_ACC_W-1:0] hidden_mem [0:HIDDEN_N-1];
    reg signed [`SNN_ACC_W-1:0] out_mem [0:CLASS_N-1];
    reg signed [`SNN_ACC_W-1:0] acc;
    reg signed [`SNN_ACC_W-1:0] total;
    reg signed [`SNN_LOGIT_W-1:0] class_logit [0:CLASS_N-1];
    reg [`SNN_CLASS_W-1:0] argmax_idx;
    reg [`SNN_CLASS_W-1:0] best_class_reg;
    reg signed [`SNN_LOGIT_W-1:0] best_logit_reg;

    integer i;

    initial begin
        $readmemh(`SNN_MEM_PATH("fc_in_weight_q8.mem"), fc_in_weight);
        $readmemh(`SNN_MEM_PATH("fc_in_bias_q8.mem"), fc_in_bias);
        $readmemh(`SNN_MEM_PATH("fc_in_threshold_q8.mem"), fc_in_threshold);
        $readmemh(`SNN_MEM_PATH("fc_out_weight_q8.mem"), fc_out_weight);
        $readmemh(`SNN_MEM_PATH("fc_out_bias_q8.mem"), fc_out_bias);
        $readmemh(`SNN_MEM_PATH("fc_out_threshold_q8.mem"), fc_out_threshold);
    end

    always @(posedge clk) begin
        fc_in_weight_q <= fc_in_weight[fc_in_weight_addr];
    end

    function signed [`SNN_ACC_W-1:0] sx_weight;
        input signed [`SNN_WEIGHT_W-1:0] value;
        begin
            sx_weight = {{(`SNN_ACC_W-`SNN_WEIGHT_W){value[`SNN_WEIGHT_W-1]}}, value};
        end
    endfunction

    function signed [`SNN_ACC_W-1:0] sx_threshold;
        input [`SNN_THRESHOLD_W-1:0] value;
        begin
            sx_threshold = {{(`SNN_ACC_W-`SNN_THRESHOLD_W){1'b0}}, value};
        end
    endfunction

    function signed [`SNN_ACC_W-1:0] leak_nonnegative;
        input signed [`SNN_ACC_W-1:0] value;
        input integer shift;
        reg signed [`SNN_ACC_W-1:0] tmp;
        begin
            if (value < 0) begin
                leak_nonnegative = {`SNN_ACC_W{1'b0}};
            end else begin
                tmp = value - (value >>> shift);
                leak_nonnegative = (tmp < 0) ? {`SNN_ACC_W{1'b0}} : tmp;
            end
        end
    endfunction

    function signed [`SNN_LOGIT_W-1:0] sx_logit;
        input signed [`SNN_ACC_W-1:0] value;
        begin
            sx_logit = {{(`SNN_LOGIT_W-`SNN_ACC_W){value[`SNN_ACC_W-1]}}, value};
        end
    endfunction

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            tick_idx <= 9'd0;
            hidden_idx <= 6'd0;
            class_idx <= {`SNN_CLASS_W{1'b0}};
            event_index_r <= 12'd0;
            hidden_spike <= {HIDDEN_N{1'b0}};
            acc <= {`SNN_ACC_W{1'b0}};
            total <= {`SNN_ACC_W{1'b0}};
            event_ready <= 1'b0;
            busy <= 1'b0;
            done <= 1'b0;
            out_valid <= 1'b0;
            pred_class <= CLASS_N - 1;
            logits_sum <= {CLASS_N*`SNN_LOGIT_W{1'b0}};
            argmax_idx <= {`SNN_CLASS_W{1'b0}};
            best_class_reg <= {`SNN_CLASS_W{1'b0}};
            best_logit_reg <= {`SNN_LOGIT_W{1'b0}};
            for (i = 0; i < HIDDEN_N; i = i + 1) begin
                hidden_acc[i] <= {`SNN_ACC_W{1'b0}};
                hidden_mem[i] <= {`SNN_ACC_W{1'b0}};
            end
            for (i = 0; i < CLASS_N; i = i + 1) begin
                out_mem[i] <= {`SNN_ACC_W{1'b0}};
                class_logit[i] <= {`SNN_LOGIT_W{1'b0}};
            end
        end else begin
            done <= 1'b0;

            case (state)
                S_IDLE: begin
                    event_ready <= 1'b0;
                    busy <= 1'b0;
                    out_valid <= 1'b0;
                    if (start) begin
                        tick_idx <= 9'd0;
                        hidden_idx <= 6'd0;
                        class_idx <= {`SNN_CLASS_W{1'b0}};
                        event_index_r <= 12'd0;
                        hidden_spike <= {HIDDEN_N{1'b0}};
                        logits_sum <= {CLASS_N*`SNN_LOGIT_W{1'b0}};
                        pred_class <= CLASS_N - 1;
                        busy <= 1'b1;
                        for (i = 0; i < HIDDEN_N; i = i + 1) begin
                            hidden_mem[i] <= {`SNN_ACC_W{1'b0}};
                        end
                        for (i = 0; i < CLASS_N; i = i + 1) begin
                            out_mem[i] <= {`SNN_ACC_W{1'b0}};
                            class_logit[i] <= {`SNN_LOGIT_W{1'b0}};
                        end
                        state <= S_TICK_INIT;
                    end
                end

                S_TICK_INIT: begin
                    hidden_acc[hidden_idx] <= sx_weight(fc_in_bias[hidden_idx]);
                    if (hidden_idx == HIDDEN_N - 1) begin
                        hidden_idx <= 6'd0;
                        event_ready <= 1'b1;
                        state <= S_WAIT_EVENT;
                    end else begin
                        hidden_idx <= hidden_idx + 1'b1;
                    end
                end

                S_WAIT_EVENT: begin
                    event_ready <= 1'b1;
                    if (event_valid) begin
                        event_index_r <= event_index;
                        hidden_idx <= 6'd0;
                        event_ready <= 1'b0;
                        state <= S_EVENT_FETCH;
                    end else if (tick_done) begin
                        hidden_idx <= 6'd0;
                        event_ready <= 1'b0;
                        state <= S_H_FINISH;
                    end
                end

                S_EVENT_FETCH: begin
                    state <= S_EVENT_APPLY;
                end

                S_EVENT_APPLY: begin
                    hidden_acc[hidden_idx] <= hidden_acc[hidden_idx] +
                                              sx_weight(fc_in_weight_q);
                    if (hidden_idx == HIDDEN_N - 1) begin
                        hidden_idx <= 6'd0;
                        state <= S_WAIT_EVENT;
                    end else begin
                        hidden_idx <= hidden_idx + 1'b1;
                        state <= S_EVENT_FETCH;
                    end
                end

                S_H_FINISH: begin
                    total = hidden_mem[hidden_idx] + hidden_acc[hidden_idx];
                    if (total >= sx_threshold(fc_in_threshold[hidden_idx])) begin
                        hidden_spike[hidden_idx] <= 1'b1;
                        hidden_mem[hidden_idx] <= {`SNN_ACC_W{1'b0}};
                    end else begin
                        hidden_spike[hidden_idx] <= 1'b0;
                        hidden_mem[hidden_idx] <= leak_nonnegative(total, `SNN_HIDDEN_LEAK_SHIFT);
                    end

                    if (hidden_idx == HIDDEN_N - 1) begin
                        class_idx <= {`SNN_CLASS_W{1'b0}};
                        state <= S_O_INIT;
                    end else begin
                        hidden_idx <= hidden_idx + 1'b1;
                    end
                end

                S_O_INIT: begin
                    hidden_idx <= 6'd0;
                    acc <= sx_weight(fc_out_bias[class_idx]);
                    state <= S_O_SCAN;
                end

                S_O_SCAN: begin
                    if (hidden_spike[hidden_idx]) begin
                        acc <= acc + sx_weight(fc_out_weight[class_idx * HIDDEN_N + hidden_idx]);
                    end

                    if (hidden_idx == HIDDEN_N - 1) begin
                        state <= S_O_FINISH;
                    end else begin
                        hidden_idx <= hidden_idx + 1'b1;
                    end
                end

                S_O_FINISH: begin
                    total = out_mem[class_idx] + acc;
                    class_logit[class_idx] <= class_logit[class_idx] + sx_logit(total);

                    if (total >= sx_threshold(fc_out_threshold[class_idx])) begin
                        out_mem[class_idx] <= {`SNN_ACC_W{1'b0}};
                    end else begin
                        out_mem[class_idx] <= leak_nonnegative(total, `SNN_OUT_LEAK_SHIFT);
                    end

                    if (class_idx == CLASS_N - 1) begin
                        state <= S_TICK_DONE;
                    end else begin
                        class_idx <= class_idx + 1'b1;
                        state <= S_O_INIT;
                    end
                end

                S_TICK_DONE: begin
                    if (tick_idx == TOTAL_TICKS - 1) begin
                        state <= S_ARGMAX_INIT;
                    end else begin
                        tick_idx <= tick_idx + 1'b1;
                        hidden_idx <= 6'd0;
                        state <= S_TICK_INIT;
                    end
                end

                S_ARGMAX_INIT: begin
                    argmax_idx <= {{(`SNN_CLASS_W-1){1'b0}}, 1'b1};
                    best_class_reg <= {`SNN_CLASS_W{1'b0}};
                    best_logit_reg <= class_logit[0];
                    state <= S_ARGMAX_SCAN;
                end

                S_ARGMAX_SCAN: begin
                    if (class_logit[argmax_idx] > best_logit_reg) begin
                        best_logit_reg <= class_logit[argmax_idx];
                        best_class_reg <= argmax_idx;
                    end
                    if (argmax_idx == CLASS_N - 1) begin
                        state <= S_ARGMAX_FINISH;
                    end else begin
                        argmax_idx <= argmax_idx + 1'b1;
                    end
                end

                S_ARGMAX_FINISH: begin
                    for (i = 0; i < CLASS_N; i = i + 1) begin
                        logits_sum[i*`SNN_LOGIT_W +: `SNN_LOGIT_W] <= class_logit[i];
                    end
                    pred_class <= best_class_reg;
                    busy <= 1'b0;
                    out_valid <= 1'b1;
                    done <= 1'b1;
                    state <= S_IDLE;
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule
