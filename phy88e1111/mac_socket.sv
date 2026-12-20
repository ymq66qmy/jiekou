// 连接以太网 MAC 的帧接口。MAC 负责前导码、填充、FCS 和跨时钟域。
// 固定配置的单连接示例，参数运行期间保持不变。每次只处理一个方向。
module mac_socket #(
    parameter TIMEOUT = 50000000,           // 等待对端应答的最大时钟拍数
    parameter INITIAL_SEQ = 32'h12340000    // 实验用TCP初始序号
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic [1:0] mode,                 // 0主动TCP，1被动TCP，2普通UDP，3组播UDP
    input logic [47:0] mac,                 // 本地地址
    input logic [31:0] local_ip,            // 本地IPv4
    input logic [15:0] local_port,          // 本地端口
    input logic [47:0] peer_mac,            // 静态下一跳MAC，广播时全1
    input logic [31:0] peer_ip,             // 远端或组播IPv4
    input logic [15:0] peer_port,           // 远端端口
    input logic connect,                    // 主动发送SYN，脉冲一拍
    input logic close,                      // 请求关闭TCP
    output logic connected,                 // TCP处于已建立状态
    output logic cmd_ready,                 // 可以提交连接或关闭命令
    output logic ready,                     // 当前可发送一帧载荷
    input logic tx_we,                      // 写入待发载荷，等待确认期间禁止修改
    input logic [8:0] tx_addr,              // 发送缓存地址
    input logic [7:0] tx_byte,              // 写入缓存的字节
    input logic send,                       // 提交发送脉冲
    input logic [9:0] length,               // 载荷长度1至512
    output logic sent,                      // UDP发送完成或TCP收到确认
    output logic fault,                     // 非法请求、复位报文或确认超时
    output logic rx_valid,                  // 载荷字节有效，每拍一个字节
    output logic [7:0] rx_byte,             // 接收载荷
    output logic rx_last,                   // 当前载荷末字节
    output logic [31:0] source_ip,          // 远端来源地址
    output logic [15:0] source_port,        // 远端来源端口
    input logic mac_rx_valid,               // MAC输入字节有效
    input logic [7:0] mac_rx_byte,          // 从目的MAC开始的帧数据
    input logic mac_rx_last,                // 帧尾
    input logic mac_rx_error,               // 帧错误，最迟与末字节同时给出
    output logic mac_rx_ready,              // 可以接收MAC数据，前置FIFO须支持暂停
    output logic mac_tx_valid,              // 输出给MAC的字节有效
    output logic [7:0] mac_tx_byte,         // 发送帧字节
    output logic mac_tx_last,               // 发送帧尾
    input logic mac_tx_ready                // MAC可接收字节
);

    localparam IDLE=0, LOAD=1, DECODE=2, DELIVER=3, PREPARE=4, SUM=5, EMIT=6;
    localparam CLOSED=0, SYN_SENT=1, SYN_RCVD=2, ESTABLISHED=3, FIN_WAIT=4,
               WAIT_FIN=5, LAST_ACK=6;
    logic [2:0] state, tcp;
    logic [7:0] tx_mem [0:511];
    logic [7:0] rx_mem [0:1535];
    logic [7:0] head [0:53];
    logic [10:0] pos, data_end;
    logic [31:0] seq_num, ack_num;
    logic [47:0] remote_mac;
    logic [31:0] remote_ip;
    logic [15:0] remote_port;
    logic [9:0] outstanding;
    logic [9:0] payload_len;
    logic [7:0] flags;
    logic arp, bad;
    logic [31:0] ip_sum, l4_sum, tx_sum;
    logic [15:0] checksum;
    integer timer;

    wire udp = mode[1];
    wire waiting = outstanding != 0 || (tcp != CLOSED && tcp != ESTABLISHED);
    wire [15:0] l4_size = (udp ? 8 : 20) + payload_len;
    wire [15:0] ip_size = 20 + l4_size;
    wire [15:0] proto = udp ? 17 : 6;
    wire [15:0] tx_size = arp ? 42 : 14 + ip_size;
    wire [15:0] header_len = udp ? 42 : 54;
    wire [15:0] window_size = 512;

    // 解码未带 VLAN 的 Ethernet II，IPv4 首部限定为20字节。
    wire [47:0] src_mac = {head[6], head[7], head[8], head[9], head[10], head[11]};
    wire [15:0] eth_type = {head[12], head[13]};
    wire [15:0] ip_len = {head[16], head[17]};
    wire [31:0] src_ip = {head[26], head[27], head[28], head[29]};
    wire [31:0] dst_ip = {head[30], head[31], head[32], head[33]};
    wire [15:0] src_port = {head[34], head[35]};
    wire [15:0] dst_port = {head[36], head[37]};
    wire [31:0] in_seq = {head[38], head[39], head[40], head[41]};
    wire [31:0] in_ack = {head[42], head[43], head[44], head[45]};
    wire [7:0] in_flags = head[47];
    wire [15:0] tcp_bytes = {10'b0, head[46][7:4], 2'b00};
    wire [15:0] payload_size = ip_len - 20 - tcp_bytes;
    wire [15:0] udp_size = {head[38], head[39]};
    wire match_peer = src_ip == remote_ip && src_port == remote_port;
    wire addressed = dst_ip == local_ip || (udp && (dst_ip == 32'hffffffff || dst_ip == peer_ip));

    function automatic [15:0] fold(input [31:0] sum);
        logic [16:0] v;
        begin
            v = sum[31:16] + sum[15:0];
            fold = ~(v[15:0] + v[16]);
        end
    endfunction

    function automatic [31:0] ip_words(input [31:0] ip);
        ip_words = {16'b0, ip[31:16]} + ip[15:0];
    endfunction

    wire [31:0] pseudo_rx = ip_words(src_ip) + ip_words(dst_ip) + proto + ip_len - 20;
    wire [31:0] pseudo_tx = ip_words(local_ip) + ip_words(remote_ip) + proto + l4_size;
    wire [15:0] ip_check = fold(32'h4500 + ip_size + 16'h4000 + 16'h4000 + proto
                                   + ip_words(local_ip) + ip_words(remote_ip));
    wire [31:0] base_sum = pseudo_tx + local_port + remote_port +
        (udp ? {16'b0, l4_size} : ip_words(seq_num) + ip_words(ack_num)
          + 16'h5000 + flags + window_size);

    // 帧头按网络字节序输出。ARP 只应答发往本机的查询。
    wire [111:0] ethernet = {arp ? src_mac : remote_mac, mac, arp ? 16'h0806 : 16'h0800};
    wire [223:0] arp_header = {64'h0001080006040002, mac, local_ip, src_mac, head[28], head[29], head[30], head[31]};
    wire [159:0] ip_header = {16'h4500, ip_size, 32'h00004000, 8'h40,
                               proto[7:0], ip_check, local_ip, remote_ip};
    wire [159:0] transport = udp
        ? {local_port, remote_port, l4_size, checksum, 96'b0}
        : {local_port, remote_port, seq_num, ack_num, 8'h50, flags, window_size, checksum, 16'b0};

    assign mac_tx_valid = state == EMIT;
    assign mac_tx_last = mac_tx_valid && pos == tx_size - 1;
    assign connected = tcp == ESTABLISHED;
    assign cmd_ready = state == IDLE && !waiting;
    assign ready = cmd_ready && (udp || connected);
    assign mac_rx_ready = state == LOAD || (state == IDLE && !send && !connect && !close
                                              && !(waiting && timer >= TIMEOUT));
    assign rx_valid = state == DELIVER;
    assign rx_last = rx_valid && pos == data_end - 1;
    assign rx_byte = rx_mem[pos];

    always_comb begin
        if (pos < 14) mac_tx_byte = ethernet[111 - pos*8 -: 8];
        else if (arp) mac_tx_byte = arp_header[223 - (pos-14)*8 -: 8];
        else if (pos < 34) mac_tx_byte = ip_header[159 - (pos-14)*8 -: 8];
        else if (pos < header_len) mac_tx_byte = transport[159 - (pos-34)*8 -: 8];
        else mac_tx_byte = tx_mem[(pos - header_len) & 511];
    end

    task automatic transmit(
        input [7:0] control,
        input [9:0] n
    );
        begin
            arp <= 0;
            flags <= control;
            payload_len <= n;
            state <= PREPARE;
            pos <= 0;
        end
    endtask

    task automatic disconnect;
        begin
            tcp <= CLOSED;
            outstanding <= 0;
            timer <= 0;
            state <= IDLE;
            pos <= 0;
        end
    endtask

    // 本示例以帧为单位串行收发。确认超时后释放连接，由应用决定是否重连。
    always_ff @(posedge clk) begin
        sent <= 0;
        fault <= 0;
        if (tx_we && ready) tx_mem[tx_addr] <= tx_byte;
        if (rst) begin
            disconnect();
            seq_num <= INITIAL_SEQ;
            ack_num <= 0;
            arp <= 0;
            bad <= 0;
        end else begin
            if (!waiting) timer <= 0;
            else if (timer < TIMEOUT) timer <= timer + 1;
            case (state)
                IDLE, LOAD: begin
                    if (state == IDLE && (connect || close || send)) begin
                        if (connect && !udp && mode == 0 && tcp == CLOSED) begin
                            remote_mac <= peer_mac;
                            remote_ip <= peer_ip;
                            remote_port <= peer_port;
                            ack_num <= 0;
                            tcp <= SYN_SENT;
                            transmit(8'h02, 0);
                        end else if (close && connected && !waiting) begin
                            tcp <= FIN_WAIT;
                            transmit(8'h11, 0);
                        end else if (send && ready && length > 0 && length <= 512) begin
                            if (udp) begin
                                remote_mac <= mode == 3 ? {25'h00200bc, peer_ip[22:0]} : peer_mac;
                                remote_ip <= peer_ip;
                                remote_port <= peer_port;
                            end else outstanding <= length;
                            transmit(8'h18, length);
                        end else fault <= 1;
                    end else if (mac_rx_valid && mac_rx_ready) begin
                        // 分字节累加校验和。奇数长度的末字节放高八位，忽略MAC填充。
                        if (pos < 54) head[pos] <= mac_rx_byte;
                        if (pos < 1536) rx_mem[pos] <= mac_rx_byte;
                        if (pos == 0) begin
                            bad <= mac_rx_error;
                            ip_sum <= 0;
                            l4_sum <= 0;
                        end else if (mac_rx_error || pos >= 1536) bad <= 1;
                        if (pos >= 14 && pos < 34)
                            ip_sum <= ip_sum + (pos[0] ? {8'b0, mac_rx_byte} : {mac_rx_byte, 8'b0});
                        if (pos >= 34 && pos < 14 + ip_len)
                            l4_sum <= l4_sum + (pos[0] ? {8'b0, mac_rx_byte} : {mac_rx_byte, 8'b0});
                        if (pos < 1536) pos <= pos + 1;
                        state <= mac_rx_last ? DECODE : LOAD;
                    end else if (state == IDLE && waiting && timer >= TIMEOUT) begin
                        fault <= 1;
                        disconnect();
                    end
                end

                DECODE: begin
                    state <= IDLE;
                    pos <= 0;
                    if (!bad && pos >= 42 && eth_type == 16'h0806 &&
                        {head[14], head[15], head[16], head[17], head[18], head[19],
                         head[20], head[21]} == 64'h0001080006040001 && in_seq == local_ip) begin
                        arp <= 1;
                        state <= EMIT;
                    end else if (!bad && pos >= 42 && eth_type == 16'h0800 && head[14] == 8'h45 &&
                        ({head[20], head[21]} & 16'h3fff) == 0 && ip_len <= 1500 &&
                        pos >= 14 + ip_len && addressed && head[23] == proto && dst_port == local_port &&
                        fold(ip_sum) == 0 && (fold(l4_sum + pseudo_rx) == 0 ||
                        (udp && {head[40], head[41]} == 0))) begin
                        source_ip <= src_ip;
                        source_port <= src_port;
                        if (udp && udp_size == ip_len - 20 && udp_size > 8) begin
                            pos <= 42;
                            data_end <= ip_len + 14;
                            state <= DELIVER;
                        end else if (!udp && pos >= 54 && tcp_bytes >= 20 && ip_len >= 20 + tcp_bytes) begin
                            if (mode == 1 && tcp == CLOSED && (in_flags & 8'h17) == 2) begin
                                remote_mac <= src_mac;
                                remote_ip <= src_ip;
                                remote_port <= src_port;
                                ack_num <= in_seq + 1;
                                tcp <= SYN_RCVD;
                                transmit(8'h12, 0);
                            end else if (match_peer && tcp != CLOSED) begin
                                if (in_flags[2]) begin
                                    fault <= 1;
                                    disconnect();
                                end else if (tcp == SYN_SENT && (in_flags & 8'h13) == 8'h12 &&
                                             in_ack == seq_num + 1) begin
                                    seq_num <= in_ack;
                                    ack_num <= in_seq + 1;
                                    tcp <= ESTABLISHED;
                                    transmit(8'h10, 0);
                                end else if (in_flags[4] && !in_flags[1]) begin
                                    if (tcp == SYN_RCVD && in_ack == seq_num + 1 && in_seq == ack_num) begin
                                        seq_num <= in_ack;
                                        tcp <= ESTABLISHED;
                                        if (payload_size > 0 && payload_size <= 512) begin
                                            ack_num <= ack_num + payload_size;
                                            pos <= 34 + tcp_bytes;
                                            data_end <= ip_len + 14;
                                            state <= DELIVER;
                                        end
                                    end else if (tcp == ESTABLISHED) begin
                                        if (outstanding != 0 && in_ack == seq_num + outstanding) begin
                                            seq_num <= in_ack;
                                            outstanding <= 0;
                                            sent <= 1;
                                        end
                                        if (in_seq != ack_num || payload_size > 512) transmit(8'h10, 0);
                                        else if (payload_size != 0) begin
                                            ack_num <= ack_num + payload_size;
                                            pos <= 34 + tcp_bytes;
                                            data_end <= ip_len + 14;
                                            state <= DELIVER;
                                        end else if (in_flags[0] && outstanding == 0) begin
                                            ack_num <= ack_num + 1;
                                            tcp <= LAST_ACK;
                                            transmit(8'h11, 0);
                                        end
                                    end else if (tcp == LAST_ACK && in_ack == seq_num + 1) begin
                                        seq_num <= in_ack;
                                        disconnect();
                                    end else if ((tcp == FIN_WAIT && in_ack == seq_num + 1) || tcp == WAIT_FIN) begin
                                        seq_num <= in_ack;
                                        tcp <= WAIT_FIN;
                                        if (in_flags[0] && in_seq == ack_num) begin
                                            ack_num <= ack_num + 1;
                                            tcp <= CLOSED;
                                            transmit(8'h10, 0);
                                        end
                                    end
                                end
                            end
                        end
                    end
                end

                DELIVER: if (rx_last) begin
                    pos <= 0;
                    if (udp) state <= IDLE;
                    else transmit(8'h10, 0);
                end else pos <= pos + 1;

                PREPARE: begin
                    tx_sum <= base_sum;
                    state <= SUM;
                end
                SUM: if (pos < payload_len) begin
                    tx_sum <= tx_sum + (pos[0] ? {8'b0, tx_mem[pos[8:0]]} : {tx_mem[pos[8:0]], 8'b0});
                    pos <= pos + 1;
                end else begin
                    checksum <= udp && fold(tx_sum) == 0 ? 16'hffff : fold(tx_sum);
                    pos <= 0;
                    state <= EMIT;
                end
                EMIT: if (mac_tx_ready) begin
                    if (mac_tx_last) begin
                        sent <= udp && !arp;
                        pos <= 0;
                        state <= IDLE;
                        arp <= 0;
                    end else pos <= pos + 1;
                end
                default: disconnect();
            endcase
        end
    end
endmodule
