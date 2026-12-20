module csi_rx #(
    parameter LANES = 2                     // 并行数据通道数，1至4
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic beat,                       // 本组通道数据有效
    input logic eop,                        // 本组包含包尾
    input logic [8*LANES-1:0] lanes,        // 每路一个字节，最低字节对应第0路
    input logic [LANES-1:0] keep,           // 有效通道掩码，从低位连续置一
    output logic ready,                     // 可以接收下一组通道数据
    output logic [7:0] data,                // 合并后的输出字节
    output logic valid,                     // 输出字节有效
    output logic last                       // 当前字节为包尾
);

    logic [LANES - 1:0] mask;
    logic [8 * LANES - 1:0] bufdata;
    logic tail;

    assign ready = (mask >> 1) == 0;
    assign data = bufdata[7:0];
    assign valid = mask[0];
    assign last = valid && ready && tail;

    // 按低字节优先移出，最后一个字节输出时可同时装入下一组。
    always_ff @(posedge clk) begin
        if (rst) mask <= 0;
        else if (beat && ready) begin
            mask <= keep;
            bufdata <= lanes;
            tail <= eop;
        end else begin
            mask <= mask >> 1;
            bufdata <= bufdata >> 8;
        end
    end

endmodule
