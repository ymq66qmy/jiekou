module i2s #(
    parameter W = 32,                       // 每个声道的位数
    parameter DIV = 4                       // 位时钟半周期的系统时钟拍数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic sd_in,                      // 串行音频输入，上升沿采样
    input logic [2*W-1:0] samples,          // 待发送音频，左声道在高半字
    output logic bclk,                      // 音频位时钟
    output logic ws,                        // 声道选择，提前一位切换，低为左声道
    output logic sd_out,                    // 串行音频输出，下降沿更新
    output logic strobe,                    // 接收数据有效，脉冲一拍
    output logic [2*W-1:0] captured         // 接收的左右声道，在strobe时读取
);

    integer timer;      // BCLK 半周期分频计数
    integer bit_index;  // 一帧内从左声道最高位开始计数

    logic [2 * W - 1:0] tx_shift, rx_shift;

    // 下降沿装载或移出发送位，上升沿收集输入；左右声道齐全时更新 captured。
    always_ff @(posedge clk) begin
        strobe <= 0;
        if (rst) begin
            timer <= 0;
            bit_index <= 0;
            bclk <= 1;
            ws <= 0;
            sd_out <= 0;
        end else if (timer != DIV - 1) timer <= timer + 1;
        else begin
            timer <= 0;
            bclk <= !bclk;
            if (bclk) begin

                // 左声道开始时同时锁存两个声道，避免一帧内数据撕裂。
                if (bit_index == 0) begin
                    tx_shift <= samples << 1;
                    sd_out <= samples[2 * W - 1];
                end else begin
                    sd_out <= tx_shift[2 * W - 1];
                    tx_shift <= tx_shift << 1;
                end
                ws <= bit_index >= W - 1 && bit_index < 2 * W - 1;
            end else begin
                rx_shift <= {rx_shift[2 * W - 2:0], sd_in};
                if (bit_index == 2 * W - 1) begin
                    bit_index <= 0;
                    captured <= {rx_shift[2 * W - 2:0], sd_in};
                    strobe <= 1;
                end else bit_index <= bit_index + 1;
            end
        end
    end

endmodule
