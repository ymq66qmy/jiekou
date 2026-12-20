module canopen_dual #(
    parameter CLK = 50000000,               // 逻辑时钟频率，Hz
    parameter HZ = 2000000,                 // SPI时钟上限，Hz
    parameter KBPS_A = 500,                 // 从站总线速率
    parameter KBPS_B = 250,                 // 客户端总线速率
    parameter NODE = 5,                     // A路本地节点号
    parameter AUTO_CONFIG = 0,              // 置1后启动时自动写模式并读状态
    parameter REMOTE = 2                    // 自动配置的远端节点号
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    output logic a_online,                  // 初始化完成
    output logic a_fault,                   // 初始化失败或发送阻塞超限
    output logic a_cs_n,                    // 片选，低有效
    output logic a_sck,                     // SPI时钟
    output logic a_mosi,                    // 主机串行输出
    input logic a_miso,                     // 从机串行输入
    output logic b_online,                  // 初始化完成
    output logic b_fault,                   // 初始化失败或发送阻塞超限
    output logic b_cs_n,                    // 片选，低有效
    output logic b_sck,                     // SPI时钟
    output logic b_mosi,                    // 主机串行输出
    input logic b_miso,                     // 从机串行输入
    output logic [15:0] control_word,       // 控制字6040
    output logic [15:0] status_word,        // 状态字6041
    output logic [7:0] mode,                // 工作模式6060
    output logic [31:0] target,             // 目标位置607A
    output logic [31:0] actual,             // 模拟实际位置6064
    output logic [7:0] nmt,                 // 网络管理状态
    input logic start,                      // 启动一笔SDO请求
    input logic [6:0] node,                 // 目标节点号1至127
    input logic [15:0] obj,                 // 对象索引
    input logic [7:0] sub,                  // 子索引
    input logic [2:0] size,                 // 0读，1至4写入字节数
    input logic [31:0] value,               // 写入数据，低字节有效
    output logic busy,                      // 客户端正在等待
    output logic done,                      // 请求结束脉冲
    output logic [2:0] error,               // 0成功，1参数，2超时，3终止，4命令错误，5链路故障
    output logic [31:0] result              // 读回值或SDO终止码
);

    // 两套独立物理接口，没有跨总线转发。
    wire a_tx_valid, a_tx_ready, a_rx_valid, a_rx_ready;
    wire [10:0] a_tx_id, a_rx_id;
    wire [3:0] a_tx_len, a_rx_len;
    wire [63:0] a_tx_data, a_rx_data;
    canopen_can_link #(CLK, HZ, KBPS_A) link_a (
        .clk(clk),
        .rst(rst),
        .rx_valid(a_rx_valid),
        .rx_ready(a_rx_ready),
        .rx_id(a_rx_id),
        .rx_len(a_rx_len),
        .rx_data(a_rx_data),
        .tx_valid(a_tx_valid),
        .tx_ready(a_tx_ready),
        .tx_id(a_tx_id),
        .tx_len(a_tx_len),
        .tx_data(a_tx_data),
        .online(a_online),
        .fault(a_fault),
        .cs_n(a_cs_n),
        .sck(a_sck),
        .mosi(a_mosi),
        .miso(a_miso)
    );

    wire b_tx_valid, b_tx_ready, b_rx_valid, b_rx_ready;
    wire [10:0] b_tx_id, b_rx_id;
    wire [3:0] b_tx_len, b_rx_len;
    wire [63:0] b_tx_data, b_rx_data;
    canopen_can_link #(CLK, HZ, KBPS_B) link_b (
        .clk(clk),
        .rst(rst),
        .rx_valid(b_rx_valid),
        .rx_ready(b_rx_ready),
        .rx_id(b_rx_id),
        .rx_len(b_rx_len),
        .rx_data(b_rx_data),
        .tx_valid(b_tx_valid),
        .tx_ready(b_tx_ready),
        .tx_id(b_tx_id),
        .tx_len(b_tx_len),
        .tx_data(b_tx_data),
        .online(b_online),
        .fault(b_fault),
        .cs_n(b_cs_n),
        .sck(b_sck),
        .mosi(b_mosi),
        .miso(b_miso)
    );

    cia402_node #(CLK, NODE) local_drive (
        .clk(clk),
        .rst(rst),
        .rx_valid(a_rx_valid),
        .rx_ready(a_rx_ready),
        .rx_id(a_rx_id),
        .rx_len(a_rx_len),
        .rx_data(a_rx_data),
        .tx_valid(a_tx_valid),
        .tx_ready(a_tx_ready),
        .tx_id(a_tx_id),
        .tx_len(a_tx_len),
        .tx_data(a_tx_data),
        .control_word(control_word),
        .status_word(status_word),
        .mode(mode),
        .target(target),
        .actual(actual),
        .nmt(nmt)
    );

    // 可选自动写入模式并读取状态字。首笔失败则退出，不执行使能动作。
    logic [1:0] phase;
    logic previous_fault;
    wire [2:0] client_error;
    wire active, completed;
    wire automatic_request = phase < 2;
    wire submit = b_online && !active && !completed && (automatic_request || start);
    assign busy = active || automatic_request || !b_online || completed;
    assign error = b_fault ? 3'd5 : client_error;
    assign done = (b_fault && !previous_fault) || (completed && (phase != 0 || error != 0));

    always_ff @(posedge clk) begin
        previous_fault <= !rst && b_fault;
        if (rst) phase <= AUTO_CONFIG ? 0 : 2;
        else if (completed && automatic_request)
            phase <= error == 0 ? phase + 1 : 2;
    end

    sdo_client #(CLK / 2) client (
        .clk(clk),
        .rst(rst || b_fault),
        .rx_valid(b_rx_valid),
        .rx_ready(b_rx_ready),
        .rx_id(b_rx_id),
        .rx_len(b_rx_len),
        .rx_data(b_rx_data),
        .tx_valid(b_tx_valid),
        .tx_ready(b_tx_ready),
        .tx_id(b_tx_id),
        .tx_len(b_tx_len),
        .tx_data(b_tx_data),
        .start(submit),
        .node(automatic_request ? REMOTE[6:0] : node),
        .obj(automatic_request ? (phase == 0 ? 16'h6060 : 16'h6041) : obj),
        .sub(automatic_request ? 8'b0 : sub),
        .size(automatic_request ? (phase == 0 ? 3'd1 : 3'd0) : size),
        .value(automatic_request ? 32'd1 : value),
        .busy(active),
        .done(completed),
        .error(client_error),
        .result(result)
    );
endmodule
