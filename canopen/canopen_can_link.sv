module canopen_can_link #(
    parameter CLK = 50000000,               // 逻辑时钟频率，Hz
    parameter HZ = 2000000,                 // SPI时钟上限，Hz
    parameter KBPS = 500,                   // CAN速率，kbit/s
    parameter RETRIES = 1000                // TXB0忙的重试次数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    output logic rx_valid,                  // 已接收帧有效，保持至握手
    input logic rx_ready,                   // 可接收一帧
    output logic [10:0] rx_id,              // 已接收帧标识符
    output logic [3:0] rx_len,              // 已接收帧长度
    output logic [63:0] rx_data,            // 已接收帧，最低字节在先
    input logic tx_valid,                   // 待发帧有效
    output logic tx_ready,                  // 对端已接收待发帧
    input logic [10:0] tx_id,               // 待发帧标识符
    input logic [3:0] tx_len,               // 待发帧长度
    input logic [63:0] tx_data,             // 待发帧，最低字节在先
    output logic online,                    // 初始化完成
    output logic fault,                     // 初始化失败或发送阻塞超限
    output logic cs_n,                      // 片选，低有效
    output logic sck,                       // SPI时钟
    output logic mosi,                      // 主机串行输出
    input logic miso                        // 从机串行输入
);

    localparam INIT=0, WAIT_CMD=1, CHOOSE=2, ACK_TX=3, FAILED=5;
    logic [2:0] state;
    logic [1:0] op;
    logic start;
    wire done, error, retry, got_frame;
    integer attempts;

    canopen_mcp2515 #(CLK, HZ, KBPS) driver (
        .clk(clk),
        .rst(rst),
        .start(start),
        .op(op),
        .busy(),
        .done(done),
        .error(error),
        .retry(retry),
        .tx_id(tx_id),
        .tx_len(tx_len),
        .tx_data(tx_data),
        .rx_valid(got_frame),
        .rx_id(rx_id),
        .rx_len(rx_len),
        .rx_data(rx_data),
        .cs_n(cs_n),
        .sck(sck),
        .mosi(mosi),
        .miso(miso)
    );

    // 保持复位直到外部晶振稳定。初始化后优先处理待发应答，其余时间轮询。
    assign online = state != INIT && state != FAILED && op != 0;
    assign fault = state == FAILED;
    assign tx_ready = state == ACK_TX;


    always_ff @(posedge clk) begin
        start <= 0;
        if (rx_ready) rx_valid <= 0;
        if (rst) begin
            state <= INIT;
            rx_valid <= 0;
            attempts <= 0;
            op <= 0;
        end else case (state)
            INIT: begin
                start <= 1;
                state <= WAIT_CMD;
            end
            CHOOSE: if (tx_valid || !rx_valid) begin
                op <= tx_valid ? 1 : 2;
                start <= 1;
                state <= WAIT_CMD;
            end
            WAIT_CMD: if (done) begin
                if (error) state <= FAILED;
                else if (retry) begin
                    attempts <= attempts + 1;
                    state <= attempts >= RETRIES - 1 ? FAILED : CHOOSE;
                end else begin
                    attempts <= 0;
                    if (op == 1) state <= ACK_TX;
                    // 暂存未取走的接收帧，同时允许发送心跳或应答。
                    else if (op == 2 && got_frame) begin
                        rx_valid <= 1;
                        state <= CHOOSE;
                    end
                    else state <= CHOOSE;
                end
            end
            ACK_TX: state <= CHOOSE;
            default: state <= FAILED;
        endcase
    end
endmodule
