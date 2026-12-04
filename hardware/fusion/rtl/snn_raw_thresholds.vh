function [3:0] raw_code;
 input [4:0] feature;
 input signed [15:0] value;
 begin
 raw_code=0;
 case(feature)
 5'd0: begin
 if ($signed(value)>=16'sd55) raw_code=4'd8;
 else if ($signed(value)>=16'sd35) raw_code=4'd9;
 else if ($signed(value)>=16'sd15) raw_code=4'd10;
 else if ($signed(value)<=-16'sd55) raw_code=4'd12;
 else if ($signed(value)<=-16'sd35) raw_code=4'd13;
 else if ($signed(value)<=-16'sd15) raw_code=4'd14;
 end
 5'd1: begin
 if ($signed(value)>=16'sd15) raw_code=4'd8;
 else if ($signed(value)>=16'sd9) raw_code=4'd9;
 else if ($signed(value)>=16'sd4) raw_code=4'd10;
 else if ($signed(value)<=-16'sd13) raw_code=4'd12;
 else if ($signed(value)<=-16'sd7) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd2: begin
 if ($signed(value)>=16'sd107) raw_code=4'd8;
 else if ($signed(value)>=16'sd77) raw_code=4'd9;
 else if ($signed(value)>=16'sd48) raw_code=4'd10;
 else if ($signed(value)<=-16'sd41) raw_code=4'd12;
 else if ($signed(value)<=-16'sd11) raw_code=4'd13;
 else if ($signed(value)<=16'sd18) raw_code=4'd14;
 end
 5'd3: begin
 if ($signed(value)>=16'sd26) raw_code=4'd8;
 else if ($signed(value)>=16'sd16) raw_code=4'd9;
 else if ($signed(value)>=16'sd6) raw_code=4'd10;
 else if ($signed(value)<=-16'sd26) raw_code=4'd12;
 else if ($signed(value)<=-16'sd16) raw_code=4'd13;
 else if ($signed(value)<=-16'sd6) raw_code=4'd14;
 end
 5'd4: begin
 if ($signed(value)>=16'sd8) raw_code=4'd8;
 else if ($signed(value)>=16'sd5) raw_code=4'd9;
 else if ($signed(value)>=16'sd2) raw_code=4'd10;
 else if ($signed(value)<=-16'sd8) raw_code=4'd12;
 else if ($signed(value)<=-16'sd5) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd5: begin
 if ($signed(value)>=16'sd17) raw_code=4'd8;
 else if ($signed(value)>=16'sd10) raw_code=4'd9;
 else if ($signed(value)>=16'sd4) raw_code=4'd10;
 else if ($signed(value)<=-16'sd17) raw_code=4'd12;
 else if ($signed(value)<=-16'sd10) raw_code=4'd13;
 else if ($signed(value)<=-16'sd4) raw_code=4'd14;
 end
 5'd6: begin
 if ($signed(value)>=16'sd5) raw_code=4'd8;
 else if ($signed(value)>=16'sd3) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd5) raw_code=4'd12;
 else if ($signed(value)<=-16'sd3) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd7: begin
 if ($signed(value)>=16'sd24) raw_code=4'd8;
 else if ($signed(value)>=16'sd14) raw_code=4'd9;
 else if ($signed(value)>=16'sd5) raw_code=4'd10;
 else if ($signed(value)<=-16'sd24) raw_code=4'd12;
 else if ($signed(value)<=-16'sd14) raw_code=4'd13;
 else if ($signed(value)<=-16'sd5) raw_code=4'd14;
 end
 5'd8: begin
 if ($signed(value)>=16'sd7) raw_code=4'd8;
 else if ($signed(value)>=16'sd4) raw_code=4'd9;
 else if ($signed(value)>=16'sd2) raw_code=4'd10;
 else if ($signed(value)<=-16'sd7) raw_code=4'd12;
 else if ($signed(value)<=-16'sd4) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd9: begin
 if ($signed(value)>=16'sd11) raw_code=4'd8;
 else if ($signed(value)>=16'sd6) raw_code=4'd9;
 else if ($signed(value)>=16'sd3) raw_code=4'd10;
 else if ($signed(value)<=-16'sd11) raw_code=4'd12;
 else if ($signed(value)<=-16'sd6) raw_code=4'd13;
 else if ($signed(value)<=-16'sd3) raw_code=4'd14;
 end
 5'd10: begin
 if ($signed(value)>=16'sd4) raw_code=4'd8;
 else if ($signed(value)>=16'sd2) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd4) raw_code=4'd12;
 else if ($signed(value)<=-16'sd2) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd11: begin
 if ($signed(value)>=16'sd11) raw_code=4'd8;
 else if ($signed(value)>=16'sd7) raw_code=4'd9;
 else if ($signed(value)>=16'sd3) raw_code=4'd10;
 else if ($signed(value)<=-16'sd11) raw_code=4'd12;
 else if ($signed(value)<=-16'sd7) raw_code=4'd13;
 else if ($signed(value)<=-16'sd3) raw_code=4'd14;
 end
 5'd12: begin
 if ($signed(value)>=16'sd3) raw_code=4'd8;
 else if ($signed(value)>=16'sd2) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd3) raw_code=4'd12;
 else if ($signed(value)<=-16'sd2) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd13: begin
 if ($signed(value)>=16'sd8) raw_code=4'd8;
 else if ($signed(value)>=16'sd5) raw_code=4'd9;
 else if ($signed(value)>=16'sd2) raw_code=4'd10;
 else if ($signed(value)<=-16'sd8) raw_code=4'd12;
 else if ($signed(value)<=-16'sd5) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd14: begin
 if ($signed(value)>=16'sd3) raw_code=4'd8;
 else if ($signed(value)>=16'sd2) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd3) raw_code=4'd12;
 else if ($signed(value)<=-16'sd2) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd15: begin
 if ($signed(value)>=16'sd14) raw_code=4'd8;
 else if ($signed(value)>=16'sd8) raw_code=4'd9;
 else if ($signed(value)>=16'sd3) raw_code=4'd10;
 else if ($signed(value)<=-16'sd14) raw_code=4'd12;
 else if ($signed(value)<=-16'sd8) raw_code=4'd13;
 else if ($signed(value)<=-16'sd3) raw_code=4'd14;
 end
 5'd16: begin
 if ($signed(value)>=16'sd3) raw_code=4'd8;
 else if ($signed(value)>=16'sd2) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd3) raw_code=4'd12;
 else if ($signed(value)<=-16'sd2) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd17: begin
 if ($signed(value)>=16'sd9) raw_code=4'd8;
 else if ($signed(value)>=16'sd5) raw_code=4'd9;
 else if ($signed(value)>=16'sd2) raw_code=4'd10;
 else if ($signed(value)<=-16'sd9) raw_code=4'd12;
 else if ($signed(value)<=-16'sd5) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd18: begin
 if ($signed(value)>=16'sd3) raw_code=4'd8;
 else if ($signed(value)>=16'sd2) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd3) raw_code=4'd12;
 else if ($signed(value)<=-16'sd2) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd19: begin
 if ($signed(value)>=16'sd11) raw_code=4'd8;
 else if ($signed(value)>=16'sd6) raw_code=4'd9;
 else if ($signed(value)>=16'sd3) raw_code=4'd10;
 else if ($signed(value)<=-16'sd11) raw_code=4'd12;
 else if ($signed(value)<=-16'sd6) raw_code=4'd13;
 else if ($signed(value)<=-16'sd3) raw_code=4'd14;
 end
 5'd20: begin
 if ($signed(value)>=16'sd3) raw_code=4'd8;
 else if ($signed(value)>=16'sd2) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd3) raw_code=4'd12;
 else if ($signed(value)<=-16'sd2) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd21: begin
 if ($signed(value)>=16'sd8) raw_code=4'd8;
 else if ($signed(value)>=16'sd5) raw_code=4'd9;
 else if ($signed(value)>=16'sd2) raw_code=4'd10;
 else if ($signed(value)<=-16'sd8) raw_code=4'd12;
 else if ($signed(value)<=-16'sd5) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd22: begin
 if ($signed(value)>=16'sd3) raw_code=4'd8;
 else if ($signed(value)>=16'sd2) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd3) raw_code=4'd12;
 else if ($signed(value)<=-16'sd2) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd23: begin
 if ($signed(value)>=16'sd8) raw_code=4'd8;
 else if ($signed(value)>=16'sd5) raw_code=4'd9;
 else if ($signed(value)>=16'sd2) raw_code=4'd10;
 else if ($signed(value)<=-16'sd8) raw_code=4'd12;
 else if ($signed(value)<=-16'sd5) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd24: begin
 if ($signed(value)>=16'sd2) raw_code=4'd8;
 else if ($signed(value)>=16'sd1) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd2) raw_code=4'd12;
 else if ($signed(value)<=-16'sd1) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 5'd25: begin
 if ($signed(value)>=16'sd6) raw_code=4'd8;
 else if ($signed(value)>=16'sd3) raw_code=4'd9;
 else if ($signed(value)>=16'sd2) raw_code=4'd10;
 else if ($signed(value)<=-16'sd6) raw_code=4'd12;
 else if ($signed(value)<=-16'sd3) raw_code=4'd13;
 else if ($signed(value)<=-16'sd2) raw_code=4'd14;
 end
 5'd26: begin
 if ($signed(value)>=16'sd2) raw_code=4'd8;
 else if ($signed(value)>=16'sd1) raw_code=4'd9;
 else if ($signed(value)>=16'sd1) raw_code=4'd10;
 else if ($signed(value)<=-16'sd2) raw_code=4'd12;
 else if ($signed(value)<=-16'sd1) raw_code=4'd13;
 else if ($signed(value)<=-16'sd1) raw_code=4'd14;
 end
 default: raw_code=0;
 endcase
 end
endfunction
