`timescale 1ns/1ps
// 由 ModelSim 加载 Vivado 提供的 IBUFDS、OBUFDS 与 glbl。
module tb_lvds;
    bit data;
    wire p, n, decoded;

    lvds pair (
        .rx_p(p),
        .rx_n(n),
        .tx_data(data),
        .tx_p(p),
        .tx_n(n),
        .rx_data(decoded)
    );

    initial begin
        #200;
        repeat (4) begin
            data = !data;
            #10;
            if ({p, n, decoded} !== {data, !data, data}) $fatal(1, "LVDS");
        end
        $display("PASS LVDS");
        $finish;
    end
endmodule
