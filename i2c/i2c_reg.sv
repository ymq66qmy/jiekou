module i2c_reg #(
    parameter CLK = 50000000,               // 系统时钟频率，Hz
    parameter HZ = 100000,                  // 目标总线频率，Hz
    parameter MAX = 16,                     // 单次最多传输的有效数据字节数
    parameter REG_BYTES = 1                 // 寄存器地址宽度，1或2字节
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic start,                      // 空闲时拉高一拍，开始传输
    input logic rd,                         // 1读，0写
    input logic [6:0] addr,                 // 7位从机地址，不含读写位
    input logic [15:0] reg_addr,            // 目标寄存器地址
    input logic [7:0] length,               // 本次传输字节数
    input logic [8*MAX-1:0] wdata,          // 写数据，低字节先发
    output logic [8*MAX-1:0] rdata,         // 读回数据，首字节在最低8位
    output logic busy,                      // 传输进行中
    output logic done,                      // 传输结束，脉冲一拍
    output logic error,                     // 传输失败，done时检查
    output logic [7:0] count,               // 已完成的数据字节数，不含地址
    inout wire scl,                         // 开漏时钟，需要外部上拉
    inout wire sda                          // 开漏数据，需要外部上拉
);

    localparam D = (CLK + 5 * HZ - 1) / (5 * HZ);

    // 总线的位时序状态与当前字节的用途分别编码。
    localparam IDLE = 0, BEGIN_TX = 1, HOLD = 2, LOW = 3, SETUP = 4, HIGH = 5, SAMPLE = 6,
               FALL = 7, RELEASE_DATA = 8, STOP_LOW = 9, STOP_HIGH = 10, FINISH = 11, WAIT_BUS = 12;

    localparam DEV = 0, REGH = 1, REGL = 2, READ_ADDR = 3, DATA = 4;

    integer timer, stretch_timer;

    logic [3:0] state, bitno;
    logic [2:0] part;  // 设备地址、寄存器地址、读地址或数据
    logic sda_low, scl_low, nack;
    logic [7:0] tx_shift, rx_shift;

    wire reading = rd && part == DATA;

    // 开漏输出只主动拉低；释放时由外部上拉电阻拉高。
    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;

    // 用分频计数器推进总线状态。读写参数与数据必须保持到 done。
    always_ff @(posedge clk) begin
        done <= 0;
        if (rst) begin
            state <= IDLE;
            busy <= 0;
            sda_low <= 0;
            scl_low <= 0;
            timer <= 0;
            stretch_timer <= 0;
            error <= 0;
        end else if (state == IDLE) begin
            if (start) begin
                count <= 0;
                error <= 0;
                part <= DEV;
                tx_shift <= {addr, 1'b0};
                bitno <= 0;
                timer <= 3 * D - 1;
                if (length == 0 || length > MAX) begin
                    error <= 1;
                    done <= 1;
                end else begin
                    busy <= 1;
                    state <= WAIT_BUS;
                end
            end

        // 释放时钟后若总线仍为低，则等待从机释放，约10 ms后超时。
        end else if (!scl_low && !scl) begin
            if (stretch_timer >= CLK / 100) begin
                error <= 1;
                done <= 1;
                busy <= 0;
                state <= IDLE;
                sda_low <= 0;
                stretch_timer <= 0;
            end else stretch_timer <= stretch_timer + 1;
        end else if (timer != 0) timer <= timer - 1;
        else begin
            stretch_timer <= 0;
            timer <= D - 1;
            case (state)
                WAIT_BUS: if (!sda) begin
                    error <= 1;
                    state <= FINISH;
                end else state <= BEGIN_TX;
                BEGIN_TX: begin
                    sda_low <= 1;
                    timer <= 2 * D - 1;
                    state <= HOLD;
                end
                HOLD: begin
                    scl_low <= 1;
                    state <= LOW;
                end

                // 低电平阶段准备数据；读最后一个字节时释放 SDA 产生 NACK。
                LOW: begin
                    sda_low <= bitno == 8 ? (reading && count + 1 < length) : (!reading && !tx_shift[7]);
                    state <= SETUP;
                end
                SETUP: begin
                    scl_low <= 0;
                    state <= HIGH;
                end

                // 时钟高电平阶段采样数据或从机应答。
                HIGH: begin
                    if (bitno == 8) nack <= !reading && sda;
                    else begin
                        rx_shift <= {rx_shift[6:0], sda};
                        tx_shift <= tx_shift << 1;
                    end
                    state <= SAMPLE;
                end
                SAMPLE: begin
                    scl_low <= 1;
                    state <= FALL;
                end
                FALL: begin
                    state <= LOW;
                    if (bitno != 8) bitno <= bitno + 1;
                    else begin
                        bitno <= 0;
                        if (nack) begin
                            error <= 1;
                            state <= STOP_LOW;
                        end else case (part)
                            DEV: if (REG_BYTES == 2) begin
                                part <= REGH;
                                tx_shift <= reg_addr[15:8];
                            end else begin
                                part <= REGL;
                                tx_shift <= reg_addr[7:0];
                            end
                            REGH: begin
                                part <= REGL;
                                tx_shift <= reg_addr[7:0];
                            end
                            REGL: if (rd) begin
                                part <= READ_ADDR;
                                tx_shift <= {addr, 1'b1};
                                sda_low <= 0;
                                state <= RELEASE_DATA;
                            end else begin
                                part <= DATA;
                                tx_shift <= wdata[7:0];
                            end
                            READ_ADDR: part <= DATA;
                            DATA: begin
                                if (rd) rdata[count * 8 +: 8] <= rx_shift;
                                count <= count + 1;
                                if (count + 1 == length) state <= STOP_LOW;
                                else tx_shift <= wdata[(count + 1) * 8 +: 8];
                            end
                        endcase
                    end
                end

                // 读寄存器前产生重复起始条件，不在中间发 STOP。
                RELEASE_DATA: begin
                    scl_low <= 0;
                    timer <= 2 * D - 1;
                    state <= WAIT_BUS;
                end
                STOP_LOW: begin
                    sda_low <= 1;
                    state <= STOP_HIGH;
                end
                STOP_HIGH: begin
                    scl_low <= 0;
                    timer <= 2 * D - 1;
                    state <= FINISH;
                end
                FINISH: begin
                    sda_low <= 0;
                    busy <= 0;
                    done <= 1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end

endmodule
