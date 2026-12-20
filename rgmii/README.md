# RGMII 千兆 DDR 映射

**工程源文件**　[rgmii.sv](rgmii.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|rgmii|固定接口|无可调参数|每边沿4位数据和1位控制|

此模块为组合逻辑，适用于 1 Gbit/s、125 MHz DDR。tx_rise[3:0] 对应低半字节，tx_fall[3:0] 对应高半字节。两组的 bit4 分别为 tx_en 和 tx_en 异或 tx_er。接收按相反方向解码。

发端接 ODDR，收端接 IDDR，并将同一周期的两个边沿对齐。RXC 和 TXC 分属不同域。时钟偏移要结合 PHY 内部延时、PCB 和 FPGA 约束计算。未包含 10/100 模式和以太网 MAC。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
rgmii u_rgmii (
    .txd(txd),
    .tx_en(tx_en),
    .tx_er(tx_er),
    .tx_rise(tx_rise),
    .tx_fall(tx_fall),
    .rx_rise(rx_rise),
    .rx_fall(rx_fall),
    .rxd(rxd),
    .rx_dv(rx_dv),
    .rx_er(rx_er)
);
```

## 仿真

[tb_peripherals](../tests/tb_peripherals.sv)　回接上升沿和下降沿数据，穷举 1024 种控制及数据组合。运行方式见[根目录说明](../README.md)。
