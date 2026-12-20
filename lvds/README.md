# LVDS 差分缓冲

**工程源文件**　[lvds.sv](lvds.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|lvds|固定接口|无可调参数|差分正负引脚|

使用 Xilinx IBUFDS 和 OBUFDS。约束到支持 LVDS 的差分脚，核对 Bank 电压和收端匹配。仿真该模块需 UNISIM 库，高速串并转换另接 SERDES。 此模块无时钟，tx_data 通过 OBUFDS 驱动正负端，IBUFDS 将 rx_p/rx_n 还原为 rx_data。仅做电平缓冲，采样时钟由上层提供。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
lvds u_lvds (
    .rx_p(rx_p),
    .rx_n(rx_n),
    .tx_data(tx_data),
    .tx_p(tx_p),
    .tx_n(tx_n),
    .rx_data(rx_data)
);
```

## 仿真

[tb_lvds](../tests/tb_lvds.sv)　将差分输出回接输入，翻转四次检查极性。运行时要提供 VivadoRoot。运行方式见[根目录说明](../README.md)。
