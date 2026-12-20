# MCP2515 经典 CAN

**工程源文件**　[can_link.sv](can_link.sv)、[can_spi.sv](can_spi.sv)、[can_spi_packet.sv](can_spi_packet.sv)、[mcp2515.sv](mcp2515.sv)

**本地调用关系**　can_link → mcp2515 → can_spi_packet → can_spi。将本目录所有 .sv 文件加入工程即可，子模块无需重复例化。

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|can_link|CLK|50000000|逻辑时钟频率，Hz|
|can_link|HZ|2000000|SPI时钟上限，Hz|
|can_link|KBPS|500|CAN速率，kbit/s|
|can_link|RETRIES|1000|TXB0忙的重试次数|

建议从 2 MHz 开始，连接 MCP2515 的 SCK、SI、SO、CS。控制器 TXCAN/RXCAN 经电平兼容的 CAN 收发器接双绞线。两端各 120 Ω，确认控制器晶振、模块电压和收发器待机脚。先硬复位并等待振荡器稳定。至少需要另一个同速、正常模式节点提供 ACK。

本模块只支持 16 MHz 晶振。SJW=1 TQ，Sync=1、Prop=6、PS1=6、PS2=3，共 16 TQ，采样点 81.25%。速率为 Fosc/[2×(BRP+1)×16]。

|kbps|CNF1|CNF2|CNF3|
|---|---|---|---|
|125|03|AD|02|
|250|01|AD|02|
|500|00|AD|02|

KBPS 用十进制填写，三个 CNF 寄存器值为十六进制。1 Mbit/s、8 MHz 晶振需重算分段和采样点，初始化状态机会拒绝其他速率。CAN FD 不适用。

所有帧采用 11 位标识符，最多 8 字节，最低字节最先传输。下表适用于直接调用 mcp2515。使用 can_link 时，由模块自动发出这些命令。

|mcp2515 的 op|功能|done 时读取|
|---|---|---|
|0|写入位时序并进入正常模式|error 为 1 表示参数不合法或模式切换超时|
|1|向 TXB0 写 tx_id、tx_len、tx_data 并请求发送|retry 为 1 时保留原帧重试，成功仅表示交给控制器|
|2|轮询 RXB0、RXB1|rx_valid 为 1 时使用 rx_id、rx_len、rx_data|

can_link 自动执行以上步骤。发送时一直保持 tx_valid 及帧内容直到 tx_ready，接收时用 rx_ready 取走暂存帧。持续阻塞会造成硬件接收溢出，重复发送忙超过 RETRIES 会锁存 fault，需复位恢复。未实现扩展帧、CAN FD 和 Bus-off 自动恢复。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
can_link #(
    .CLK(50000000),
    .HZ(2000000),
    .KBPS(500),
    .RETRIES(1000)
) u_can_link (
    .clk(clk),
    .rst(rst),
    .rx_valid(rx_valid),
    .rx_ready(rx_ready),
    .rx_id(rx_id),
    .rx_len(rx_len),
    .rx_data(rx_data),
    .tx_valid(tx_valid),
    .tx_ready(tx_ready),
    .tx_id(tx_id),
    .tx_len(tx_len),
    .tx_data(tx_data),
    .online(online),
    .fault(fault),
    .cs_n(cs_n),
    .sck(sck),
    .mosi(mosi),
    .miso(miso)
);
```

## 仿真

[tb_drivers](../tests/tb_drivers.sv)　检查初始化、发送忙、帧编码及 RXB1 接收。自动轮询仿真需加入 [tb_dual.sv](../tests/tb_dual.sv) 和 [can_chip.sv](../tests/can_chip.sv)。运行方式见[根目录说明](../README.md)。
