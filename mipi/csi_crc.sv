module csi_crc (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic clear,                      // 载荷开始前置位一拍，重置CRC
    input logic valid,                      // 当前载荷字节参与计算
    input logic [7:0] data,                 // 待校验的载荷字节
    output logic [15:0] crc                 // 当前载荷校验值，低字节先发
);

    integer j;

    logic [15:0] v;

    // 按最低位优先计算一个字节，反射多项式为 0x8408。
    always_comb begin
        v = crc ^ {8'b0, data};
        for (j = 0; j < 8; j = j + 1) v = (v >> 1) ^ (v[0] ? 16'h8408 : 16'h0);
    end

    // 清零请求优先于输入有效，初始值为全一。
    always_ff @(posedge clk) begin
        if (rst || clear) crc <= 16'hffff;
        else if (valid) crc <= v;
    end

endmodule
