# I²S 立体声主机

**工程源文件**　[i2s.sv](i2s.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|i2s|W|32|每个声道的位数|
|i2s|DIV|4|位时钟半周期的系统时钟拍数|

W 为每声道槽宽，建议 16/24/32。DIV 是 BCLK 半周期拍数。采样率为 CLK/(4×DIV×W)，12.288 MHz、DIV=2、W=32 得 48 kHz。samples 高半字左声道，低半字右声道。下降沿发送、上升沿采样，WS 提前一位，captured 在 strobe 取走。外部编解码器的 MCLK 和初始化另配。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
i2s #(
    .W(32),
    .DIV(4)
) u_i2s (
    .clk(clk),
    .rst(rst),
    .sd_in(sd_in),
    .samples(samples),
    .bclk(bclk),
    .ws(ws),
    .sd_out(sd_out),
    .strobe(strobe),
    .captured(captured)
);
```

## 仿真

[tb](../tests/tb.sv)　把 sd_out 回接 sd_in，检查左右声道 0x1234、0xABCD。运行方式见[根目录说明](../README.md)。
