# SPI 主机和传感器寄存器

**工程源文件**　[spi_sensor.sv](spi_sensor.sv)、[spi.sv](spi.sv)、[spi_packet.sv](spi_packet.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|spi_sensor|CLK|50000000|逻辑时钟频率，Hz|
|spi_sensor|HZ|2000000|SPI时钟上限，Hz|
|spi|CLK|50000000|系统时钟频率，Hz|
|spi|HZ|5000000|目标总线频率，Hz|
|spi|CPOL|0|时钟空闲电平|
|spi|CPHA|0|0 在第一边沿采样，1 在第二边沿采样|

CLK、HZ 单位为 Hz。默认 50 MHz、5 MHz，半周期为 ceil(CLK/(2×HZ)) 拍。先用 1 MHz 调通再按外设数据手册提速。CPOL 决定空闲电平，CPHA=0 在第一边沿采样，1 在第二边沿采样。

|模式|CPOL|CPHA|采样|
|---|---|---|---|
|0|0|0|上升沿|
|1|0|1|下降沿|
|2|1|0|下降沿|
|3|1|1|上升沿|

start 一拍提交 length=1～65535，包含命令、地址、空转和数据。busy 时忽略新请求。valid 和 ready 同时有效送入一字节，MSB 先出，每次 strobe 取 received。整笔 CS 低，允许字节间暂停，done 时 CS 已高。按 strobe 计数即可得到总接收长度，去掉命令段才是有效长度。SPI 从机若不允许停钟应改用预装 FIFO。

例如某传感器 bit7=读标记，寄存器 0x12 写 0x35 时 length=2，发 12 35。读回发 92 00，忽略首次 strobe，第二次取数。命令协议取决于器件。

spi_sensor 使用 7 位地址，最高位是读标志。例如写 addr=7'h12、wdata=8'h35、rd=0，线上发送 12 35。读时 rd=1 发 92 00，done 时取 rdata。error 固定为 0。

自定义协议可直接使用 spi_packet。length 非零，stream=0 时长度 1～16，packet 从 bit127 开始发，reply 最低字节为最后收到的字节。例 3 字节命令用 packet={24'h9F0000,104'b0}。stream=1 时前 3 字节用 packet，随后从 payload 取数，index 为从零开始的整个事务字节序号。读取长数据用 rx_valid、rx_index、rx_byte。直接使用此模块时从 start 到 done 保持参数和 packet 不变。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。 两个模板分别演示寄存器访问和直接控制 SPI，按用途选一个，避免重复驱动同一引脚。

```systemverilog
spi_sensor #(
    .CLK(50000000),
    .HZ(2000000)
) u_spi_sensor (
    .clk(clk),
    .rst(rst),
    .start(spi_sensor_start),
    .busy(spi_sensor_busy),
    .done(spi_sensor_done),
    .error(spi_sensor_error),
    .rd(spi_sensor_rd),
    .addr(spi_sensor_addr),
    .wdata(spi_sensor_wdata),
    .rdata(spi_sensor_rdata),
    .cs_n(spi_sensor_cs_n),
    .sck(spi_sensor_sck),
    .mosi(spi_sensor_mosi),
    .miso(spi_sensor_miso)
);

spi #(
    .CLK(50000000),
    .HZ(5000000),
    .CPOL(0),
    .CPHA(0)
) u_spi (
    .clk(clk),
    .rst(rst),
    .start(spi_start),
    .length(spi_length),
    .valid(spi_valid),
    .data(spi_data),
    .ready(spi_ready),
    .received(spi_received),
    .strobe(spi_strobe),
    .done(spi_done),
    .busy(spi_busy),
    .cs_n(spi_cs_n),
    .sck(spi_sck),
    .mosi(spi_mosi),
    .miso(spi_miso)
);
```

## 仿真

[tb_drivers](../tests/tb_drivers.sv)　读取 0x12 并检查返回值 0x35。四种模式的回环另见 [tb](../tests/tb.sv)。运行方式见[根目录说明](../README.md)。
