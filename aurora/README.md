# Aurora 流回环

**工程源文件**　[stream_loop.sv](stream_loop.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|stream_loop|W|64|数据总线位宽，须为8的倍数|

接 Aurora 用户时钟和 channel_up，W=64 表示每拍 8 字节，keep 指示有效字节，last 标帧尾。仅缓存一拍，发送堵塞时新数据会丢失并锁存 overflow，掉链或复位清除。生产用途按最大阻塞时间加 FIFO。 rx_valid 拉高时输入一拍。tx_valid 与 tx_ready 同高的上升沿输出一拍。链路断开后重新等待 channel_up。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
stream_loop #(
    .W(64)
) u_stream_loop (
    .clk(clk),
    .rst(rst),
    .channel_up(channel_up),
    .rx(rx),
    .rx_keep(rx_keep),
    .rx_last(rx_last),
    .rx_valid(rx_valid),
    .tx_ready(tx_ready),
    .tx(tx),
    .tx_keep(tx_keep),
    .tx_last(tx_last),
    .tx_valid(tx_valid),
    .overflow(overflow)
);
```

## 仿真

[tb_peripherals](../tests/tb_peripherals.sv)　暂停 tx_ready 后连续送入数据，检查原数据保持和溢出标志。运行方式见[根目录说明](../README.md)。
