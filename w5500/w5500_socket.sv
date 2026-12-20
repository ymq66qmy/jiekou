module w5500_socket #(
    parameter CLK = 50000000,               // 逻辑时钟频率，Hz
    parameter HZ = 2000000,                 // SPI时钟上限，Hz
    parameter LIMIT = 10000                 // 命令及状态轮询上限
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic start,                      // 空闲时提交一拍请求
    output logic busy,                      // 正在处理请求
    output logic done,                      // 操作结束，脉冲一拍
    output logic error,                     // 结束时为1表示失败
    input logic [2:0] op,                   // 0配置，1打开，2查询，3发送，4接收，5关闭，6断开
    input logic [2:0] sn,                   // Socket编号0至7
    input logic [1:0] mode,                 // 0主动TCP，1监听TCP，2普通UDP，3组播UDP
    input logic [47:0] mac,                 // 本地MAC，最高字节先发
    input logic [31:0] local_ip,            // 本地IPv4
    input logic [31:0] gateway,             // 默认网关
    input logic [31:0] netmask,             // 子网掩码
    input logic [15:0] local_port,          // 本地端口
    input logic [31:0] peer_ip,             // 远端或组播IPv4
    input logic [15:0] peer_port,           // 远端端口
    input logic tx_we,                      // 空闲时写入发送缓存
    input logic [10:0] tx_addr,             // 发送缓存字节地址
    input logic [7:0] tx_byte,              // 写入的字节
    input logic [15:0] length_in,           // 发送长度或本次接收容量
    output logic [7:0] status,              // 最近读取的Sn_SR
    output logic [3:0] reason,              // 结果码，见说明
    output logic [15:0] count,              // 本次成功收发字节数
    output logic [31:0] source_ip,          // UDP来源地址
    output logic [15:0] source_port,        // UDP来源端口
    output logic rx_valid,                  // 收到一个载荷字节
    output logic [7:0] rx_byte,             // 收到的载荷
    output logic rx_last,                   // 本次接收的最后一字节
    output logic cs_n,                      // 片选，低有效
    output logic sck,                       // SPI时钟
    output logic mosi,                      // 主机串行输出
    input logic miso                        // 从机串行输入
);

    localparam IDLE=0, WAIT_SPI=1, VERSION=2, MASK=3, MAC=4, IP=5, OK=6,
               CMD_POLL=7, CMD_TEST=8, RESET_IRQ=9, PORT=10, MODE=11,
               GROUP_MAC=12, DEST=13, OPEN=14, GET_SR=15, CHECK_SR=16,
               SPACE=17, STABLE=18, CHECK_SIZE=19, PTR=20, GET_MODE=21,
               SEND_DEST=22, WRITE_BUF=23, TX_ADVANCE=24, CLEAR_IRQ=25,
               SEND=26, GET_IRQ=27, TEST_IRQ=28, SENT=29, RX_HEADER=30,
               UDP_INFO=31, READ_BUF=32, RX_ADVANCE=33, RECV=34, RECEIVED=35;

    logic [7:0] state, after_spi, after_cmd;
    logic [2:0] action;
    logic [4:0] block_id;
    logic [1:0] kind;
    logic [15:0] amount, available, ptr, port_local, port_peer;
    logic [31:0] addr_local, addr_peer, gw, mask;
    logic [47:0] hwaddr;
    integer polls;
    wire sending = action == 3;

    // 发送缓存为同步读 RAM。命令头发送期间先取出第0字节。
    logic [7:0] buffer_mem [0:2047];
    logic [7:0] payload;
    logic launch, streaming, receiving;
    logic [127:0] packet;
    logic [15:0] length;
    wire [15:0] index, rx_index;
    wire [127:0] reply;
    wire finished, byte_valid;
    wire [7:0] incoming;
    wire [10:0] read_addr = index < 3 ? 0 : index[10:0] - 11'd3;

    always_ff @(posedge clk) begin
        if (tx_we && !busy) buffer_mem[tx_addr] <= tx_byte;
        payload <= buffer_mem[read_addr];
    end

    assign rx_byte = incoming;
    assign rx_valid = receiving && byte_valid && rx_index >= 3;
    assign rx_last = rx_valid && rx_index == length - 1;

    w5500_spi_packet #(CLK, HZ) engine (
        .clk(clk),
        .rst(rst),
        .start(launch),
        .length(length),
        .packet(packet),
        .stream(streaming),
        .index(index),
        .payload(payload),
        .busy(),
        .reply(reply),
        .rx_index(rx_index),
        .rx_byte(incoming),
        .rx_valid(byte_valid),
        .done(finished),
        .cs_n(cs_n),
        .sck(sck),
        .mosi(mosi),
        .miso(miso)
    );

    // VDM 三字节头。普通寄存器最多8字节；缓冲区走独立流通道。
    task automatic access_reg(
        input [4:0] bank,
        input [15:0] addr,
        input wr,
        input [15:0] n,
        input [63:0] data,
        input [7:0] resume
    );
        begin
            packet <= {addr, bank, wr, 2'b00, data << ((8 - n[3:0]) * 8), 40'b0};
            length <= n + 3;
            launch <= 1;
            streaming <= 0;
            receiving <= 0;
            after_spi <= resume;
            state <= WAIT_SPI;
        end
    endtask

    task automatic command(
        input [7:0] code,
        input [7:0] resume
    );
        begin
            polls <= 0;
            after_cmd <= resume;
            access_reg(block_id, 1, 1, 1, code, CMD_POLL);
        end
    endtask

    task automatic finish(input [3:0] rc);
        begin
            busy <= 0;
            done <= 1;
            reason <= rc;
            error <= rc != 0 && rc != 1;
            state <= IDLE;
        end
    endtask

    task automatic repeat_poll(input [7:0] again);
        begin
            if (polls >= LIMIT - 1) finish(3);
            else begin
                polls <= polls + 1;
                state <= again;
            end
        end
    endtask

    always_ff @(posedge clk) begin
        done <= 0;
        launch <= 0;
        if (rst) begin
            state <= IDLE;
            busy <= 0;
            error <= 0;
            reason <= 0;
            status <= 0;
            receiving <= 0;
            streaming <= 0;
            count <= 0;
        end else case (state)
            IDLE: if (start) begin
                busy <= 1;
                error <= 0;
                reason <= 0;
                count <= 0;
                polls <= 0;
                action <= op;
                block_id <= {sn, 2'b01};
                kind <= mode;
                amount <= length_in;
                addr_local <= local_ip;
                port_local <= local_port;
                hwaddr <= mac;
                mask <= netmask;
                gw <= gateway;
                addr_peer <= peer_ip;
                port_peer <= peer_port;
                case (op)
                    0: access_reg(0, 57, 0, 1, 0, VERSION);
                    1: begin
                        if (!local_port || (mode == 3 && peer_ip[31:28] != 4'he)) finish(2);
                        else access_reg({sn, 2'b01}, 1, 1, 1, 16, CMD_POLL);
                        after_cmd <= RESET_IRQ;
                    end
                    2: state <= GET_SR;
                    3, 4: if (length_in == 0 || length_in > 2048) finish(2);
                          else state <= GET_SR;
                    5, 6: begin
                        access_reg({sn, 2'b01}, 1, 1, 1, op == 5 ? 16 : 8, CMD_POLL);
                        after_cmd <= OK;
                    end
                    default: finish(2);
                endcase
            end
            WAIT_SPI: if (finished) begin
                receiving <= 0;
                state <= after_spi;
            end
            OK: finish(0);

            // 公共网络参数仅在硬复位后配置一次。
            VERSION: if (reply[7:0] == 4) access_reg(0, 1, 1, 4, gw, MASK);
                     else finish(4);
            MASK: access_reg(0, 5, 1, 4, mask, MAC);
            MAC: access_reg(0, 9, 1, 6, hwaddr, IP);
            IP: access_reg(0, 15, 1, 4, addr_local, OK);

            // Sn_CR 清零只说明芯片接受命令。连接状态另查 Sn_SR。
            CMD_POLL: access_reg(block_id, 1, 0, 1, 0, CMD_TEST);
            CMD_TEST: if (reply[7:0] != 0) repeat_poll(CMD_POLL);
                      else begin
                          polls <= 0;
                          state <= after_cmd;
                      end
            RESET_IRQ: access_reg(block_id, 2, 1, 1, 31, PORT);
            PORT: access_reg(block_id, 4, 1, 2, port_local, MODE);
            MODE: access_reg(block_id, 0, 1, 1, kind < 2 ? 1 : kind == 2 ? 2 : 8'h82,
                             kind == 3 ? GROUP_MAC : OPEN);
            GROUP_MAC: access_reg(block_id, 6, 1, 6, {25'h00200bc, addr_peer[22:0]}, DEST);
            DEST: access_reg(block_id, 12, 1, 6, {addr_peer, port_peer}, OPEN);
            OPEN: command(1, GET_SR);
            GET_SR: access_reg(block_id, 3, 0, 1, 0, CHECK_SR);
            CHECK_SR: begin
                status <= reply[7:0];
                if (action == 2) finish(0);
                else if (action == 1) begin
                    if (kind >= 2 && reply[7:0] == 8'h22) finish(0);
                    else if (kind < 2 && reply[7:0] == 8'h13) begin
                        if (kind == 1) command(2, OK);
                        else access_reg(block_id, 12, 1, 6, {addr_peer, port_peer}, SEND_DEST);
                    end else repeat_poll(GET_SR);
                end else if (reply[7:0] == 8'h17 || reply[7:0] == 8'h22 ||
                             (!sending && reply[7:0] == 8'h1c)) begin
                    if (sending && reply[7:0] == 8'h22 && amount > 1472) finish(2);
                    else state <= SPACE;
                end else finish(5);
            end

            // TX_FSR、RX_RSR 可能异步变化，两次读数一致才可使用。
            SPACE: access_reg(block_id, sending ? 32 : 38, 0, 2, 0, STABLE);
            STABLE: begin
                available <= reply[15:0];
                access_reg(block_id, sending ? 32 : 38, 0, 2, 0, CHECK_SIZE);
            end
            CHECK_SIZE: begin
                if (reply[15:0] != available) repeat_poll(SPACE);
                else if (available == 0 || (sending && available < amount) ||
                         (!sending && status == 8'h22 && available < 8)) finish(1);
                else begin
                    if (!sending && status != 8'h22 && amount > available) amount <= available;
                    access_reg(block_id, sending ? 36 : 40, 0, 2, 0, PTR);
                end
            end
            PTR: begin
                ptr <= reply[15:0];
                if (sending && status == 8'h22) access_reg(block_id, 0, 0, 1, 0, GET_MODE);
                else if (sending) state <= WRITE_BUF;
                else state <= status == 8'h22 ? RX_HEADER : READ_BUF;
            end

            // 普通 UDP 可逐包指定目的地，组播保留打开时设置的组。
            GET_MODE: if (reply[7]) state <= WRITE_BUF;
                      else access_reg(block_id, 12, 1, 6, {addr_peer, port_peer}, WRITE_BUF);
            SEND_DEST: command(4, OK);
            WRITE_BUF: begin
                access_reg(block_id + 1, ptr, 1, amount, 0, TX_ADVANCE);
                streaming <= 1;
            end
            TX_ADVANCE: access_reg(block_id, 36, 1, 2, ptr + amount, CLEAR_IRQ);
            CLEAR_IRQ: access_reg(block_id, 2, 1, 1, 24, SEND);
            SEND: command(32, GET_IRQ);
            GET_IRQ: access_reg(block_id, 2, 0, 1, 0, TEST_IRQ);
            TEST_IRQ: if (reply[3]) finish(6);
                      else if (reply[4]) state <= SENT;
                      else repeat_poll(GET_IRQ);
            SENT: begin
                count <= amount;
                finish(0);
            end

            // UDP 头占8字节。缓冲不足则保持原指针，留给下一笔请求。
            RX_HEADER: access_reg(block_id + 2, ptr, 0, 8, 0, UDP_INFO);
            UDP_INFO: begin
                source_ip <= reply[63:32];
                source_port <= reply[31:16];
                if (reply[15:0] > amount) finish(7);
                else if (reply[15:0] > available - 8) finish(1);
                else begin
                    ptr <= ptr + 8;
                    amount <= reply[15:0];
                    state <= reply[15:0] == 0 ? RX_ADVANCE : READ_BUF;
                end
            end
            READ_BUF: begin
                access_reg(block_id + 2, ptr, 0, amount, 0, RX_ADVANCE);
                receiving <= 1;
            end
            RX_ADVANCE: access_reg(block_id, 40, 1, 2, ptr + amount, RECV);
            RECV: command(64, RECEIVED);
            RECEIVED: begin
                count <= amount;
                finish(0);
            end
            default: finish(2);
        endcase
    end
endmodule
