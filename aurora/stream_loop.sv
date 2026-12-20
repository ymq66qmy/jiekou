module stream_loop #(
    parameter W = 64                        // 数据总线位宽，须为8的倍数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic channel_up,                 // 链路已建立
    input logic [W-1:0] rx,                 // 来自 Aurora 的接收数据
    input logic [W/8-1:0] rx_keep,          // 接收字节有效掩码
    input logic rx_last,                    // 接收帧尾
    input logic rx_valid,                   // 接收数据有效
    input logic tx_ready,                   // 发送端可接受数据
    output logic [W-1:0] tx,                // 回送至 Aurora 的数据
    output logic [W/8-1:0] tx_keep,         // 发送字节有效掩码
    output logic tx_last,                   // 发送帧尾
    output logic tx_valid,                  // 发送数据有效
    output logic overflow                   // 缓存阻塞时丢数，锁存至复位或掉线
);

    // 单拍缓存，发送阻塞时保持当前数据；此时新到的数据会丢失。
    always_ff @(posedge clk) begin
        if (rst || !channel_up) begin
            tx_valid <= 0;
            overflow <= 0;
        end else if (tx_ready || !tx_valid) begin
            tx_valid <= rx_valid;
            tx <= rx;
            tx_keep <= rx_keep;
            tx_last <= rx_last;
        end else if (rx_valid) overflow <= 1;
    end

endmodule
