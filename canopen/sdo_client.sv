module sdo_client #(
    parameter TIMEOUT = 25000000            // 发送交付后等待应答的最大拍数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic start,                      // 启动一笔SDO请求
    input logic [6:0] node,                 // 目标节点号1至127
    input logic [15:0] obj,                 // 对象索引
    input logic [7:0] sub,                  // 子索引
    input logic [2:0] size,                 // 0读，1至4写入字节数
    input logic [31:0] value,               // 写入数据，低字节有效
    output logic busy,                      // 客户端正在等待
    output logic done,                      // 请求结束脉冲
    output logic [2:0] error,               // 0成功，1参数，2超时，3终止，4命令错误
    output logic [31:0] result,             // 读回值或SDO终止码
    input logic rx_valid,                   // 输入帧有效，保持至握手
    output logic rx_ready,                  // 可接收一帧
    input logic [10:0] rx_id,               // 输入帧标识符
    input logic [3:0] rx_len,               // 输入帧长度
    input logic [63:0] rx_data,             // 输入帧，最低字节在先
    output logic tx_valid,                  // 输出帧有效
    input logic tx_ready,                   // 对端已接收输出帧
    output logic [10:0] tx_id,              // 输出帧标识符
    output logic [3:0] tx_len,              // 输出帧长度
    output logic [63:0] tx_data             // 输出帧，最低字节在先
);

    integer timer;
    wire [7:0] code = rx_data[7:0];
    wire [7:0] request = size == 0 ? 8'h40 : 8'h33 - 4 * size;
    assign tx_len = 8;
    assign rx_ready = 1;

    task automatic finish(
        input [2:0] status,
        input [31:0] data
    );
        begin
            busy <= 0;
            done <= 1;
            error <= status;
            result <= data;
        end
    endtask

    always_ff @(posedge clk) begin
        done <= 0;
        if (rst) begin
            busy <= 0;
            tx_valid <= 0;
            error <= 0;
            result <= 0;
        end else if (!busy) begin
            if (start) begin
                if (size > 4 || node == 0) finish(1, 0);
                else begin
                    busy <= 1;
                    tx_valid <= 1;
                    tx_id <= 11'h600 + node;
                    tx_data <= {size == 0 ? 32'b0 : value, sub, obj, request};
                    timer <= 0;
                    error <= 0;
                end
            end
        end else if (tx_valid) begin
            // 传输层确认入队后开始计时，不在总线繁忙时重复发帧。
            if (tx_ready) tx_valid <= 0;
        end else begin
            timer <= timer + 1;
            if (rx_valid && rx_len == 8 && rx_id == tx_id - 11'h80 &&
                rx_data[31:8] == tx_data[31:8]) begin
                if (code == 8'h80) finish(3, rx_data[63:32]);
                else if (tx_data[7:0] != 8'h40) finish(code == 8'h60 ? 0 : 4, 0);
                else case (code)
                    8'h4f: finish(0, rx_data[39:32]);
                    8'h4b: finish(0, rx_data[47:32]);
                    8'h47: finish(0, rx_data[55:32]);
                    8'h43: finish(0, rx_data[63:32]);
                    default: finish(4, 0);
                endcase
            end else if (timer >= TIMEOUT - 1) finish(2, 0);
        end
    end
endmodule
