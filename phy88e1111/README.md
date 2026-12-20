# 88E1111 管理与 MAC 帧接口

**工程源文件**　[mac_socket.sv](mac_socket.sv)、[mdio.sv](mdio.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|mac_socket|TIMEOUT|50000000|等待对端应答的最大时钟拍数|
|mac_socket|INITIAL_SEQ|32'h12340000|实验用TCP初始序号|
|mdio|CLK|50000000|系统时钟频率，Hz|
|mdio|HZ|1000000|目标总线频率，Hz|

- mdio.sv 实现 Clause 22 主机。CLK=50 MHz，HZ=1 MHz 为 MDC 目标，MDIO 加上拉。phy 是板上绑带地址 0～31，regno 是 5 位寄存器号。start 一拍，rd=1 读，rd=0 写 wdata，done 采样 rdata 和 error。error 表示读应答转向位异常。MAC 自带 MDIO 时只能选一个主机驱动引脚。
- 硬复位并等待稳定后，在标准寄存器页读 2、3 确认 PHY ID，再连续读两次寄存器 1，查看第二次 bit2 链路和 bit5 自协商完成。寄存器 0 写 0x1200 是启用并重启自动协商的常见示例，先确认模式、广告能力及保留位要求。按实际协商结果配置 MAC。
- ../rgmii/rgmii.sv 用于千兆 125 MHz DDR，位 4 为控制、低四位为数据，连接专用 IDDR/ODDR 的同周期上升沿和下降沿总线。收发时钟分开，接收端按 RXC 采样，TXC 用专用时钟输出。根据 PHY 延时模式、PCB 和 FPGA 一起做时序预算，避免重复增加时钟偏移。10/100 模式另行处理。参考 [Marvell 88E1111 数据手册](https://www.marvell.com/content/dam/marvell/en/public-collateral/transceivers/marvell-phys-transceivers-alaska-88e1111-datasheet.pdf)。

## 传输时序

[mac_socket](mac_socket.sv) 是基础 IPv4 端点。链路为 88E1111 ↔ GMII/RGMII ↔ MAC 和帧 FIFO ↔ mac_socket。PHY 仍需正确初始化，参考 [MDIO 与接口配置](README.md)。MAC 应校验并剥离 FCS，负责前导码、最小帧填充和帧间隔。输入和输出都从目的 MAC 第一个字节开始，帧尾用 last 标记，valid 与 ready 同高时交付。必须有支持暂停的缓存，不能直接接 RGMII 引脚。

- 复位前配置 mac、local_ip、local_port、peer_ip、peer_mac、peer_port 和 mode，运行时保持稳定。采用静态下一跳 MAC，会回应针对本机的 ARP 请求，不主动解析下一跳。相同网段填对端 MAC，跨网段填网关 MAC。
- mode=0 时等 cmd_ready 再给 connect 一拍。mode=1 时自动等待一个对端。TCP 建立后 connected=1，关闭时等 cmd_ready 后给 close 一拍。mode=2 直接收发 UDP。广播把 peer_mac 设为全一，peer_ip 设为广播地址。mode=3 根据组地址推导 MAC，外部网络及 MAC 过滤器需放行该组，没有 IGMP 入组协议。
- ready 时依次用 tx_we、tx_addr、tx_byte 写入最多 512 字节，再设 length 和 send 一拍。sent 在 UDP 帧交给 MAC 或 TCP 对端确认后产生。收到时直接消费 rx_valid、rx_byte、rx_last，读取 source_ip、source_port。fault 表示命令错误、复位报文或等待超时。
- 适用于受控链路的单连接演示，建议请求和应答交替。只允许一段未确认数据，接收 TCP 段最多 512 字节，采用固定窗口和实验初始序号。缺少完整重传、拥塞控制、乱序重组、零窗口处理、TIME_WAIT、IP 分片、VLAN 和空 UDP 报文通知，适用于受控链路验证。需要通用 TCP/UDP Socket 时优先选择 W5500 方案。

局域网示例可取本地 192.168.1.50、端口 5000，远端 192.168.1.100、端口 6000。peer_mac 填实际下一跳网卡地址，不能把 W5500 的 SPI 命令接到 MDIO。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
mac_socket #(
    .TIMEOUT(50000000),
    .INITIAL_SEQ(32'h12340000)
) u_mac_socket (
    .clk(clk),
    .rst(rst),
    .mode(mode),
    .mac(mac),
    .local_ip(local_ip),
    .local_port(local_port),
    .peer_mac(peer_mac),
    .peer_ip(peer_ip),
    .peer_port(peer_port),
    .connect(connect),
    .close(close),
    .connected(connected),
    .cmd_ready(cmd_ready),
    .ready(ready),
    .tx_we(tx_we),
    .tx_addr(tx_addr),
    .tx_byte(tx_byte),
    .send(send),
    .length(length),
    .sent(sent),
    .fault(fault),
    .rx_valid(rx_valid),
    .rx_byte(rx_byte),
    .rx_last(rx_last),
    .source_ip(source_ip),
    .source_port(source_port),
    .mac_rx_valid(mac_rx_valid),
    .mac_rx_byte(mac_rx_byte),
    .mac_rx_last(mac_rx_last),
    .mac_rx_error(mac_rx_error),
    .mac_rx_ready(mac_rx_ready),
    .mac_tx_valid(mac_tx_valid),
    .mac_tx_byte(mac_tx_byte),
    .mac_tx_last(mac_tx_last),
    .mac_tx_ready(mac_tx_ready)
);

mdio #(
    .CLK(50000000),
    .HZ(1000000)
) u_mdio (
    .clk(clk),
    .rst(rst),
    .start(mgmt_start),
    .rd(mgmt_rd),
    .phy(mgmt_phy),
    .regno(mgmt_regno),
    .wdata(mgmt_wdata),
    .rdata(mgmt_rdata),
    .busy(mgmt_busy),
    .done(mgmt_done),
    .error(mgmt_error),
    .mdc(mgmt_mdc),
    .mdio_pin(mgmt_mdio_pin)
);
```

## 仿真

[tb_mac](../tests/tb_mac.sv)　交叉连接两个 MAC 用户口，完成 TCP 双向收发和关闭，再跑 UDP。未模拟实际 PHY。运行方式见[根目录说明](../README.md)。
