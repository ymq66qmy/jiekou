module lvds (
    input wire rx_p,                        // 差分输入正端
    input wire rx_n,                        // 差分输入负端
    input wire tx_data,                     // 送入差分缓冲器的单端数据
    output wire tx_p,                       // 差分输出正端
    output wire tx_n,                       // 差分输出负端
    output wire rx_data                     // 接收转换后的单端数据
);

    // 使用 Xilinx 7 系列差分缓冲原语，电平标准和引脚在 XDC 中配置。
    IBUFDS ib (
        .I(rx_p),
        .IB(rx_n),
        .O(rx_data)
    );

    OBUFDS ob (
        .I(tx_data),
        .O(tx_p),
        .OB(tx_n)
    );

endmodule
