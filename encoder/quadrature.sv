module quadrature (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic a,                          // 编码器A相
    input logic b,                          // 编码器B相
    output logic signed [31:0] position,    // 有符号四倍频累计计数
    output logic invalid                    // 检测到双位同时跳变，脉冲一拍
);

    logic [1:0] ab_meta;  // 第一级同步
    logic [1:0] ab_sync;  // 第二级同步
    logic [1:0] ab_prev;  // 前一拍的稳定状态

    // 同步两相输入，比较前后两个AB状态，按格雷码顺序判定方向。
    always_ff @(posedge clk) begin
        ab_meta <= {a, b};
        ab_sync <= ab_meta;
        ab_prev <= ab_sync;
        invalid <= 0;
        if (rst) begin
            position <= 0;
            ab_meta <= 0;
            ab_sync <= 0;
            ab_prev <= 0;
        end else case ({ab_prev, ab_sync})
            1, 7, 14, 8: position <= position + 1;
            2, 11, 13, 4: position <= position - 1;
            3, 6, 9, 12: invalid <= 1;
            default: ;
        endcase
    end

endmodule
