`timescale 1ns/1ps
module tb_peripherals;
    bit clk, rst = 1;
    always #5 clk = !clk;

    // 千兆 DDR 映射按同一周期的上、下沿直接回接。
    bit [9:0] pattern;
    wire [4:0] rise, fall;
    wire [9:0] decoded;
    rgmii mapping (
        .txd(pattern[7:0]),
        .tx_en(pattern[8]),
        .tx_er(pattern[9]),
        .tx_rise(rise),
        .tx_fall(fall),
        .rx_rise(rise),
        .rx_fall(fall),
        .rxd(decoded[7:0]),
        .rx_dv(decoded[8]),
        .rx_er(decoded[9])
    );

    bit [1:0] ab;
    wire signed [31:0] position;
    wire invalid;
    quadrature encoder (
        .clk(clk),
        .rst(rst),
        .a(ab[1]),
        .b(ab[0]),
        .position(position),
        .invalid(invalid)
    );

    wire wave;
    pwm #(.PERIOD(8)) pulse (
        .clk(clk),
        .rst(rst),
        .duty(32'd2),
        .wave(wave)
    );

    bit wr, rd;
    bit [9:0] addr;
    wire [31:0] result, control;
    wire kick;
    bar_regs registers (
        .clk(clk),
        .rst(rst),
        .read(rd),
        .write(wr),
        .address(addr),
        .byteenable(4'b0101),
        .writedata(32'h12345679),
        .status(32'h11223344),
        .readdata(result),
        .control(control),
        .kick(kick)
    );

    bit valid, ready;
    wire [15:0] tx;
    wire [1:0] keep;
    wire last, tx_valid, overflow;
    stream_loop #(.W(16)) loopback (
        .clk(clk),
        .rst(rst),
        .channel_up(1'b1),
        .rx(16'habcd),
        .rx_keep(2'b11),
        .rx_last(1'b1),
        .rx_valid(valid),
        .tx_ready(ready),
        .tx(tx),
        .tx_keep(keep),
        .tx_last(last),
        .tx_valid(tx_valid),
        .overflow(overflow)
    );

    integer highs;
    initial begin
        for (integer i = 0; i < 1024; i = i + 1) begin
            pattern = i;
            #1;
            if (decoded !== pattern) $fatal(1, "RGMII");
        end
        @(negedge clk);
        rst = 0;
        valid = 1;
        rd = 1;
        ab = 1;
        @(negedge clk);
        if (result !== 32'h46504741) $fatal(1, "BAR signature");
        if ({tx_valid, last, keep, tx} !== 20'hfabcd) $fatal(1, "Aurora");
        rd = 0;
        wr = 1;
        addr = 1;
        ab = 3;
        @(negedge clk);
        if (!overflow || control !== 32'h00340079) $fatal(1, "stall or byte enables");
        valid = 0;
        ready = 1;
        addr = 3;
        ab = 2;
        @(negedge clk);
        if (!kick || tx_valid) $fatal(1, "kick or release");
        wr = 0;
        ab = 0;
        repeat (5) @(negedge clk);
        if (position !== 4 || invalid || kick) $fatal(1, "encoder or kick");
        highs = 0;
        repeat (8) begin
            if (wave) highs = highs + 1;
            @(negedge clk);
        end
        if (highs != 2) $fatal(1, "PWM");
        $display("PASS PERIPHERALS");
        $finish;
    end
endmodule
