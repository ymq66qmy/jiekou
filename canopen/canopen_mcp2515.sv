module canopen_mcp2515 #(
    parameter CLK = 50000000,               // 逻辑时钟频率，Hz
    parameter HZ = 2000000,                 // SPI时钟上限，Hz
    parameter KBPS = 500,                   // 16MHz晶振，支持125、250、500
    parameter POLL_LIMIT = 1000             // 模式切换的最大轮询次数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic start,                      // 空闲时提交一拍请求
    output logic busy,                      // 正在处理请求
    output logic done,                      // 操作结束，脉冲一拍
    output logic error,                     // 结束时为1表示失败
    input logic [1:0] op,                   // 0初始化，1发送，2轮询接收
    input logic [10:0] tx_id,               // 标准帧标识符
    input logic [3:0] tx_len,               // 发送字节数，0到8
    input logic [63:0] tx_data,             // 发送数据，低字节最先
    output logic retry,                     // TXB0忙，需重新提交
    output logic rx_valid,                  // 本次轮询取得有效帧
    output logic [10:0] rx_id,              // 接收标准帧标识符
    output logic [3:0] rx_len,              // 有效数据长度
    output logic [63:0] rx_data,            // 接收数据，最低字节为第一个字节
    output logic cs_n,                      // 片选，低有效
    output logic sck,                       // SPI时钟
    output logic mosi,                      // 主机串行输出
    input logic miso                        // 从机串行输入
);

    localparam IDLE=0, WAIT_SPI=1, CONFIG=2, TIMING=3, RX0=4, RX1=5,
               CLEAR=6, NORMAL=7, MODE=8, TEST=9, TX_CHECK=10, RTS=11,
               FLAGS=12, FETCH=13, COMPLETE=14;
    localparam [7:0] BRP = KBPS == 125 ? 3 : KBPS == 250 ? 1 : 0;
    logic [7:0] state, after_spi;
    logic [10:0] id;
    logic [3:0] dlc;
    logic [63:0] data;
    logic bank;
    integer tries;

    function automatic [63:0] reverse_bytes(input [63:0] v);
        integer j;
        for (j = 0; j < 8; j = j + 1)
            reverse_bytes[63-j*8 -: 8] = v[j*8 +: 8];
    endfunction

    logic [127:0] packet;
    logic [15:0] length;
    logic launch;
    wire [127:0] reply;
    wire finished;

    canopen_spi_packet #(CLK, HZ) engine (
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
            retry <= 0;
            rx_valid <= 0;
            busy <= 0;
        end else begin
            case (state)
                WAIT_SPI: if (finished) state <= after_spi;

                IDLE: if (start) begin
                    busy <= 1;
                    error <= 0;
                    retry <= 0;
                    rx_valid <= 0;
                    tries <= 0;
                    case (op)
                        0: if (KBPS == 125 || KBPS == 250 || KBPS == 500)
                               issue(3, 24'h020f80, CONFIG);
                           else finish(1);
                        1: if (tx_len > 8) finish(1);
                           else begin
                               id <= tx_id;
                               dlc <= tx_len;
                               data <= tx_data;
                               issue(3, 24'h033000, TX_CHECK);
                           end
                        2: issue(3, 24'h032c00, FLAGS);
                        default: finish(1);
                    endcase
                end

                // 等待配置模式，连续写 CNF3、CNF2、CNF1，再切回正常模式。
                CONFIG: issue(3, 24'h030e00, TIMING);
                TIMING: begin
                    if (reply[7:5] == 4) issue(5, {32'h022802ad, BRP}, RX0);
                    else if (tries >= POLL_LIMIT - 1) finish(1);
                    else begin
                        tries <= tries + 1;
                        state <= CONFIG;
                    end
                end
                RX0: issue(3, 24'h026060, RX1);
                RX1: issue(3, 24'h027060, CLEAR);
                CLEAR: issue(3, 24'h022c00, NORMAL);
                NORMAL: begin
                    tries <= 0;
                    issue(3, 24'h020f00, MODE);
                end
                MODE: issue(3, 24'h030e00, TEST);
                TEST: begin
                    if (reply[7:5] == 0) finish(0);
                    else if (tries >= POLL_LIMIT - 1) finish(1);
                    else begin
                        tries <= tries + 1;
                        state <= MODE;
                    end
                end

                // 标准帧 SIDH、SIDL 后跟两个空 EID 字节及 DLC。
                TX_CHECK: begin
                    if (reply[3]) begin
                        retry <= 1;
                        finish(0);
                    end else begin
                        packet <= {16'h0231, id, 21'b0, 4'b0, dlc, reverse_bytes(data), 8'b0};
                        length <= 7 + dlc;
                        launch <= 1;
                        state <= WAIT_SPI;
                        after_spi <= RTS;
                    end
                end
                RTS: issue(1, 8'h81, COMPLETE);

                // RXB0 优先。先读完13个寄存器，再用 BIT MODIFY 清对应标志。
                FLAGS: begin
                    if (reply[1:0] == 0) finish(0);
                    else begin
                        bank <= !reply[0];
                        issue(15, {8'h03, reply[0] ? 8'h61 : 8'h71, 104'b0}, FETCH);
                    end
                end
                FETCH: begin
                    rx_id <= reply[103:93];
                    rx_len <= reply[67:64];
                    rx_data <= reverse_bytes(reply[63:0]);
                    rx_valid <= !reply[92] && !reply[91] && !reply[70] && reply[67:64] <= 8;
                    issue(4, {16'h052c, bank ? 8'h02 : 8'h01, 8'h00}, COMPLETE);
                end
                COMPLETE: finish(0);
                default: finish(1);
            endcase
        end
    end
endmodule
