module config_example (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic go,                         // 启动写入校验，脉冲一拍
    inout wire scl,                         // 开漏时钟，需要外部上拉
    inout wire sda,                         // 开漏数据，需要外部上拉
    output logic done,                      // 传输结束，脉冲一拍
    output logic passed                     // 读回值匹配，done时检查
);

    logic [1:0] state;

    wire [7:0] value, count;
    wire busy, finish, error;

    i2c_reg #(.MAX(1)) master (
        .clk(clk),
        .rst(rst),
        .start((state == 0 && go) || state == 2),
        .rd(state >= 2),
        .addr(7'h50),
        .reg_addr(16'h12),
        .length(8'd1),
        .wdata(8'h35),
        .rdata(value),
        .busy(busy),
        .done(finish),
        .error(error),
        .count(count),
        .scl(scl),
        .sda(sda)
    );

    // 先写入测试值，收到写完成脉冲后再读回同一寄存器。
    always_ff @(posedge clk) begin
        done <= 0;
        if (rst) begin
            state <= 0;
            passed <= 0;
        end else case (state)
            0: if (go) begin
                state <= 1;
                passed <= 0;
            end
            1: if (finish) begin
                if (error) begin
                    done <= 1;
                    state <= 0;
                end else state <= 2;
            end
            2: state <= 3;
            3: if (finish) begin
                state <= 0;
                done <= 1;
                passed <= !error && value == 8'h35;
            end
        endcase
    end

endmodule
