# PCIe BAR 寄存器

**工程源文件**　[bar_regs.sv](bar_regs.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|bar_regs|固定接口|无可调参数|32位数据、10位字地址|

示例采用 Avalon-MM 风格接口，Xilinx PCIe IP 需另做总线适配。BAR0 映射 4 KiB，Avalon-MM 字地址、读延迟一拍、无等待。主机按字节偏移 0x00 读 0x46504741，0x04 按字节写读 control，0x08 读 status，0x0C 写 1 产生 kick 一拍。例如 Gen2 x1 由 IP 配置，枚举、DMA、中断和主机驱动不在模块内。 read 或 write 在上升沿有效。地址输入为字地址，byteenable[0] 控制最低字节。该模块需接桥接后的用户总线，不可直接连接 PCIe 差分引脚。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
bar_regs u_bar_regs (
    .clk(clk),
    .rst(rst),
    .read(read),
    .write(write),
    .address(address),
    .byteenable(byteenable),
    .writedata(writedata),
    .status(status),
    .readdata(readdata),
    .control(control),
    .kick(kick)
);
```

## 仿真

[tb_peripherals](../tests/tb_peripherals.sv)　读取签名、按字节写入控制寄存器并验证 kick 只有一拍。运行方式见[根目录说明](../README.md)。
