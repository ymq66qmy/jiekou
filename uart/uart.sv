module uart #(
    parameter CLK = 50000000,               // 系统时钟频率，Hz
    parameter BAUD = 115200,                // 串口波特率
    parameter GAP_BITS = 35                 // 判定帧间空闲的位数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic start,                      // 空闲时拉高一拍，开始传输
    input logic [15:0] length,              // 本次传输字节数
    input logic [7:0] data,                 // 待发送字节
    input logic valid,                      // 输入数据有效
    output logic ready,                     // 可接收下一个输入
    output logic tx,                        // 串口发送，空闲高
    output logic done,                      // 传输结束，脉冲一拍
    input logic rx,                         // 串口接收，空闲高
    output logic [7:0] received,            // 本次收到的字节
    output logic strobe,                    // 接收数据有效，脉冲一拍
    output logic frame_error,               // 停止位错误，脉冲一拍
    output logic idle,                      // 检测到帧间空闲，脉冲一拍
    output logic [15:0] count,              // 上一帧有效字节数，idle时读取
    output logic overflow                   // 接收计数超过65535，计数饱和
);

    localparam D = (CLK + BAUD / 2) / BAUD;

    integer tx_timer;    // 发送位剩余拍数
    integer rx_timer;    // 距离下一次采样的拍数
    integer idle_timer;  // 停止位中点之后累计的空闲拍数

    logic [15:0] tx_remaining, rx_count;
    logic [9:0] tx_shift;
    logic [3:0] tx_bits_left;
    logic [3:0] rx_bit_index;  // 0 等待，1 起始位，2～9 数据位，10 停止位
    logic [7:0] rx_shift;
    // 前级只用于同步，所有接收逻辑使用第二级输出。
    logic rx_meta, rx_sync;

    assign ready = tx_remaining != 0 && tx_bits_left == 0;
    assign tx = tx_bits_left == 0 ? 1'b1 : tx_shift[0];

    // 将起始位、数据和停止位装入移位寄存器，每 D 拍移出一位。
    always_ff @(posedge clk) begin
        done <= 0;
        if (rst) begin
            tx_remaining <= 0;
            tx_bits_left <= 0;
            tx_timer <= 0;
        end else if (tx_bits_left != 0) begin
            if (tx_timer == 0) begin
                tx_bits_left <= tx_bits_left - 1;
                tx_shift <= tx_shift >> 1;
                tx_timer <= D - 1;
                if (tx_bits_left == 1 && tx_remaining == 0) done <= 1;
            end else tx_timer <= tx_timer - 1;
        end else if (ready && valid) begin
            tx_shift <= {1'b1, data, 1'b0};
            tx_bits_left <= 10;
            tx_remaining <= tx_remaining - 1;
            tx_timer <= D - 1;
        end else if (start && tx_remaining == 0) tx_remaining <= length;
    end

    // 两级同步后在各位中点采样。停止位正确时计数，空闲超时后锁存帧长。
    always_ff @(posedge clk) begin
        rx_meta <= rx;
        rx_sync <= rx_meta;
        strobe <= 0;
        idle <= 0;
        frame_error <= 0;
        if (rst) begin
            rx_meta <= 1;
            rx_sync <= 1;
            rx_bit_index <= 0;
            rx_count <= 0;
            idle_timer <= 0;
            overflow <= 0;
            count <= 0;
        end else if (rx_bit_index == 0) begin
            if (!rx_sync) begin
                rx_bit_index <= 1;
                rx_timer <= D / 2 - 1;
                idle_timer <= 0;
            end else if (rx_count != 0) begin

                // 空闲达到阈值后只报告一次，直到收到下一帧。
                if (idle_timer == GAP_BITS * D - 1) begin
                    count <= rx_count;
                    idle <= 1;
                    rx_count <= 0;
                    idle_timer <= 0;
                end else idle_timer <= idle_timer + 1;
            end
        end else if (rx_timer != 0) rx_timer <= rx_timer - 1;
        else begin
            rx_timer <= D - 1;
            rx_bit_index <= rx_bit_index + 1;
            if (rx_bit_index == 1 && rx_sync) rx_bit_index <= 0;
            if (rx_bit_index >= 2 && rx_bit_index <= 9) rx_shift <= {rx_sync, rx_shift[7:1]};

            // 第10个采样点为停止位，帧错误时不提交数据。
            if (rx_bit_index == 10) begin
                rx_bit_index <= 0;
                if (!rx_sync) frame_error <= 1;
                else begin
                    strobe <= 1;
                    received <= rx_shift;
                    if (rx_count == 0) overflow <= 0;
                    if (rx_count == 65535) overflow <= 1;
                    else rx_count <= rx_count + 1;
                end
            end
        end
    end

endmodule
