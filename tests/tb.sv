`timescale 1ns/1ps
module tb;
    bit clk, rst = 1, start;
    always #5 clk = !clk;

    // 串口自环，连续发送三个字节并检查空闲分帧。
    wire tx, ready, strobe, idle, done, err, ov;
    wire [15:0] count;
    wire [7:0] rx;
    integer n = 0;
    uart #(1000, 100, 20) u (
        .clk(clk),
        .rst(rst),
        .start(start),
        .length(16'd3),
        .data(8'ha5),
        .valid(1'b1),
        .ready(ready),
        .tx(tx),
        .done(done),
        .rx(tx),
        .received(rx),
        .strobe(strobe),
        .frame_error(err),
        .idle(idle),
        .count(count),
        .overflow(ov)
    );
    always @(posedge clk) if (strobe) begin
        if (rx !== 8'ha5) $fatal(1, "uart data");
        n = n + 1;
    end

    // 四种时钟模式分别执行 SPI 自环。
    wire [3:0] complete;
    for (genvar i = 0; i < 4; i++) begin : g
        wire m, rd, busy, cs, sck, v, d;
        wire [7:0] q;
        integer k = 0;
        bit second;
        always @(posedge clk) if (rd) second <= 1;
        spi #(1000, 100, i/2, i%2) s (
            .clk(clk),
            .rst(rst),
            .start(start),
            .length(16'd2),
            .valid(1'b1),
            .data(!second ? 8'ha5 : 8'h32),
            .ready(rd),
            .received(q),
            .strobe(v),
            .done(d),
            .busy(busy),
            .cs_n(cs),
            .sck(sck),
            .mosi(m),
            .miso(m)
        );
        always @(posedge clk) if (v) begin
            if (q !== (k == 0 ? 8'ha5 : 8'h32)) $fatal(1, "spi %d", i);
            k = k + 1;
        end
        assign complete[i] = k == 2 && cs;
    end

    // 用上拉线和开漏驱动模拟 I2C 从机。
    tri1 scl, sda;
    bit sink;
    assign sda = sink ? 1'b0 : 1'bz;
    wire [15:0] data;
    wire ib, id, ie;
    wire [7:0] ic;
    i2c_reg #(10000000, 100000, 2) m (
        .clk(clk),
        .rst(rst),
        .start(start),
        .rd(1'b1),
        .addr(7'h50),
        .reg_addr(16'h12),
        .length(8'd2),
        .wdata(16'h0),
        .rdata(data),
        .busy(ib),
        .done(id),
        .error(ie),
        .count(ic),
        .scl(scl),
        .sda(sda)
    );

    // 核对主机发送的一个字节，并在第九个时钟应答。
    task automatic ack(input [7:0] expected);
        reg [7:0] q;
        begin
            repeat (8) begin
                @(posedge scl);
                q = {q[6:0], sda};
            end
            if (q !== expected) $fatal(1, "i2c got %h", q);
            @(negedge scl);
            sink = 1;
            @(negedge scl);
            sink = 0;
        end
    endtask

    // 向主机返回数据，最后一个字节必须收到 NACK。
    task automatic offer(
        input [7:0] v,
        input bit final_byte
    );
        integer j;
        begin
            for (j = 7; j >= 0; j = j - 1) begin
                sink = !v[j];
                @(negedge scl);
            end
            sink = 0;
            @(posedge scl);
            if (sda !== final_byte) $fatal(1, "ack");
            @(negedge scl);
        end
    endtask
    bit iok, uok;
    initial begin
        @(negedge sda);
        ack(8'ha0);
        ack(8'h12);
        @(negedge sda);
        ack(8'ha1);
        offer(8'h35, 0);
        offer(8'hf2, 1);
        wait (id);
        if ({ie, ic, data} !== 25'h002f235) $fatal(1, "i2c");
        iok = 1;
    end
    initial begin
        wait (idle);
        if (n != 3 || count !== 3 || ov || err) $fatal(1, "uart");
        uok = 1;
    end

    // 对1到4路逐一发送11个字节，覆盖不完整的最后一组。
    wire [3:0] lanes_ok;
    for (genvar L = 1; L <= 4; L++) begin : lp
        wire [8*L-1:0] lanes;
        wire [L-1:0] keep;
        wire beat, last, rr, v, e, tr;
        wire [7:0] out;
        logic [7:0] a = 0, b = 0;
        csi_tx #(L) packer (
            .clk(clk),
            .rst(rst),
            .valid(a < 11),
            .last(a == 10),
            .data(a),
            .lanes(lanes),
            .keep(keep),
            .beat(beat),
            .eop(last),
            .downstream_ready(rr),
            .ready(tr)
        );
        csi_rx #(L) unpacker (
            .clk(clk),
            .rst(rst),
            .beat(beat),
            .eop(last),
            .lanes(lanes),
            .keep(keep),
            .ready(rr),
            .data(out),
            .valid(v),
            .last(e)
        );
        always @(posedge clk) if (!rst) begin
            if (tr && a < 11) a <= a + 1;

            if (v) begin
                if (out !== b || e !== (b == 10)) $fatal(1, "lanes");
                b <= b + 1;
            end
        end
        assign lanes_ok[L-1] = b == 11;
    end

    // 左右声道使用不同数据，检查声道顺序。
    wire bc, ws, sd, audio_v;
    wire [31:0] audio;
    i2s #(16, 2) audio_test (
        .clk(clk),
        .rst(rst),
        .sd_in(sd),
        .samples(32'h1234abcd),
        .bclk(bc),
        .ws(ws),
        .sd_out(sd),
        .strobe(audio_v),
        .captured(audio)
    );
    bit audio_ok;
    always @(posedge clk) if (audio_v && audio === 32'h1234abcd) audio_ok <= 1;
    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (uok && iok && &complete && &lanes_ok && audio_ok);
        $display("PASS RTL");
        $finish;
    end
    initial #200000 $fatal(1, "timeout");
endmodule
