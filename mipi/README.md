# MIPI CSI-2 字节层

**工程源文件**　[csi_tx.sv](csi_tx.sv) 和 [csi_rx.sv](csi_rx.sv) 分别用于发送分道和接收合道。生成包头时加入 [csi_header.sv](csi_header.sv)，计算载荷校验时加入 [csi_crc.sv](csi_crc.sv)。

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|csi_tx|LANES|2|并行数据通道数，1至4|
|csi_rx|LANES|2|并行数据通道数，1至4|

csi_tx 和 csi_rx 分别设置 LANES=1/2/3/4，默认 2，独立端口可不同，同一链路两端应一致。lane 0 对应最低 8 位。TX 在 valid && ready 接收一字节，最后一个同时给 last。beat && downstream_ready 输出一组。RX 在 beat && ready 接收一组，逐拍 valid 输出，最后一字节带 last，输出侧必须能每拍接收。keep 低位连续为 1，eop 指示最后一组。例 5 字节 11 22 33 44 55 用两路发出 2211、4433、xx55，keep 分别为 11、11、01。

csi_header 输入 VC=0～3、DT 为六位数据类型、WC 为载荷字节数。例 RAW8 的 DT=0x2A，1920 像素对应 WC=1920。header 从低字节开始发，依次是 Data ID、WC 低、WC 高、ECC。csi_crc 每包先 clear 一拍，再对每个有效载荷字节置 valid，最后一次更新后取 crc，低字节先发。接收可重算比较，本例没有自动纠错。

接真实相机还需 D-PHY、低功耗/高速切换、同步和 lane 对齐、短长包解析、图像格式解包及跨时钟 FIFO。keep 和 eop 是内部信号，须由包长度推导。当前串行字节接口每拍最多消化一字节，物理层无法暂停，连续多 lane 满速时需并行接收处理或提高内部时钟。例 2×800 Mbit/s 的原始输入上限约 200 MB/s，50 MHz 单字节路径无法承载。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
csi_tx #(
    .LANES(2)
) u_csi_tx (
    .clk(clk),
    .rst(rst),
    .valid(in_valid),
    .last(in_last),
    .data(in_data),
    .lanes(lanes),
    .keep(keep),
    .beat(beat),
    .eop(eop),
    .downstream_ready(lane_ready),
    .ready(in_ready)
);

csi_rx #(
    .LANES(2)
) u_csi_rx (
    .clk(clk),
    .rst(rst),
    .beat(beat),
    .eop(eop),
    .lanes(lanes),
    .keep(keep),
    .ready(lane_ready),
    .data(out_data),
    .valid(out_valid),
    .last(out_last)
);
```

## 仿真

[tb](../tests/tb.sv)　按 1～4 路逐个回环 11 个字节，检查尾组和握手。运行方式见[根目录说明](../README.md)。
