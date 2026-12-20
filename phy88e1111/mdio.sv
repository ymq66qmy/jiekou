module mdio #(
    parameter CLK = 50000000,               // 系统时钟频率，Hz
    parameter HZ = 1000000                  // 目标总线频率，Hz
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic start,                      // 空闲时拉高一拍，开始传输
    input logic rd,                         // 1读，0写
    input logic [4:0] phy,                  // PHY地址，由板级绑带决定
    input logic [4:0] regno,                // Clause22寄存器编号
    input logic [15:0] wdata,               // 写入 PHY 的16位寄存器值
    output logic [15:0] rdata,              // 读回的16位寄存器值
    output logic busy,                      // 传输进行中
    output logic done,                      // 传输结束，脉冲一拍
    output logic error,                     // 读操作转向位无应答
    output logic mdc,                       // 管理接口时钟
    inout wire mdio_pin                     // 双向管理数据线，需要上拉
);

    localparam D = (CLK + 2 * HZ - 1) / (2 * HZ);

    integer timer;

    logic [63:0] frame_shift;
    logic [5:0] bit_index;  // 0～31 前导码，32～47 控制及转向，48～63 数据
    logic reading;

    assign mdio_pin = busy && !(reading && bit_index >= 46) ? frame_shift[63] : 1'bz;

    // 发送32位前导码和管理帧，读操作在转向位前释放总线。
    always_ff @(posedge clk) begin
        done <= 0;
        if (rst) begin
            busy <= 0;
            mdc <= 0;
        end else if (!busy) begin
            if (start) begin
                frame_shift <= {32'hffffffff, 2'b01, rd ? 2'b10 : 2'b01, phy, regno, 2'b10, wdata};
                busy <= 1;
                bit_index <= 0;
                reading <= rd;
                timer <= D - 1;
                error <= 0;
            end
        end else if (timer != 0) timer <= timer - 1;
        else begin
            timer <= D - 1;
            mdc <= !mdc;
            if (!mdc) begin

                // 第48位应由 PHY 拉低，后续16位为读回数据。
                if (reading && bit_index == 47) error <= mdio_pin;
                if (reading && bit_index >= 48) rdata <= {rdata[14:0], mdio_pin};
            end else begin
                frame_shift <= frame_shift << 1;
                bit_index <= bit_index + 1;
                if (bit_index == 63) begin
                    busy <= 0;
                    done <= 1;
                end
            end
        end
    end

endmodule
