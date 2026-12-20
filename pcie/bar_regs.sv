module bar_regs (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic read,                       // 读使能，下一拍返回数据
    input logic write,                      // 写使能
    input logic [9:0] address,              // 字地址
    input logic [3:0] byteenable,           // 字节写使能，bit0对应最低字节
    input logic [31:0] writedata,           // 写入的数据
    input logic [31:0] status,              // 用户逻辑状态，只读
    output logic [31:0] readdata,           // 读出的数据
    output logic [31:0] control,            // 主机可读写的控制寄存器
    output logic kick                       // 主机触发脉冲，持续一拍
);

    integer i;

    // 字地址0到3依次对应签名、控制、状态和触发，读返回延迟一拍。
    always_ff @(posedge clk) begin
        kick <= 0;
        if (rst) begin
            control <= 0;
            readdata <= 0;
        end else begin
            if (write && address == 1) begin
                for (i = 0; i < 4; i = i + 1) begin
                    if (byteenable[i]) begin
                        control[i * 8 +: 8] <= writedata[i * 8 +: 8];
                    end
                end
            end

            if (write && address == 3 && byteenable[0]) kick <= writedata[0];
            if (read) case (address)
                0: readdata <= 32'h46504741;
                1: readdata <= control;
                2: readdata <= status;
                default: readdata <= 0;
            endcase
        end
    end

endmodule
