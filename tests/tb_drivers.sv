`timescale 1ns/1ps
module tb_drivers;
    bit clk, rst = 1;
    always #5 clk = !clk;

    bit [3:0] start;
    bit [2:0] op;
    bit [1:0] kind;
    bit [15:0] length_in;
    bit [31:0] dest_ip = 32'hc0a80109;
    bit we, miso;
    bit [10:0] addr;
    bit [7:0] data;
    wire [3:0] cs, sck, mosi, done, error;
    wire [7:0] sensor_out;
    wire [31:0] csr;
    wire valid, last, got, retry;
    wire [7:0] value;
    wire [15:0] count, port_num;
    wire [31:0] source;
    wire [3:0] reason, dlc;
    wire [10:0] id;
    wire [63:0] frame;

    spi_sensor #(100, 25) sensor (
        .clk(clk),
        .rst(rst),
        .start(start[0]),
        .rd(1'b1),
        .addr(7'h12),
        .wdata(8'b0),
        .busy(),
        .done(done[0]),
        .error(error[0]),
        .rdata(sensor_out),
        .cs_n(cs[0]),
        .sck(sck[0]),
        .mosi(mosi[0]),
        .miso(miso)
    );

    lan9252 #(100, 25, 3) esc (
        .clk(clk),
        .rst(rst),
        .start(start[1]),
        .op(op[1:0]),
        .addr(12'h130),
        .size(3'd2),
        .wdata(32'h1234),
        .rdata(csr),
        .busy(),
        .done(done[1]),
        .error(error[1]),
        .cs_n(cs[1]),
        .sck(sck[1]),
        .mosi(mosi[1]),
        .miso(miso)
    );

    mcp2515 #(100, 25, 500, 3) can_drv (
        .clk(clk),
        .rst(rst),
        .start(start[2]),
        .op(op[1:0]),
        .tx_id(11'h123),
        .tx_len(4'd3),
        .tx_data(64'h332211),
        .rx_valid(got),
        .retry(retry),
        .rx_id(id),
        .rx_len(dlc),
        .rx_data(frame),
        .busy(),
        .done(done[2]),
        .error(error[2]),
        .cs_n(cs[2]),
        .sck(sck[2]),
        .mosi(mosi[2]),
        .miso(miso)
    );

    w5500_socket #(100, 25, 3) net (
        .clk(clk),
        .rst(rst),
        .start(start[3]),
        .op(op),
        .sn(3'd0),
        .mode(kind),
        .mac(48'h020000000032),
        .local_ip(32'hc0a80132),
        .gateway(32'hc0a80101),
        .netmask(32'hffffff00),
        .local_port(16'd5000),
        .peer_ip(dest_ip),
        .peer_port(16'd5001),
        .tx_we(we),
        .tx_addr(addr),
        .tx_byte(data),
        .length_in(length_in),
        .count(count),
        .status(),
        .reason(reason),
        .rx_byte(value),
        .rx_valid(valid),
        .rx_last(last),
        .source_ip(source),
        .source_port(port_num),
        .busy(),
        .done(done[3]),
        .error(error[3]),
        .cs_n(cs[3]),
        .sck(sck[3]),
        .mosi(mosi[3]),
        .miso(miso)
    );

    integer device, received = 0;
    always @(posedge clk) begin
        if (valid) begin
            if (value !== received + 1 || last !== (received == 2)) $fatal(1, "RX data");
            received = received + 1;
        end
    end

    task automatic run_cmd(input integer select_dev, input [2:0] cmd);
        begin
            @(negedge clk);
            device = select_dev;
            op = cmd;
            start[device] = 1;
            @(negedge clk);
            start = 0;
        end
    endtask

    // 按模式0驱动MISO，同时逐位核对完整事务。参数从最低有效的n字节中取值。
    task automatic spi_check(
        input integer n,
        input [127:0] expected,
        input [127:0] response
    );
        integer j;
        reg [127:0] observed;
        begin
            observed = 0;
            wait (cs[device] == 0);
            for (j = n * 8 - 1; j >= 0; j = j - 1) begin
                miso = response[j];
                @(posedge sck[device]);
                if (cs[device]) $fatal(1, "CS");
                observed = {observed[126:0], mosi[device]};
                @(negedge sck[device]);
            end
            miso = 0;
            @(posedge cs[device] or posedge sck[device]);
            if (!cs[device] || observed !== expected)
                $fatal(1, "device %d expected %h got %h", device, expected, observed);
        end
    endtask

    task automatic result(input bit failed);
        begin
            wait (done[device]);
            @(negedge clk);
            if (error[device] !== failed) $fatal(1, "result device %d", device);
        end
    endtask

    task automatic command(input [7:0] code);
        begin
            spi_check(4, {24'h00010c, code}, 0);
            spi_check(4, 32'h00010800, 0);
        end
    endtask

    task automatic open_base(input [7:0] mode_byte);
        begin
            run_cmd(3, 1);
            command(16);
            spi_check(4, 'h00020c1f, 0);
            spi_check(5, 'h00040c1388, 0);
            spi_check(4, {24'h00000c, mode_byte}, 0);
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        run_cmd(0, 0);
        spi_check(2, 'h9200, 'h35);
        result(0);
        if (sensor_out !== 8'h35) $fatal(1, "sensor");

        // LAN9252 探测、忙后就绪、掩码读回、写入及超时。
        run_cmd(1, 0);
        spi_check(7, 'h03006400000000, 'h21436587);
        spi_check(7, 'h03007400000000, 'h00000008);
        result(0);
        run_cmd(1, 1);
        spi_check(7, 'h03030400000000, 'h80);
        spi_check(7, 'h03030400000000, 0);
        spi_check(7, 'h020304300102c0, 0);
        spi_check(7, 'h03030400000000, 0);
        spi_check(7, 'h03030000000000, 'h3412ffff);
        result(0);
        if (csr !== 32'h1234) $fatal(1, "CSR");
        run_cmd(1, 2);
        spi_check(7, 'h03030400000000, 0);
        spi_check(7, 'h02030034120000, 0);
        spi_check(7, 'h02030430010280, 0);
        spi_check(7, 'h03030400000000, 0);
        result(0);
        run_cmd(1, 1);
        repeat (3) spi_check(7, 'h03030400000000, 'h80);
        result(1);

        // MCP2515 初始化、忙重试、发送和 RXB1 读取。
        run_cmd(2, 0);
        spi_check(3, 'h020f80, 0);
        spi_check(3, 'h030e00, 'h80);
        spi_check(5, 'h022802ad00, 0);
        spi_check(3, 'h026060, 0);
        spi_check(3, 'h027060, 0);
        spi_check(3, 'h022c00, 0);
        spi_check(3, 'h020f00, 0);
        spi_check(3, 'h030e00, 0);
        result(0);
        run_cmd(2, 1);
        spi_check(3, 'h033000, 8);
        result(0);
        if (!retry) $fatal(1, "TX busy");
        run_cmd(2, 1);
        spi_check(3, 'h033000, 0);
        spi_check(10, 'h02312460000003112233, 0);
        spi_check(1, 'h81, 0);
        result(0);
        run_cmd(2, 2);
        spi_check(3, 'h032c00, 2);
        spi_check(15, {16'h0371, 104'b0}, 'h24600000031122330000000000);
        spi_check(4, 'h052c0200, 0);
        result(0);
        if (!got || id !== 11'h123 || dlc !== 3 || frame !== 64'h332211) $fatal(1, "CAN");

        // W5500 公共参数、UDP 打开、TX 指针回绕。
        run_cmd(3, 0);
        spi_check(4, 'h00390000, 4);
        spi_check(7, 'h000104c0a80101, 0);
        spi_check(7, 'h000504ffffff00, 0);
        spi_check(9, 'h000904020000000032, 0);
        spi_check(7, 'h000f04c0a80132, 0);
        result(0);
        kind = 2;
        open_base(2);
        command(1);
        spi_check(4, 'h00030800, 'h22);
        result(0);
        for (integer i = 0; i < 3; i = i + 1) begin
            we = 1;
            addr = i;
            data = i + 1;
            @(negedge clk);
        end
        we = 0;
        length_in = 3;
        run_cmd(3, 3);
        spi_check(4, 'h00030800, 'h22);
        repeat (2) spi_check(5, 'h0020080000, 2048);
        spi_check(5, 'h0024080000, 'hffff);
        spi_check(4, 'h00000800, 2);
        spi_check(9, 'h000c0cc0a801091389, 0);
        spi_check(6, 'hffff14010203, 0);
        spi_check(5, 'h00240c0002, 0);
        spi_check(4, 'h00020c18, 0);
        command(32);
        spi_check(4, 'h00020800, 16);
        result(0);
        if (count !== 3) $fatal(1, "TX");

        // 接收容量不足时不能提前释放报文。
        for (integer j = 2; j <= 3; j = j + 1) begin
            length_in = j;
            run_cmd(3, 4);
            spi_check(4, 'h00030800, 'h22);
            repeat (2) spi_check(5, 'h0026080000, 11);
            spi_check(5, 'h0028080000, 0);
            spi_check(11, 'h0000180000000000000000, 'hc0a8010913890003);
            if (j == 2) begin
                result(1);
                if (reason !== 7) $fatal(1, "capacity");
            end else begin
                spi_check(6, 'h000818000000, 'h010203);
                spi_check(5, 'h00280c000b, 0);
                command(64);
                result(0);
                if (received != 3 || count !== 3 || source !== dest_ip || port_num !== 5001)
                    $fatal(1, "UDP");
            end
        end

        kind = 0;
        open_base(1);
        command(1);
        spi_check(4, 'h00030800, 'h13);
        spi_check(9, 'h000c0cc0a801091389, 0);
        command(4);
        result(0);
        kind = 1;
        open_base(1);
        command(1);
        spi_check(4, 'h00030800, 'h13);
        command(2);
        result(0);
        kind = 3;
        dest_ip = 32'hef010203;
        open_base(8'h82);
        spi_check(9, 'h00060c01005e010203, 0);
        spi_check(9, 'h000c0cef0102031389, 0);
        command(1);
        spi_check(4, 'h00030800, 'h22);
        result(0);
        $display("PASS SPI DRIVERS");
        $finish;
    end

    initial #2000000 $fatal(1, "timeout on device %d", device);
endmodule
