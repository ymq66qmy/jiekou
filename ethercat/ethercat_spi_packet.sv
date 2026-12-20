module ethercat_spi_packet #(
    parameter CLK = 50000000,               // 逻辑时钟频率，Hz
    parameter HZ = 2000000,                 // SPI时钟上限，Hz
    parameter CPOL = 0,                     // 时钟空闲电平
    parameter CPHA = 0                      // 采样相位
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic start,                      // 启动一次非零长度的传输
    input logic [15:0] length,              // 总字节数，包含命令头
    input logic [127:0] packet,             // 从最高字节开始，最多16字节
    input logic stream,                     // 第4字节起改用外部数据
    output logic [15:0] index,              // 下一个待发送字节序号，从0开始
    input logic [7:0] payload,              // 对应序号的数据，在发送前准备好
    output logic [127:0] reply,             // 最近16个返回字节，末字节在最低位
    output logic [15:0] rx_index,           // 已接收字节序号
    output logic [7:0] rx_byte,             // 当前接收字节
    output logic rx_valid,                  // 接收字节有效
    output logic busy,                      // 片选生效中
    output logic done,                      // 片选释放后的完成脉冲
    output logic cs_n,                      // 片选，低有效
    output logic sck,                       // SPI时钟
    output logic mosi,                      // 主机串行输出
    input logic miso                        // 从机串行输入
);

    logic ready;
    wire [7:0] next_byte = stream && index >= 3
                         ? payload : packet[127 - index[3:0] * 8 -: 8];

    // SPI 可以在返回上一字节的同一拍取下一字节，因此分别统计收发。
    always_ff @(posedge clk) begin
        if (rst || (start && !busy)) begin
            index <= 0;
            rx_index <= 0;
            reply <= 0;
        end else begin
            if (ready) index <= index + 1;
            if (rx_valid) begin
                reply <= {reply[119:0], rx_byte};
                rx_index <= rx_index + 1;
            end
        end
    end

    ethercat_spi #(CLK, HZ, CPOL, CPHA) engine (
        .clk(clk),
        .rst(rst),
        .start(start),
        .length(length),
        .valid(1'b1),
        .data(next_byte),
        .ready(ready),
        .received(rx_byte),
        .strobe(rx_valid),
        .done(done),
        .busy(busy),
        .cs_n(cs_n),
        .sck(sck),
        .mosi(mosi),
        .miso(miso)
    );
endmodule
