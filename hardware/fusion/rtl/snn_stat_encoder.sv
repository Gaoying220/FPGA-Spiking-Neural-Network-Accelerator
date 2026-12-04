`timescale 1ns/1ps
module snn_stat_encoder (
    input wire clk,rst_n,clear,start,
    input wire signed [15:0] global_x,global_y,global_z,
    input wire [1247:0] sensor_data,
    output reg done,
    output reg [103:0] codes,
    output reg [15:0] normal_total
);
    localparam IDLE=0,SCAN=1,TOTALS=2,PREPARE=3,CROSS=4,DIFFERENCE=5,
               THRESHOLD=6,MULTIPLY=7,FINAL_MULTIPLY=8,DECIDE=9,NEXT=10;
    localparam VALUE=0,RATIO=1,MU=2;
    reg [3:0] state;
    reg [1247:0] scan_data;
    reg [5:0] point;
    reg signed [15:0] force_x,force_y,force_z;
    reg [15:0] normal_sum,tangent_sum,region_normal[0:3],region_tangent[0:3];
    reg [15:0] global_normal,previous_normal;
    reg [17:0] global_tangent,global_magnitude,previous_tangent,previous_magnitude;
    reg previous_valid;
    reg [5:0] feature;
    reg [2:0] candidate;
    reg [1:0] kind;
    reg signed [26:0] numerator,previous_numerator;
    reg [17:0] denominator,previous_denominator;
    reg signed [17:0] threshold;
    reg signed [45:0] cross_a,cross_b,mu_difference;
    reg signed [35:0] threshold_product;
    reg signed [53:0] compare_lhs,compare_rhs;
    integer region;
`include "snn_feature_thresholds.vh"
    function [7:0] abs8;
        input [7:0] value;
        begin abs8=value[7] ? (~value+8'd1) : value;end
    endfunction
    function [15:0] abs16;
        input [15:0] value;
        begin abs16=value[15] ? (~value+16'd1) : value;end
    endfunction
    function [17:0] distance;
        input [17:0] current,previous;
        begin distance=current>=previous ? current-previous : previous-current;end
    endfunction
    function [1:0] taxel_region;
        input [5:0] index;
        begin
            case(index)
                0,1,2,3,5,6,7,8,14,15,16:taxel_region=0;
                4,9,10,11,12,13,17,18,19,20,21,25,26,27:taxel_region=1;
                22,23,24,30,34,35,41,42,43,44,48,49,50,51:taxel_region=2;
                default:taxel_region=3;
            endcase
        end
    endfunction
    task value_feature;
        input signed [26:0] value;
        begin kind<=VALUE;numerator<=value;denominator<=1;end
    endtask
    task ratio_feature;
        input signed [26:0] value;
        input [17:0] divisor;
        begin kind<=RATIO;numerator<=value;denominator<=divisor;end
    endtask
    wire [7:0] point_x=abs8(scan_data[7:0]);
    wire [7:0] point_y=abs8(scan_data[15:8]);
    wire [7:0] point_z=abs8(scan_data[23:16]);
    wire [1:0] selected_region=taxel_region(point);
    wire candidate_negative=candidate>=3;
    wire [1:0] candidate_phase=candidate_negative ? candidate-3 : candidate;
    wire comparison_match=candidate_negative ? compare_lhs<=compare_rhs : compare_lhs>=compare_rhs;
    always @(posedge clk) begin
        if(!rst_n || clear) begin
            state<=IDLE;done<=0;codes<=0;normal_total<=0;
            scan_data<=0;point<=0;force_x<=0;force_y<=0;force_z<=0;
            normal_sum<=0;tangent_sum<=0;global_normal<=0;global_tangent<=0;global_magnitude<=0;
            previous_normal<=0;previous_tangent<=0;previous_magnitude<=0;previous_valid<=0;
            feature<=0;candidate<=0;kind<=VALUE;numerator<=0;denominator<=1;
            previous_numerator<=0;previous_denominator<=1;threshold<=0;
            cross_a<=0;cross_b<=0;mu_difference<=0;threshold_product<=0;compare_lhs<=0;compare_rhs<=0;
            for(region=0;region<4;region=region+1) begin region_normal[region]<=0;region_tangent[region]<=0;end
        end else begin
            done<=0;
            case(state)
                IDLE:if(start) begin
                    scan_data<=sensor_data;force_x<=global_x;force_y<=global_y;force_z<=global_z;
                    point<=0;normal_sum<=0;tangent_sum<=0;codes<=0;
                    for(region=0;region<4;region=region+1) begin region_normal[region]<=0;region_tangent[region]<=0;end
                    state<=SCAN;
                end
                SCAN:begin
                    normal_sum<=normal_sum+{8'd0,point_z};
                    tangent_sum<=tangent_sum+{8'd0,point_x}+{8'd0,point_y};
                    region_normal[selected_region]<=region_normal[selected_region]+{8'd0,point_z};
                    region_tangent[selected_region]<=region_tangent[selected_region]+{8'd0,point_x}+{8'd0,point_y};
                    scan_data<={24'd0,scan_data[1247:24]};
                    if(point==51) state<=TOTALS;else point<=point+1'b1;
                end
                TOTALS:begin
                    global_normal<=abs16(force_z);
                    global_tangent<={2'd0,abs16(force_x)}+{2'd0,abs16(force_y)};
                    global_magnitude<={2'd0,abs16(force_x)}+{2'd0,abs16(force_y)}+{2'd0,abs16(force_z)};
                    normal_total<=normal_sum;feature<=0;state<=PREPARE;
                end
                PREPARE:begin
                    candidate<=0;
                    case(feature)
                        0:ratio_feature($signed({9'd0,global_tangent}),{2'd0,global_normal}+18'd1);
                        1:ratio_feature($signed({11'd0,tangent_sum}),{2'd0,normal_sum}+18'd1);
                        2:ratio_feature({{11{force_x[15]}},force_x},global_magnitude+18'd1);
                        3:ratio_feature({{11{force_y[15]}},force_y},global_magnitude+18'd1);
                        4:ratio_feature({{11{force_z[15]}},force_z},global_magnitude+18'd1);
                        5:ratio_feature($signed({9'd0,global_tangent}),global_magnitude+18'd1);
                        6:if(previous_valid) ratio_feature($signed({9'd0,distance({2'd0,global_normal},{2'd0,previous_normal})}),{2'd0,global_normal}+18'd1);else value_feature(0);
                        7:if(previous_valid) ratio_feature($signed({9'd0,distance(global_tangent,previous_tangent)}),global_tangent+18'd1);else value_feature(0);
                        8:if(previous_valid) ratio_feature($signed({9'd0,distance(global_magnitude,previous_magnitude)}),global_magnitude+18'd1);else value_feature(0);
                        9:if(previous_valid) begin
                            kind<=MU;numerator<=$signed({9'd0,global_tangent});denominator<={2'd0,global_normal}+18'd1;
                            previous_numerator<=$signed({9'd0,previous_tangent});previous_denominator<={2'd0,previous_normal}+18'd1;
                        end else value_feature(0);
                        10:ratio_feature($signed({11'd0,normal_sum}),{2'd0,global_normal}+18'd1);
                        11:ratio_feature($signed({11'd0,tangent_sum}),global_tangent+18'd1);
                        12:ratio_feature($signed({11'd0,normal_sum}),global_magnitude+18'd1);
                        13:value_feature(global_magnitude>1 ? 27'sd256 : 27'sd0);
                        14:value_feature($signed({3'd0,global_normal,8'd0}));
                        15:value_feature($signed({1'd0,global_tangent,8'd0}));
                        16:value_feature($signed({1'd0,global_magnitude,8'd0}));
                        17:value_feature($signed({3'd0,normal_sum,8'd0}));
                        18:value_feature($signed({3'd0,region_normal[0],8'd0}));
                        19:value_feature($signed({3'd0,region_tangent[0],8'd0}));
                        20:value_feature($signed({3'd0,region_normal[1],8'd0}));
                        21:value_feature($signed({3'd0,region_tangent[1],8'd0}));
                        22:value_feature($signed({3'd0,region_normal[2],8'd0}));
                        23:value_feature($signed({3'd0,region_tangent[2],8'd0}));
                        24:value_feature($signed({3'd0,region_normal[3],8'd0}));
                        25:value_feature($signed({3'd0,region_tangent[3],8'd0}));
                        default:value_feature(0);
                    endcase
                    state<=feature==9 && previous_valid ? CROSS : THRESHOLD;
                end
                CROSS:begin
                    cross_a<=numerator*$signed({1'b0,previous_denominator});
                    cross_b<=previous_numerator*$signed({1'b0,denominator});state<=DIFFERENCE;
                end
                DIFFERENCE:begin
                    mu_difference<=cross_a>=cross_b ? cross_a-cross_b : cross_b-cross_a;state<=THRESHOLD;
                end
                THRESHOLD:begin
                    if(candidate_negative) threshold<=fpga_neg_thr(feature,2'd3-candidate_phase);
                    else threshold<=fpga_pos_thr(feature,2'd3-candidate_phase);
                    state<=MULTIPLY;
                end
                MULTIPLY:begin
                    if(kind==VALUE) begin compare_lhs<=numerator;compare_rhs<=threshold;state<=DECIDE;end
                    else if(kind==RATIO) begin
                        compare_lhs<=$signed(numerator)<<<8;
                        compare_rhs<=threshold*$signed({1'b0,denominator});state<=DECIDE;
                    end else begin
                        compare_lhs<=$signed(mu_difference)<<<8;
                        threshold_product<=threshold*$signed({1'b0,denominator});state<=FINAL_MULTIPLY;
                    end
                end
                FINAL_MULTIPLY:begin
                    compare_rhs<=threshold_product*$signed({1'b0,previous_denominator});state<=DECIDE;
                end
                DECIDE:begin
                    if(comparison_match) begin
                        codes[feature*4+:4]<={1'b1,candidate_negative,candidate_phase};state<=NEXT;
                    end else if(candidate==5 || (kind==MU && candidate==2)) state<=NEXT;
                    else begin candidate<=candidate+1'b1;state<=THRESHOLD;end
                end
                NEXT:begin
                    if(feature==25) begin
                        previous_normal<=global_normal;previous_tangent<=global_tangent;
                        previous_magnitude<=global_magnitude;previous_valid<=1;done<=1;state<=IDLE;
                    end else begin feature<=feature+1'b1;state<=PREPARE;end
                end
                default:state<=IDLE;
            endcase
        end
    end
endmodule
