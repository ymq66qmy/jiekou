module csi_header (
    input logic [1:0] vc,                   // 虚拟通道号
    input logic [5:0] dt,                   // 数据类型编码
    input logic [15:0] wc,                  // 载荷字节数
    output logic [31:0] header              // 含ECC的四字节包头，低字节先发
);

    wire [23:0] d = {wc, vc, dt};

    // 对24位包头按六组掩码做异或归约，最高两位保留为零。
    assign header = {2'b00, ^(d & 24'heffc00), ^(d & 24'hdf03f0), ^(d & 24'hb8e38e),
                     ^(d & 24'h749a6d), ^(d & 24'hf2555b), ^(d & 24'hf12cb7), d};

endmodule
