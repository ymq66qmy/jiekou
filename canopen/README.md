# CANopen 双路与 CiA 402 教学子集

**工程源文件**　[canopen_dual.sv](canopen_dual.sv)、[canopen_can_link.sv](canopen_can_link.sv)、[canopen_mcp2515.sv](canopen_mcp2515.sv)、[canopen_spi.sv](canopen_spi.sv)、[canopen_spi_packet.sv](canopen_spi_packet.sv)、[cia402_node.sv](cia402_node.sv)、[sdo_client.sv](sdo_client.sv)

**本地调用关系**　canopen_dual → canopen_can_link（两路）→ canopen_mcp2515 → canopen_spi_packet → canopen_spi。顶层还例化了 cia402_node 和 sdo_client。将本目录所有 .sv 文件加入工程即可，子模块无需重复例化。

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|canopen_dual|CLK|50000000|逻辑时钟频率，Hz|
|canopen_dual|HZ|2000000|SPI时钟上限，Hz|
|canopen_dual|KBPS_A|500|从站总线速率|
|canopen_dual|KBPS_B|250|客户端总线速率|
|canopen_dual|NODE|5|A路本地节点号|
|canopen_dual|AUTO_CONFIG|0|置1后启动时自动写模式并读状态|
|canopen_dual|REMOTE|2|自动配置的远端节点号|

两路各用一片 16 MHz MCP2515 和收发器。每条总线独立布线，两端各接 120 Ω 终端电阻。外部芯片复位、振荡器稳定后释放 rst。每帧最低字节先发。A 路上电进入预操作，心跳状态 7F 表示预操作、05 表示运行、04 表示停止。

canopen_dual 的 a_* 和 b_* 各接一路 MCP2515，逻辑相互独立。A 默认 500 kbit/s、NODE=5，B 默认 250 kbit/s。B 的 busy、done、error、result 对应主动 SDO。A 从站对象值通过 control_word、status_word、mode、target、actual、nmt 输出。模拟节点每 CLK 拍发一次心跳。按实际时钟频率设置 CLK。

1. 释放复位后等待 a_online 和 b_online。上位机在 A 路可见 705#00，发送 605#4041600000000000 应收到 585#4B41600040000000。
2. B 路读节点 2 状态字时，等 busy=0，设置 node=2、obj=16'h6041、sub=0、size=0、value=0，start 一拍。done 且 error=0 时取 result[15:0]。
3. 设置模式时使用 obj=16'h6060、size=1、value=1。size=1～4 分别表示写相应字节数。每次只保留一个请求，校验响应节点、索引和子索引。
4. AUTO_CONFIG=0 默认由用户提交命令。设为 1 会在 B 路上线后对 REMOTE 节点先写模式 1，再读状态字，最后返回一次完成信号。该选项会修改真实驱动器的模式，请先确认设备状态。没有自动使能和运动命令。
5. error=1 参数无效，2 为发送入队后约 500 ms 无应答，3 为 SDO 终止且 result 存放终止码，4 为应答命令不符，5 为 B 路链路故障。链路故障需要复位。

## 报文速查

以下均为十六进制，COB-ID 与数据用空格隔开。多字节值小端。对节点 5 发下列单帧，每笔 SDO 等应答后再发下一笔。

|操作|请求|应答或效果|
|---|---|---|
|启动 NMT|000 01 05|进入 Operational，无直接应答|
|设模式 1|605 2F 60 60 00 01 00 00 00|585 60 60 60 00 00 00 00 00|
|读状态|605 40 41 60 00 00 00 00 00|初始 585 4B 41 60 00 40 00 00|
|Shutdown|605 2B 40 60 00 06 00 00 00|状态低位变 0021|
|Switch on|605 2B 40 60 00 07 00 00 00|状态 0023|
|Enable operation|605 2B 40 60 00 0F 00 00 00|状态 0027|
|模拟位置 1000|205 0F 00 E8 03 00 00|185 27 00 E8 03 00 00|

最后四行仅供模拟节点测试。真实驱动器需在每步读取 6041，按相应状态掩码判断，例如 0x006F，并处理故障、急停、限位和超时。不能把表格直接当作运动控制程序。

- 对象均为子索引 0。6040 控制字 16 位读写，6041 状态字 16 位只读，6060 模式 8 位读写，6061 模式显示 8 位只读，607A 目标位置和 6064 实际位置为有符号 32 位，后者只读。写只读对象返回 06010002，不存在返回 06020000。
- cia402_node 处理 NMT、加速 SDO 和固定 PDO。仅在运行态接受 200h+节点号的 6 字节 RPDO，控制字加目标位置。使能且模式 1 时立即复制位置，返回 180h+节点号的状态字加实际位置。无轨迹、新设定点握手、SYNC、动态映射、分段 SDO、完整故障状态机或一致性认证。NMT 两种复位均简化为重置内存对象。真实设备的默认 PDO 映射应查 EDS。

B 路内置 SDO 客户端。需要自己发送 NMT 或 PDO 可直接使用 [canopen_can_link](canopen_can_link.sv)。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
canopen_dual #(
    .CLK(50000000),
    .HZ(2000000),
    .KBPS_A(500),
    .KBPS_B(250),
    .NODE(5),
    .AUTO_CONFIG(0),
    .REMOTE(2)
) u_canopen_dual (
    .clk(clk),
    .rst(rst),
    .a_online(a_online),
    .a_fault(a_fault),
    .a_cs_n(a_cs_n),
    .a_sck(a_sck),
    .a_mosi(a_mosi),
    .a_miso(a_miso),
    .b_online(b_online),
    .b_fault(b_fault),
    .b_cs_n(b_cs_n),
    .b_sck(b_sck),
    .b_mosi(b_mosi),
    .b_miso(b_miso),
    .control_word(control_word),
    .status_word(status_word),
    .mode(mode),
    .target(target),
    .actual(actual),
    .nmt(nmt),
    .start(start),
    .node(node),
    .obj(obj),
    .sub(sub),
    .size(size),
    .value(value),
    .busy(busy),
    .done(done),
    .error(error),
    .result(result)
);
```

## 仿真

[tb_dual](../tests/tb_dual.sv)　仿真时同时加入 [can_chip.sv](../tests/can_chip.sv)，测试平台例化两个控制器模型，分别模拟上位机访问和下游配置。另见 [对象字典测试](../tests/tb_canopen.sv)。运行方式见[根目录说明](../README.md)。
