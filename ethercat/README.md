# EtherCAT 从站寄存器访问

**工程源文件**　[lan9252.sv](lan9252.sv)、[ethercat_spi.sv](ethercat_spi.sv)、[ethercat_spi_packet.sv](ethercat_spi_packet.sv)

**本地调用关系**　lan9252 → ethercat_spi_packet → ethercat_spi。将本目录所有 .sv 文件加入工程即可，子模块无需重复例化。

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|lan9252|CLK|50000000|逻辑时钟频率，Hz|
|lan9252|HZ|2000000|SPI时钟上限，Hz|
|lan9252|POLL_LIMIT|1000|最多轮询次数|

配置 LAN9252 启动绑带和 EEPROM 为 SPI PDI，连接 CS、SCK、MOSI、MISO。空闲时提交一拍 start，done 时检查 error。命令头先发高地址，寄存器数据低字节在先。

lan9252 接 SPI PDI。先执行 op=0，检查 BYTE_TEST 和 HW_CFG.READY。芯片未就绪时延迟后重试。op=1 读，op=2 写。addr 为 0x000～0xFFF 字节地址，size 为 1、2、4，须自然对齐。写入使用 wdata 低位。例 addr=12'h130、size=2、op=1，done 且无 error 后读取 rdata[3:0] 得 AL 状态。操作前后均轮询 CSR_BUSY，超过 POLL_LIMIT 报错。仅覆盖主机探测及 ESC 寄存器访问，未实现 EtherCAT 主站、完整从站栈、PRAM、邮箱或 CoE。

CSR_DATA 和 CSR_CMD 分别位于主机地址 0x300 和 0x304。AL Status 低四位 1、2、4、8 分别表示 INIT、PREOP、SAFEOP 和 OP。实际状态迁移需要从站状态机。不能直接写状态寄存器代替初始化。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
lan9252 #(
    .CLK(50000000),
    .HZ(2000000),
    .POLL_LIMIT(1000)
) u_lan9252 (
    .clk(clk),
    .rst(rst),
    .start(start),
    .busy(busy),
    .done(done),
    .error(error),
    .op(op),
    .addr(addr),
    .size(size),
    .wdata(wdata),
    .rdata(rdata),
    .cs_n(cs_n),
    .sck(sck),
    .mosi(mosi),
    .miso(miso)
);
```

## 仿真

[tb_drivers](../tests/tb_drivers.sv)　验证芯片标识、忙等待、CSR 读写和超时。运行方式见[根目录说明](../README.md)。
