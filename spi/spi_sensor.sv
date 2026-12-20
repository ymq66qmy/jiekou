module spi_sensor #(
    parameter CLK = 50000000,               // 逻辑时钟频率，Hz
    parameter HZ = 2000000                  // SPI时钟上限，Hz
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic start,                      // 空闲时提交一拍请求
    output logic busy,                      // 正在处理请求
    output logic done,                      // 操作结束，脉冲一拍
    output logic error,                     // 结束时为1表示失败
    input logic rd,                         // 1读，0写
    input logic [6:0] addr,                 // 寄存器地址
    input logic [7:0] wdata,                // 写入值
    output logic [7:0] rdata,               // 读回值
    output logic cs_n,                      // 片选，低有效
    output logic sck,                       // SPI时钟
    output logic mosi,                      // 主机串行输出
    input logic miso                        // 从机串行输入
);

    logic [15:0] request;
    logic launch;
    wire [127:0] reply;

    // bit7 为读标志，读操作第二字节送零。此类协议本身没有应答位。
    assign error = 1'b0;
    assign rdata = reply[7:0];
    always_ff @(posedge clk) begin
        launch <= 0;
        if (rst) busy <= 0;
        else if (done) busy <= 0;
        else if (!busy && start) begin
            request <= {rd, addr, rd ? 8'h00 : wdata};
            busy <= 1;
            launch <= 1;
        end
    end

    spi_packet #(CLK, HZ) engine (
        .clk(clk),
        .rst(rst),
        .start(launch),
        .length(16'd2),
        .packet({request, 112'b0}),
        .stream(1'b0),
        .payload(8'b0),
        .index(),
        .rx_index(),
        .rx_byte(),
        .rx_valid(),
        .busy(),
        .reply(reply),
        .done(done),
        .cs_n(cs_n),
        .sck(sck),
        .mosi(mosi),
        .miso(miso)
    );
endmodule
