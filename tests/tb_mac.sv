`timescale 1ns/1ps
module tb_mac;
    bit clk, rst = 1, udp, connect, close;
    always #5 clk = !clk;
    bit [1:0] we, send;
    bit [8:0] addr;
    bit [7:0] data;
    wire [1:0] up, ready, sent, fault, valid, last, in_ready, out_valid, out_last;
    wire [7:0] rx [0:1];
    wire [7:0] out_data [0:1];
    integer n [0:1];

    // 两个 MAC 用户口交叉连接，分别模拟主动和被动端。
    for (genvar i = 0; i < 2; i++) begin : endpoint
        mac_socket #(.TIMEOUT(2000)) dut (
            .clk(clk),
            .rst(rst),
            .mode(udp ? 2'd2 : i == 0 ? 2'd0 : 2'd1),
            .mac(i == 0 ? 48'h020000000001 : 48'h020000000002),
            .local_ip(i == 0 ? 32'hc0a80101 : 32'hc0a80102),
            .local_port(i == 0 ? 16'd5001 : 16'd5002),
            .peer_mac(i == 1 ? 48'h020000000001 : 48'h020000000002),
            .peer_ip(i == 1 ? 32'hc0a80101 : 32'hc0a80102),
            .peer_port(i == 1 ? 16'd5001 : 16'd5002),
            .connect(connect && i == 0),
            .close(close && i == 0),
            .connected(up[i]),
            .cmd_ready(),
            .ready(ready[i]),
            .tx_we(we[i]),
            .tx_addr(addr),
            .tx_byte(data),
            .send(send[i]),
            .length(10'd5),
            .sent(sent[i]),
            .fault(fault[i]),
            .rx_valid(valid[i]),
            .rx_byte(rx[i]),
            .rx_last(last[i]),
            .source_ip(),
            .source_port(),
            .mac_rx_valid(out_valid[1-i]),
            .mac_rx_byte(out_data[1-i]),
            .mac_rx_last(out_last[1-i]),
            .mac_rx_error(1'b0),
            .mac_rx_ready(in_ready[i]),
            .mac_tx_valid(out_valid[i]),
            .mac_tx_byte(out_data[i]),
            .mac_tx_last(out_last[i]),
            .mac_tx_ready(in_ready[1-i])
        );

        always @(posedge clk) begin
            if (rst) n[i] = 0;
            else if (fault[i]) $fatal(1, "network fault %d", i);
            else if (valid[i]) begin
                if (rx[i] !== n[i] + 17 || last[i] !== (n[i] == 4)) $fatal(1, "payload");
                n[i] = n[i] + 1;
            end
        end
    end

    task automatic send_frame(input integer k);
        begin
            wait (ready[k]);
            for (integer j = 0; j < 5; j = j + 1) begin
                @(negedge clk);
                we[k] = 1;
                addr = j;
                data = 17 + j;
            end
            @(negedge clk);
            we = 0;
            send[k] = 1;
            @(negedge clk);
            send = 0;
            wait (sent[k]);
            wait (n[1-k] == 5);
            repeat (5) @(negedge clk);
        end
    endtask

    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        connect = 1;
        @(negedge clk);
        connect = 0;
        wait (&up);
        send_frame(0);
        send_frame(1);
        close = 1;
        @(negedge clk);
        close = 0;
        wait (endpoint[0].dut.tcp == 0 && endpoint[1].dut.tcp == 0);
        rst = 1;
        udp = 1;
        repeat (5) @(negedge clk);
        rst = 0;
        send_frame(0);
        send_frame(1);
        $display("PASS MAC SOCKET");
        $finish;
    end
    initial #100000 $fatal(1, "timeout");
endmodule
