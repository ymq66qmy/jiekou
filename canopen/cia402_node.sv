module cia402_node #(
    parameter CLK = 50000000,               // 心跳周期为CLK拍
    parameter NODE = 5                      // 本地节点号1至127
) (
    input logic clk,                        // 系统时钟
    input logic rst,                        // 同步高电平复位
    input logic rx_valid,                   // 输入帧有效，保持至握手
    output logic rx_ready,                  // 可接收一帧
    input logic [10:0] rx_id,               // 输入帧标识符
    input logic [3:0] rx_len,               // 输入帧长度
    input logic [63:0] rx_data,             // 输入帧，最低字节在先
    output logic tx_valid,                  // 输出帧有效
    input logic tx_ready,                   // 对端已接收输出帧
    output logic [10:0] tx_id,              // 输出帧标识符
    output logic [3:0] tx_len,              // 输出帧长度
    output logic [63:0] tx_data,            // 输出帧，最低字节在先
    output logic [15:0] control_word,       // 控制字6040
    output logic [15:0] status_word,        // 状态字6041
    output logic [7:0] mode,                // 工作模式6060
    output logic [31:0] target,             // 目标位置607A
    output logic [31:0] actual,             // 模拟实际位置6064
    output logic [7:0] nmt                  // 网络管理状态
);

    localparam [10:0] HEART = 11'h700 + NODE;
    wire [7:0] cmd = rx_data[7:0];
    wire [15:0] idx = rx_data[23:8];
    wire [7:0] sub = rx_data[31:24];
    wire [31:0] val = rx_data[63:32];
    logic [31:0] object_value, abort_code;
    logic [7:0] upload;
    logic read_only;
    integer ticks;

    // 教学用状态转换，仅更新对象字典，不连接实际功率输出。
    function automatic [15:0] next_status(
        input [15:0] old_status,
        input [15:0] cw
    );
        begin
            next_status = old_status;
            if (!cw[1] || !cw[2]) next_status = 16'h40;
            else if (cw[2:0] == 6) next_status = 16'h21;
            else if (cw[3:0] == 15 && (old_status == 16'h23 || old_status == 16'h27))
                next_status = 16'h27;
            else if (cw[3:0] == 7 && old_status != 16'h40) next_status = 16'h23;
        end
    endfunction

    wire [15:0] pdo_status = next_status(status_word, rx_data[15:0]);
    wire [31:0] pdo_actual = pdo_status == 16'h27 && mode == 1 ? rx_data[47:16] : actual;
    assign rx_ready = !tx_valid && ticks < CLK - 1;

    // 读应答命令同时编码对象宽度。下载命令与它相差 0x20。
    always_comb begin
        read_only = 0;
        abort_code = 0;
        object_value = 0;
        upload = 8'h4b;
        case (idx)
            16'h6040: object_value = control_word;
            16'h6041: begin
                object_value = status_word;
                read_only = 1;
            end
            16'h6060, 16'h6061: begin
                upload = 8'h4f;
                object_value = mode;
                read_only = idx == 16'h6061;
            end
            16'h607a, 16'h6064: begin
                upload = 8'h43;
                read_only = idx == 16'h6064;
                object_value = read_only ? actual : target;
            end
            default: abort_code = 32'h06020000;
        endcase

        if (abort_code == 0) begin
            if (sub != 0) abort_code = 32'h06090011;
            else if (cmd != 8'h40) begin
                if (read_only) abort_code = 32'h06010002;
                else if (cmd != upload - 8'h20) abort_code = 32'h06070010;
                else if (idx == 16'h6060 && val[7:0] != 1) abort_code = 32'h06090030;
            end
        end
    end

    task automatic boot;
        begin
            control_word <= 0;
            status_word <= 16'h40;
            mode <= 0;
            target <= 0;
            actual <= 0;
            nmt <= 127;
            ticks <= 0;
            tx_valid <= 1;
            tx_id <= HEART;
            tx_len <= 1;
            tx_data <= 0;
        end
    endtask

    always_ff @(posedge clk) begin
        if (rst) boot();
        else begin
            if (ticks < CLK - 1) ticks <= ticks + 1;
            if (tx_valid) begin
                if (tx_ready) tx_valid <= 0;
            end else if (ticks >= CLK - 1) begin
                ticks <= 0;
                tx_valid <= 1;
                tx_id <= HEART;
                tx_len <= 1;
                tx_data <= nmt;
            end else if (rx_valid && rx_ready) begin
                if (rx_id == 0 && rx_len == 2 && (rx_data[15:8] == 0 || rx_data[15:8] == NODE)) begin
                    case (cmd)
                        1: nmt <= 5;
                        2, 128: begin
                            nmt <= cmd == 2 ? 4 : 127;
                            control_word <= 0;
                            status_word <= 16'h40;
                        end
                        129, 130: boot();
                        default: ;
                    endcase
                end else if (rx_id == 11'h200 + NODE && rx_len == 6 && nmt == 5) begin
                    // 固定 PDO 映射。返回本帧更新后的状态和模拟位置。
                    control_word <= rx_data[15:0];
                    status_word <= pdo_status;
                    target <= rx_data[47:16];
                    actual <= pdo_actual;
                    tx_valid <= 1;
                    tx_id <= 11'h180 + NODE;
                    tx_len <= 6;
                    tx_data <= {16'b0, pdo_actual, pdo_status};
                end else if (rx_id == 11'h600 + NODE && rx_len == 8 && nmt != 4 && cmd != 8'h80) begin
                    tx_valid <= 1;
                    tx_id <= 11'h580 + NODE;
                    tx_len <= 8;
                    if (abort_code != 0) tx_data <= {abort_code, sub, idx, 8'h80};
                    else if (cmd == 8'h40) tx_data <= {object_value, sub, idx, upload};
                    else begin
                        tx_data <= {32'b0, sub, idx, 8'h60};
                        case (idx)
                            16'h6040: begin
                                control_word <= val[15:0];
                                status_word <= next_status(status_word, val[15:0]);
                            end
                            16'h6060: mode <= val[7:0];
                            16'h607a: target <= val;
                            default: ;
                        endcase
                    end
                end
            end
        end
    end
endmodule
