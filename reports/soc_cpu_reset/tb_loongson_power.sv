`timescale 1ns/1ps
module tb_loongson_power;
    reg clk=0, rst_n=0, start=0, input_pending=0;
    reg cpu_clk_force=0, ddr_clk_force=0;
    always #5 clk=~clk;
    always #15.3 cpu_clk_force=~cpu_clk_force;
    always #2.5 ddr_clk_force=~ddr_clk_force;

    reg [143:0] frame_codes=0;
    wire [3:0] bridge_state=start ? 4'd7 : 4'd0;
    reg [7:0] switch_fpga=0;
    reg [3:0] btn_key_row=0;
    reg [1:0] btn_step_fpga=0;
    reg lcd_t_pen_int=1, sensor_rx=1;
    tri [15:0] ddr3_dq;
    wire [12:0] ddr3_addr;
    wire [2:0] ddr3_ba;
    wire ddr3_ras_n, ddr3_cas_n, ddr3_we_n, ddr3_odt, ddr3_reset_n;
    wire ddr3_cke;
    wire [1:0] ddr3_dm;
    tri [1:0] ddr3_dqs_p, ddr3_dqs_n;
    wire ddr3_ck_p, ddr3_ck_n;
    wire [15:0] led;
    wire [1:0] led_rg0, led_rg1;
    wire [7:0] num_csn;
    wire [6:0] num_a_g;
    wire [3:0] btn_key_col;
    tri UART_RX, UART_TX, SPI_MISO, SPI_MOSI;
    wire SPI_CLK, SPI_CS;
    wire lcd_rst_n, lcd_cs_n, lcd_rs, lcd_wr_n, lcd_rd_n, lcd_bl;
    tri [15:0] lcd_data;
    wire lcd_t_mosi_sda, lcd_t_clk_scl, lcd_t_cs_rst_n, sensor_tx;

    soc_gate_top dut(
        .resetn_fpga(rst_n), .clk(clk),
        .ddr3_dq(ddr3_dq), .ddr3_addr(ddr3_addr), .ddr3_ba(ddr3_ba),
        .ddr3_ras_n(ddr3_ras_n), .ddr3_cas_n(ddr3_cas_n), .ddr3_we_n(ddr3_we_n),
        .ddr3_odt(ddr3_odt), .ddr3_reset_n(ddr3_reset_n), .ddr3_cke(ddr3_cke),
        .ddr3_dm(ddr3_dm), .ddr3_dqs_p(ddr3_dqs_p), .ddr3_dqs_n(ddr3_dqs_n),
        .ddr3_ck_p(ddr3_ck_p), .ddr3_ck_n(ddr3_ck_n), .led(led), .led_rg0(led_rg0),
        .led_rg1(led_rg1), .num_csn(num_csn), .num_a_g(num_a_g),
        .switch_fpga(switch_fpga), .btn_key_col(btn_key_col), .btn_key_row(btn_key_row),
        .btn_step_fpga(btn_step_fpga), .UART_RX(UART_RX), .UART_TX(UART_TX),
        .SPI_CLK(SPI_CLK), .SPI_CS(SPI_CS), .SPI_MISO(SPI_MISO), .SPI_MOSI(SPI_MOSI),
        .lcd_rst_n(lcd_rst_n), .lcd_cs_n(lcd_cs_n), .lcd_rs(lcd_rs),
        .lcd_wr_n(lcd_wr_n), .lcd_rd_n(lcd_rd_n), .lcd_bl(lcd_bl), .lcd_data(lcd_data),
        .lcd_t_pen_int(lcd_t_pen_int), .lcd_t_mosi_sda(lcd_t_mosi_sda),
        .lcd_t_clk_scl(lcd_t_clk_scl), .lcd_t_cs_rst_n(lcd_t_cs_rst_n),
        .sensor_rx(sensor_rx), .sensor_tx(sensor_tx));

    reg [143:0] codes [0:63];
    reg [39:0] expected [0:4];
    integer case_index, case_id, frame_index, class_index, expected_class, watchdog=0;
    string vector_dir="<original_workspace>/fpga/nscscc-team/run_vivado/power_est/vectors";
    string stem;

    initial begin
        $timeformat(-9,0,"",0);
        if($value$plusargs("VECTORS=%s",vector_dir)) begin end
        force glbl.JTAG_TCK_GLBL=1'b0;
        force glbl.JTAG_TDI_GLBL=1'b0;
        force glbl.JTAG_TMS_GLBL=1'b1;
        force glbl.JTAG_TRST_GLBL=1'b1;
        force glbl.JTAG_CAPTURE_GLBL=1'b0;
        force glbl.JTAG_RESET_GLBL=1'b1;
        force glbl.JTAG_SHIFT_GLBL=1'b0;
        force glbl.JTAG_UPDATE_GLBL=1'b0;
        force glbl.JTAG_RUNTEST_GLBL=1'b0;
        force dut.sys_clk=clk;
        force dut.cpu_clk=cpu_clk_force;
        force dut.ddr_clk_ref=ddr_clk_force;
        force dut.resetn_vio=1'b1;
        force dut.switch_vio=8'h00;
        force dut.btn_step_vio=2'b00;
        force dut.pll_locked=1'b1;
        force dut.pll_locked_ddr=1'b1;
        force dut.sys_resetn=rst_n;
        force dut.cpu_resetn=1'b0;
        force dut.confreg_resetn=rst_n;
        force dut.ddr3_dq=16'h0000;
        force dut.ddr3_dqs_p=2'b00;
        force dut.ddr3_dqs_n=2'b11;
        force dut.UART_RX=1'b1;
        force dut.UART_TX=1'b1;
        force dut.SPI_MISO=1'b0;
        force dut.SPI_MOSI=1'b0;
        force dut.lcd_data=16'h0000;
        force dut.snn_abort=1'b0;
        force dut.snn_start=1'b0;
        force dut.u_snn_soc_bridge.Q=bridge_state;
        force dut.u_snn_soc_bridge.u_snn_top.pending_valid=input_pending;
        force dut.u_snn_soc_bridge.pending_codes=frame_codes[103:0];
        force dut.u_snn_soc_bridge.u_snn_top.pending_codes=frame_codes[143:112];
        repeat(24) @(negedge clk);
        rst_n=1;
        for(case_index=0;case_index<10;case_index=case_index+1) begin
            case(case_index)
                0: case_id=0;
                1: case_id=4;
                2: case_id=8;
                3: case_id=12;
                4: case_id=16;
                5: case_id=24;
                6: case_id=32;
                7: case_id=40;
                8: case_id=46;
                9: case_id=47;
            endcase
            stem=$sformatf("%s/case_%02d",vector_dir,case_id);
            $readmemh({stem,".codes.mem"},codes);
            $readmemh({stem,".logits.mem"},expected);
            watchdog=0;
            $display("POWER_CASE_START sample=%0d/10 case=%0d time_ns=%0t",case_index+1,case_id,$time);
            @(negedge clk); start=1;
            @(negedge clk); start=0;
            @(negedge clk); input_pending=1;
            for(frame_index=0;frame_index<64;frame_index=frame_index+1) begin
                frame_codes=codes[frame_index];
                @(posedge clk);
                while(dut.u_snn_soc_bridge.u_snn_top.frame_start!==1'b1) @(posedge clk);
                @(negedge clk);
            end
            input_pending=0;
            wait(dut.u_snn_soc_bridge.u_snn_top.core_done);
            @(negedge clk);
            expected_class=0;
            for(class_index=0;class_index<5;class_index=class_index+1) begin
                if(dut.snn_logits_sum[class_index*40+:40]!==expected[class_index])
                    $fatal(1,"power netlist logits case=%0d class=%0d expected=%h got=%h",case_id,class_index,
                           expected[class_index],dut.snn_logits_sum[class_index*40+:40]);
                $display("POWER_SCORE_PASS sample=%0d case=%0d class=%0d expected=%0d actual=%0d",
                         case_index+1,case_id,class_index,$signed(expected[class_index]),
                         $signed(dut.snn_logits_sum[class_index*40+:40]));
                if($signed(expected[class_index])>$signed(expected[expected_class])) expected_class=class_index;
            end
            if(dut.snn_class!==expected_class[2:0])
                $fatal(1,"power netlist status case=%0d",case_id);
            $display("POWER_CASE_PASS sample=%0d/10 case=%0d clocks_observed=%0d pred=%0d logits_bit_exact=1",
                     case_index+1,case_id,watchdog,dut.snn_class);
            repeat(4) @(negedge clk);
        end
        $display("POWER_ACTIVE_PASS cases=10 scores=50 resets=1 cpu_held_reset=1 sdf=0");
        $finish;
    end

    always @(posedge clk) if(rst_n) begin
        watchdog=watchdog+1;
        if(watchdog>2000) $fatal(1,"power netlist watchdog case=%0d",case_id);
    end
endmodule
