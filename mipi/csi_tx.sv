module csi_tx #(
    parameter LANES = 2                     // 并行数据通道数，1至4
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic valid,                      // 输入数据有效
    input logic last,                       // 当前字节为包尾
    input logic [7:0] data,                 // 待发送字节
    output logic [8*LANES-1:0] lanes,       // 每路一个字节，最低字节对应第0路
    output logic [LANES-1:0] keep,          // 有效通道掩码，从低位连续置一
    output logic beat,                      // 本组通道数据有效
    output logic eop,                       // 本组包含包尾
    input logic downstream_ready,           // 下游可接收一组数据
    output logic ready                      // 可接收下一个输入
);

    assign ready = !beat || downstream_ready;

    integer i;

    // 顺序填充各路，整组或包尾时提交。下游阻塞时保持数据和掩码。
    always_ff @(posedge clk) begin
        if (ready || rst) begin
            beat <= 0;
            eop <= 0;
        end
        if (rst) begin
            i <= 0;
            lanes <= 0;
            keep <= 0;
        end else if (valid && ready) begin
            lanes[i * 8 +: 8] <= data;
            keep <= ({LANES{1'b1}} >> (LANES - 1 - i));
            if (i == LANES - 1 || last) begin
                i <= 0;
                beat <= 1;
                eop <= last;
            end else i <= i + 1;
        end
    end

endmodule
