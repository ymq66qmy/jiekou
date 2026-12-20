`timescale 1ns/1ps
module tb_dual;
    bit clk, rst = 1;
    always #5 clk = !clk;
    wire a_cs, a_sck, a_tx, a_rx, a_ok;
    wire b_cs, b_sck, b_tx, b_rx, b_ok;
    wire done;
    wire [2:0] error;
    wire [31:0] result;

    can_chip #(0) a (
        .cs_n(a_cs),
        .sck(a_sck),
        .mosi(a_tx),
        .miso(a_rx),
        .verified(a_ok)
    );
    can_chip #(1) b (
        .cs_n(b_cs),
        .sck(b_sck),
        .mosi(b_tx),
        .miso(b_rx),
        .verified(b_ok)
    );

    canopen_dual #(.AUTO_CONFIG(1)) dut (
        .clk(clk),
        .rst(rst),
        .a_online(),
        .a_fault(),
        .a_cs_n(a_cs),
        .a_sck(a_sck),
        .a_mosi(a_tx),
        .a_miso(a_rx),
        .b_online(),
        .b_fault(),
        .b_cs_n(b_cs),
        .b_sck(b_sck),
        .b_mosi(b_tx),
        .b_miso(b_rx),
        .control_word(),
        .status_word(),
        .mode(),
        .target(),
        .actual(),
        .nmt(),
        .start(1'b0),
        .node(7'd2),
        .obj(16'b0),
        .sub(8'b0),
        .size(3'b0),
        .value(32'b0),
        .busy(),
        .done(done),
        .error(error),
        .result(result)
    );

    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        wait (done);
        if (error !== 0 || result !== 'h27 || !b_ok) $fatal(1, "client");
        wait (a_ok);
        $display("PASS DUAL CAN");
        $finish;
    end
    initial #2000000 $fatal(1, "timeout");
endmodule
