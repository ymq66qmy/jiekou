# I²C 寄存器主机

**工程源文件**　[i2c_reg.sv](i2c_reg.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|i2c_reg|CLK|50000000|系统时钟频率，Hz|
|i2c_reg|HZ|100000|目标总线频率，Hz|
|i2c_reg|MAX|16|单次最多传输的有效数据字节数|
|i2c_reg|REG_BYTES|1|寄存器地址宽度，1或2字节|

SCL/SDA 必须接顶层双向开漏引脚，按电容和电压选上拉，短线可从 4.7 kΩ 评估。CLK=50000000，HZ=100000 或 400000，每位五段，实际频率 CLK/(5×ceil(CLK/(5×HZ)))，50 MHz 请求 400 kHz 得约 384.6 kHz。支持时钟延展，约 10 ms 超时报错，无多主仲裁。

addr 为未左移的 7 位地址，REG_BYTES=1 或 2，双字节寄存器高字节先发。MAX 默认 16，范围 1～255。length 是实际数据字节数，1～MAX。空闲时 start 一拍，保持 rd、addr、reg_addr、length、wdata 到 done。count 为完成的数据字节数，error 表示参数、总线占用、NACK 或超时错误。

- 写入示例采用 addr=0x50、reg_addr=0x12、rd=0、length=2、wdata 低 16 位 0xAB35。总线上依次为 START A0 12 35 AB STOP，每字节等待 ACK。
- 读取时 rd=1，依次为 START A0 12 Sr A1，主机读第一个字节后 ACK，最后一个字节后 NACK 再 STOP。rdata[7:0] 为首字节。连续地址自增取决于器件。
- config_example.sv 演示单字节写后立即读回，go 一拍，done 时检查 passed。示例假设普通可读写寄存器，EEPROM 写入需等待内部编程完成。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
i2c_reg #(
    .CLK(50000000),
    .HZ(100000),
    .MAX(16),
    .REG_BYTES(1)
) u_i2c_reg (
    .clk(clk),
    .rst(rst),
    .start(start),
    .rd(rd),
    .addr(addr),
    .reg_addr(reg_addr),
    .length(length),
    .wdata(wdata),
    .rdata(rdata),
    .busy(busy),
    .done(done),
    .error(error),
    .count(count),
    .scl(scl),
    .sda(sda)
);
```

## 仿真

[tb](../tests/tb.sv)　向从机 0x50 写寄存器地址，再重复起始读两个字节，末字节 NACK。运行方式见[根目录说明](../README.md)。
