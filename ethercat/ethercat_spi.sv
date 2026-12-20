module ethercat_spi #(
    parameter CLK = 50000000,               // 系统时钟频率，Hz
    parameter HZ = 5000000,                 // 目标总线频率，Hz
    parameter CPOL = 0,                     // 时钟空闲电平
    parameter CPHA = 0                      // 0 在第一边沿采样，1 在第二边沿采样
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic start,                      // 空闲时拉高一拍，开始传输
    input logic [15:0] length,              // 含命令、地址和空转的总字节数
    input logic valid,                      // 输入数据有效
    input logic [7:0] data,                 // 待发送字节
    output logic ready,                     // 可接收下一个输入
    output logic [7:0] received,            // 本次收到的字节
    output logic strobe,                    // 接收数据有效，脉冲一拍
    output logic done,                      // 传输结束，脉冲一拍
    output logic busy,                      // 传输进行中
    output logic cs_n,                      // 片选，低有效
    output logic sck,                       // SPI串行时钟
    output logic mosi,                      // 主机发往从机的数据
    input logic miso                        // 从机返回主机的数据
);

    localparam D = (CLK + 2 * HZ - 1) / (2 * HZ);

    integer timer;

    logic [15:0] bytes_left;
    logic [7:0] tx_shift, rx_shift;
    logic [4:0] step;  // 0 等待字节，1～16 翻转时钟，17 结束片选

    assign cs_n = !busy;
    assign ready = busy && step == 0;

    // 每个字节包含16次时钟翻转。相位决定采样边沿，最后再保持半周期片选。
    always_ff @(posedge clk) begin
        done <= 0;
        strobe <= 0;
        if (rst) begin
            busy <= 0;
            step <= 0;
            sck <= CPOL;
            mosi <= 0;
        end else if (!busy) begin
            if (start && length != 0) begin
                busy <= 1;
                bytes_left <= length;
            end
        end else if (step == 0) begin
            if (valid) begin
                step <= 1;
                tx_shift <= data;
                mosi <= data[7];
                timer <= D - 1;
            end
        end else if (timer != 0) timer <= timer - 1;
        else if (step == 17) begin
            busy <= 0;
            done <= 1;
            step <= 0;
        end else begin
            timer <= D - 1;
            step <= step + 1;
            sck <= ~sck;

            // 奇数步为第一边沿，偶数步为第二边沿。
            if (step[0] != CPHA) rx_shift <= {rx_shift[6:0], miso};
            else begin
                mosi <= tx_shift[7];
                if (!CPHA) mosi <= tx_shift[6];
                tx_shift <= tx_shift << 1;
            end
            if (step == 16) begin
                received <= CPHA ? {rx_shift[6:0], miso} : rx_shift;
                strobe <= 1;
                bytes_left <= bytes_left - 1;
                step <= bytes_left == 1 ? 17 : 0;
            end
        end
    end

endmodule
