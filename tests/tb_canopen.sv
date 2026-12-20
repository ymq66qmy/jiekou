`timescale 1ns/1ps
module tb_canopen;
    bit clk, rst = 1, start, inject, drop;
    always #5 clk = !clk;

    bit [15:0] obj;
    bit [2:0] size;
    bit [31:0] value;
    bit [10:0] inject_id;
    bit [3:0] inject_len;
    bit [63:0] inject_data;
    wire [10:0] req_id, rep_id;
    wire [3:0] req_len, rep_len;
    wire [63:0] req_data, rep_data;
    wire req_valid, rep_valid, ready, done;
    wire [2:0] error;
    wire [31:0] result;
    wire [7:0] nmt;

    sdo_client #(32) host (
        .clk(clk),
        .rst(rst),
        .start(start),
        .node(7'd5),
        .obj(obj),
        .sub(8'd0),
        .size(size),
        .value(value),
        .busy(),
        .done(done),
        .error(error),
        .result(result),
        .rx_valid(rep_valid && !drop),
        .rx_ready(),
        .rx_id(rep_id),
        .rx_len(rep_len),
        .rx_data(rep_data),
        .tx_valid(req_valid),
        .tx_ready(ready),
        .tx_id(req_id),
        .tx_len(req_len),
        .tx_data(req_data)
    );

    cia402_node #(1000, 5) drive (
        .clk(clk),
        .rst(rst),
        .rx_valid(inject || req_valid),
        .rx_ready(ready),
        .rx_id(inject ? inject_id : req_id),
        .rx_len(inject ? inject_len : req_len),
        .rx_data(inject ? inject_data : req_data),
        .tx_valid(rep_valid),
        .tx_ready(1'b1),
        .tx_id(rep_id),
        .tx_len(rep_len),
        .tx_data(rep_data),
        .control_word(),
        .status_word(),
        .mode(),
        .target(),
        .actual(),
        .nmt(nmt)
    );

    task automatic exchange(
        input [15:0] index,
        input [2:0] n,
        input [31:0] v,
        input [2:0] expected_error,
        input [31:0] expected_result
    );
        begin
            @(negedge clk);
            obj = index;
            size = n;
            value = v;
            start = 1;
            @(negedge clk);
            start = 0;
            wait (done);
            if (error !== expected_error || result !== expected_result)
                $fatal(1, "object %h error %h result %h", index, error, result);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        if (!rep_valid || rep_id !== 'h705 || rep_data !== 0) $fatal(1, "boot");
        wait (ready);
        @(negedge clk);
        inject = 1;
        inject_len = 2;
        inject_data = 'h0501;
        @(negedge clk);
        inject = 0;
        if (nmt !== 5) $fatal(1, "NMT");
        exchange('h6060, 1, 1, 0, 0);
        exchange('h6040, 2, 6, 0, 0);
        exchange('h6041, 0, 0, 0, 'h21);
        exchange('h6040, 2, 7, 0, 0);
        exchange('h6040, 2, 15, 0, 0);
        exchange('h6041, 0, 0, 0, 'h27);
        exchange('h6041, 2, 1, 3, 'h06010002);
        exchange('h6060, 1, 3, 3, 'h06090030);
        @(negedge clk);
        inject = 1;
        inject_len = 6;
        inject_id = 'h205;
        inject_data = 'h03e8000f;
        @(negedge clk);
        inject = 0;
        if (!rep_valid || rep_id !== 'h185 || rep_data !== 'h03e80027) $fatal(1, "PDO");
        exchange('h6064, 0, 0, 0, 1000);
        drop = 1;
        exchange('h6041, 0, 0, 2, 0);
        $display("PASS CANOPEN RTL");
        $finish;
    end
    initial #20000 $fatal(1, "timeout");
endmodule
