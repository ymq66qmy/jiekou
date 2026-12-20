module pwm #(
    parameter PERIOD = 2500                 // 一个周期包含的系统时钟拍数
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步复位，高有效
    input logic [31:0] duty,                // 每周期的高电平拍数
    output logic wave                       // 脉宽调制输出
);

    logic [31:0] phase, width;

    assign wave = phase < width;

    // 只在周期边界更新占空比，避免中途改写产生窄脉冲。
    always_ff @(posedge clk) begin
        if (rst) begin
            phase <= 0;
            width <= 0;
        end else if (phase == PERIOD - 1) begin
            phase <= 0;
            width <= duty;
        end else phase <= phase + 1;
    end

endmodule
