# XC7A100T 纯 RTL 接口库

每个接口可单独复制整个目录，导入其中所有 .sv 文件。依赖模块保存在本目录，带前缀的副本独立维护。每个 .sv 文件只定义一个模块，文件名与模块名一致。每个接口目录的 README 提供源文件依赖、参数、操作时序、SystemVerilog 例化和仿真入口。[RTL 接入手册](RTL.md) 汇总 SPI、CANopen 和网络驱动的命令及返回值。所有模块可由片内逻辑控制，无需处理器。

## 接口目录

|说明|入口模块|仿真顶层|
|---|---|---|
|[UART](uart/README.md)|uart|tb|
|[SPI 主机和传感器寄存器](spi/README.md)|spi_sensor、spi|tb_drivers|
|[I²C 寄存器主机](i2c/README.md)|i2c_reg|tb|
|[MCP2515 经典 CAN](can/README.md)|can_link|tb_drivers|
|[CANopen 双路与 CiA 402 教学子集](canopen/README.md)|canopen_dual|tb_dual|
|[EtherCAT 从站寄存器访问](ethercat/README.md)|lan9252|tb_drivers|
|[W5500 硬件 Socket](w5500/README.md)|w5500_socket|tb_drivers|
|[88E1111 管理与 MAC 帧接口](phy88e1111/README.md)|mac_socket、mdio|tb_mac|
|[MIPI CSI-2 字节层](mipi/README.md)|csi_tx、csi_rx|tb|
|[I²S 立体声主机](i2s/README.md)|i2s|tb|
|[AB 相编码器](encoder/README.md)|quadrature|tb_peripherals|
|[PWM 输出](pwm/README.md)|pwm|tb_peripherals|
|[LVDS 差分缓冲](lvds/README.md)|lvds|tb_lvds|
|[PCIe BAR 寄存器](pcie/README.md)|bar_regs|tb_peripherals|
|[Aurora 流回环](aurora/README.md)|stream_loop|tb_peripherals|
|[RGMII 千兆 DDR 映射](rgmii/README.md)|rgmii|tb_peripherals|

## 在 Vivado 中使用

1. 按板上完整器件号建 RTL 工程。选接口后，只将目录说明列出的设计文件加入 Design Sources。tests 下的文件仅用于验证。
2. 在板级顶层例化模块，按实际时钟设置 CLK。默认示例常用 50 MHz，rst 为同步高有效，建议保持至少 4 拍，外部器件就绪后再启动。跨时钟域用同步器或异步 FIFO。
3. 只将板外信号接到物理管脚，配置总线连接片内寄存器或 VIO。依据原理图设置 XDC 引脚、电压、时钟和输入输出延时。用 ILA 观察握手及错误信号。
4. 先验证 UART 或 SPI 回环，再逐个连接外设。CAN、网络、PCIe、MIPI 等接口的外部芯片和 IP 需求见各目录。CiA 402 为教学子集，LAN9252 仅覆盖寄存器访问。

## ModelSim 仿真

将 vlib、vlog、vsim 加入 PATH。在根目录执行以下命令。VivadoRoot 指向 Vivado 安装目录，用于加载差分原语。也可设置 XILINX_VIVADO。如果未设置目录，脚本会提示跳过 LVDS，其他六组照常运行。

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\run.ps1 -VivadoRoot "F:\yqworkrj\Xilinx\Vivado\2020.2"
```

完整运行应看到 PASS RTL、PASS SPI DRIVERS、PASS CANOPEN RTL、PASS DUAL CAN、PASS MAC SOCKET、PASS PERIPHERALS、PASS LVDS。[脚本](tests/run.ps1) 使用 work 作为仿真库，检测不到通过标志会报错。

## Vivado 综合检查

在 Vivado 命令环境从根目录执行，替换最后的封装和速度等级。

```powershell
vivado -mode batch -source tests/synth.tcl -tclargs xc7a100tcsg324-1
```

[综合脚本](tests/synth.tcl) 每次只读取一个接口目录，分别检查 mac_socket、canopen_dual、can_link、w5500_socket、lan9252 和 spi_sensor。Vivado 2020.2 对 mac_socket 提示单层原语数量较多，布局规划时需关注层次。尚未完成板级约束、布局布线、时序收敛或上板验证。
