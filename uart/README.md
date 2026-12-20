# UART

**工程源文件**　[uart.sv](uart.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|uart|CLK|50000000|系统时钟频率，Hz|
|uart|BAUD|115200|串口波特率|
|uart|GAP_BITS|35|判定帧间空闲的位数|

CLK 为逻辑时钟 Hz，BAUD 常用 9600、19200、38400、57600、115200、921600。每位拍数 D=round(CLK/BAUD)，建议 D≥8。50 MHz、115200 得 434 拍，实际约 115207。参数修改后重新综合。固定空闲高、1 起始位、8 数据位低位先发、无校验、1 停止位。

发送 ABC 时将 length 设 3，空闲时 start 拉高一拍，然后依次给 data=41、42、43（十六进制）。valid 与 ready 同为 1 的上升沿消费一个字节，等待期间保持数据。第 3 个停止位完成后 done 一拍，再开始下一笔。length 范围 1～65535，0 忽略。缺数据时保持空闲电平，长暂停可能让对端提前分帧。

接收每次 strobe 将 received 写入 FIFO。GAP_BITS 为停止位中点后连续高电平的位数，35 约等于 3.5 个 8N1 字符，在 115200 下约 304 µs，设 10 约一个字符。idle 脉冲对应一帧，读取 count 和 overflow，下一帧重新计数。超过 65535 饱和，错误停止位触发 frame_error 并丢弃该字节。没有内置整帧 RAM。RS-232 需电平转换，RS-485 半双工需外接收发器并按其时序提前拉高 DE，在 done 后释放。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
uart #(
    .CLK(50000000),
    .BAUD(115200),
    .GAP_BITS(35)
) u_uart (
    .clk(clk),
    .rst(rst),
    .start(start),
    .length(length),
    .data(data),
    .valid(valid),
    .ready(ready),
    .tx(tx),
    .done(done),
    .rx(rx),
    .received(received),
    .strobe(strobe),
    .frame_error(frame_error),
    .idle(idle),
    .count(count),
    .overflow(overflow)
);
```

## 仿真

[tb](../tests/tb.sv)　发送三个字节并检查接收空闲计数。运行方式见[根目录说明](../README.md)。
