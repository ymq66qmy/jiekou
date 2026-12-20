module rgmii (
    input wire [7:0] txd,                   // MAC发送字节
    input wire tx_en,                       // 发送有效
    input wire tx_er,                       // 发送错误
    output wire [4:0] tx_rise,              // 上升沿发送控制位与低半字节
    output wire [4:0] tx_fall,              // 下降沿发送控制位与高半字节
    input wire [4:0] rx_rise,               // 上升沿采集的控制位与低半字节
    input wire [4:0] rx_fall,               // 下降沿采集的控制位与高半字节
    output wire [7:0] rxd,                  // 还原的接收字节
    output wire rx_dv,                      // 接收有效
    output wire rx_er                       // 接收错误
);

    // 连接专用 DDR 输出寄存器，下降沿控制位编码为使能与错误的异或。
    assign tx_rise = {tx_en, txd[3:0]};
    assign tx_fall = {tx_en^tx_er, txd[7:4]};

    // 输入 DDR 两个边沿须对齐到同一字节，再恢复数据和错误标志。
    assign rxd = {rx_fall[3:0], rx_rise[3:0]};
    assign rx_dv = rx_rise[4];
    assign rx_er = rx_rise[4]^rx_fall[4];

endmodule
