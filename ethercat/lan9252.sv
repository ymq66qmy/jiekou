module lan9252 #(
    parameter CLK = 50000000,               // 逻辑时钟频率，Hz
    parameter HZ = 2000000,                 // SPI时钟上限，Hz
    parameter POLL_LIMIT = 1000             // 最多轮询次数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic start,                      // 空闲时提交一拍请求
    output logic busy,                      // 正在处理请求
    output logic done,                      // 操作结束，脉冲一拍
    output logic error,                     // 结束时为1表示失败
    input logic [1:0] op,                   // 0探测，1读CSR，2写CSR
    input logic [11:0] addr,                // ESC寄存器字节地址
    input logic [2:0] size,                 // 字节数，允许1、2、4
    input logic [31:0] wdata,               // 写数据，低位有效
    output logic [31:0] rdata,              // 读回值，未用高位置零
    output logic cs_n,                      // 片选，低有效
    output logic sck,                       // SPI时钟
    output logic mosi,                      // 主机串行输出
    input logic miso                        // 从机串行输入
);

    localparam IDLE=0, WAIT_SPI=1, PROBE=2, CHECK=3, POLL=4,
               CHECK_BUSY=5, COMMAND=6, READ_DATA=7;
    logic [7:0] state, after_spi;
    logic writing, issued;
    logic [31:0] cmd, value, mask;
    integer retries;

    // SPI 地址高位在先，寄存器数值低字节在先。
    function automatic [31:0] swap(input [31:0] v);
        swap = {v[7:0], v[15:8], v[23:16], v[31:24]};
    endfunction


    logic [127:0] packet;
    logic [15:0] length;
    logic launch;
    wire [127:0] reply;
    wire finished;
    wire [31:0] word_in = swap(reply[31:0]);

    ethercat_spi_packet #(CLK, HZ) engine (
        .clk(clk),
        .rst(rst),
        .start(launch),
        .length(length),
        .packet(packet),
        .stream(1'b0),
        .payload(8'b0),
        .index(),
        .rx_index(),
        .rx_byte(),
        .rx_valid(),
        .busy(),
        .reply(reply),
        .done(finished),
        .cs_n(cs_n),
        .sck(sck),
        .mosi(mosi),
        .miso(miso)
    );

    // 报文右对齐传入，移到发送端高位。等待整个片选周期结束再换状态。
    task automatic issue(
        input [15:0] size,
        input [127:0] bytes,
        input [7:0] resume
    );
        begin
            packet <= bytes << ((16 - size) * 8);
            length <= size;
            launch <= 1;
            state <= WAIT_SPI;
            after_spi <= resume;
        end
    endtask

    task automatic finish(input failed);
        begin
            busy <= 0;
            done <= 1;
            error <= failed;
            state <= IDLE;
        end
    endtask

    always_ff @(posedge clk) begin
        launch <= 0;
        done <= 0;
        if (rst) begin
            state <= IDLE;
            error <= 0;
            busy <= 0;
        end else begin
            case (state)
                WAIT_SPI: if (finished) state <= after_spi;

                IDLE: if (start) begin
                    busy <= 1;
                    error <= 0;
                    issued <= 0;
                    retries <= 0;
                    if (op == 0) issue(7, {24'h030064, 32'b0}, PROBE);
                    else if (op == 3 || !(size == 1 || size == 2 || size == 4)
                             || (addr & (size - 1)) != 0) finish(1);
                    else begin
                        writing <= op == 2;
                        value <= wdata;
                        mask <= size == 1 ? 32'hff : size == 2 ? 32'hffff : 32'hffffffff;
                        cmd <= {1'b1, op == 1, 11'b0, size, 4'b0, addr};
                        state <= POLL;
                    end
                end

                PROBE: begin
                    if (word_in != 32'h87654321) finish(1);
                    else issue(7, {24'h030074, 32'b0}, CHECK);
                end
                CHECK: finish(!word_in[27]);

                // 发命令前后都检查 CSR_BUSY，避免覆盖未完成的操作。
                POLL: issue(7, {24'h030304, 32'b0}, CHECK_BUSY);
                CHECK_BUSY: begin
                    if (word_in[31]) begin
                        if (retries >= POLL_LIMIT - 1) finish(1);
                        else begin
                            retries <= retries + 1;
                            state <= POLL;
                        end
                    end else if (!issued) begin
                        if (writing) issue(7, {24'h020300, swap(value)}, COMMAND);
                        else state <= COMMAND;
                    end else if (writing) finish(0);
                    else issue(7, {24'h030300, 32'b0}, READ_DATA);
                end
                COMMAND: begin
                    retries <= 0;
                    issued <= 1;
                    issue(7, {24'h020304, swap(cmd)}, POLL);
                end
                READ_DATA: begin
                    rdata <= word_in & mask;
                    finish(0);
                end
                default: finish(1);
            endcase
        end
    end
endmodule
