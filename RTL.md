# XC7A100T 纯 RTL 驱动接入手册

## Vivado 工程文件

所有驱动由 FPGA 片内逻辑控制，无需处理器。工程按功能选下表的一行，将顶层和所列依赖加到 Design Sources。实际板级顶层还要接时钟、复位、用户控制逻辑和引脚。

每个接口的设计源文件均在同一目录。直接导入该目录的全部 .sv 文件即可。独立副本带有接口前缀，可以和其他接口一起编译。

|功能|RTL 顶层|所需其他源文件|
|---|---|---|
|通用事务和传感器|[spi_sensor](spi/spi_sensor.sv)|spi_packet.sv、spi.sv|
|单次 CAN 命令|[mcp2515](can/mcp2515.sv)|can_spi_packet.sv、can_spi.sv|
|CAN 自动初始化和轮询|[can_link](can/can_link.sv)|mcp2515.sv、can_spi_packet.sv、can_spi.sv|
|从站、SDO 客户端|[cia402_node](canopen/cia402_node.sv)、[sdo_client](canopen/sdo_client.sv)|可独立接其他标准 CAN 帧接口|
|双总线|[canopen_dual](canopen/canopen_dual.sv)|cia402_node.sv、sdo_client.sv、canopen_can_link.sv、canopen_mcp2515.sv、canopen_spi_packet.sv、canopen_spi.sv|
|硬件 Socket|[w5500_socket](w5500/w5500_socket.sv)|w5500_spi_packet.sv、w5500_spi.sv|
|EtherCAT ESC 访问|[lan9252](ethercat/lan9252.sv)|ethercat_spi_packet.sv、ethercat_spi.sv|
|基础网络功能|[mac_socket](phy88e1111/mac_socket.sv)|外接带帧缓冲的 Ethernet MAC、PHY 初始化及物理接口|

板级只需把 SPI、时钟等实际物理信号引出。IP、端口、命令、数据总线等应连接片内寄存器、状态机、FIFO、ILA 或 VIO。把全部模块端口直接绑定到封装引脚可能超过可用 I/O 数量。

## 通用时序

- clk 为系统时钟，rst 同步高有效。默认 CLK=50000000、HZ=2000000，SPI 模式 0。实际 SPI 时钟不超过 HZ。先按芯片要求完成硬复位、等待晶振和电源稳定，再解除驱动复位。驱动不直接控制外部复位脚。
- 对命令式模块，busy=0 时提交参数和一拍 start。上升沿锁存请求，done 为单拍，完成时检查 error 等结果。不要把 start 一直置高。CANopen 双路还要监控 a_fault 和 b_fault。
- 帧流接口在 valid 和 ready 同为 1 的上升沿交付，等待时发送方须保持数据。W5500 和 MAC 的应用接收口只有 rx_valid，没有反压，收到时立即写 FIFO。跨时钟域请用异步 FIFO。
- SPI 没有通用应答线。未接从机、接线错误、芯片没上电等情况需要通过器件 ID、状态回读和逻辑分析仪判断。成功结束 SPI 事务并不保证外设执行成功。

## SPI 寄存器

spi_sensor 使用 7 位地址，最高位是读标志。例如写 addr=7'h12、wdata=8'h35、rd=0，线上发送 12 35。读时 rd=1 发 92 00，done 时取 rdata。error 固定为 0。

自定义协议可直接使用 spi_packet。length 非零，stream=0 时长度 1～16，packet 从 bit127 开始发，reply 最低字节为最后收到的字节。例 3 字节命令用 packet={24'h9F0000,104'b0}。stream=1 时前 3 字节用 packet，随后从 payload 取数，index 为从零开始的整个事务字节序号。读取长数据用 rx_valid、rx_index、rx_byte。直接使用此模块时从 start 到 done 保持参数和 packet 不变。

## MCP2515 和 CANopen

每个通道使用 16 MHz MCP2515 和独立 CAN 收发器。KBPS=125/250/500。板上接线与位时序见 [CAN 说明](can/README.md)。所有帧采用 11 位标识符，最多 8 字节，data[7:0] 为第一个 CAN 数据字节。

|mcp2515 的 op|功能|done 时读取|
|---|---|---|
|0|写入位时序并进入正常模式|error 为 1 表示参数不合法或模式切换超时|
|1|向 TXB0 写 tx_id、tx_len、tx_data 并请求发送|retry 为 1 时保留原帧重试，成功仅表示交给控制器|
|2|轮询 RXB0、RXB1|rx_valid 为 1 时使用 rx_id、rx_len、rx_data|

can_link 自动执行以上步骤。发送时一直保持 tx_valid 及帧内容直到 tx_ready，接收时用 rx_ready 取走暂存帧。持续阻塞会造成硬件接收溢出，重复发送忙超过 RETRIES 会锁存 fault，需复位恢复。未实现扩展帧、CAN FD 和 Bus-off 自动恢复。

### 双路实例

canopen_dual 的 a_* 和 b_* 各接一路 MCP2515，逻辑相互独立。A 默认 500 kbit/s、NODE=5，B 默认 250 kbit/s。B 的 busy、done、error、result 对应主动 SDO。A 从站对象值通过 control_word、status_word、mode、target、actual、nmt 输出。模拟节点每 CLK 拍发一次心跳。按实际时钟频率设置 CLK。

1. 释放复位后等待 a_online 和 b_online。上位机在 A 路可见 705#00，发送 605#4041600000000000 应收到 585#4B41600040000000。
2. B 路读节点 2 状态字时，等 busy=0，设置 node=2、obj=16'h6041、sub=0、size=0、value=0，start 一拍。done 且 error=0 时取 result[15:0]。
3. 设置模式时使用 obj=16'h6060、size=1、value=1。size=1～4 分别表示写相应字节数。每次只保留一个请求，校验响应节点、索引和子索引。
4. AUTO_CONFIG=0 默认由用户提交命令。设为 1 会在 B 路上线后对 REMOTE 节点先写模式 1，再读状态字，最后返回一次完成信号。该选项会修改真实驱动器的模式，请先确认设备状态。没有自动使能和运动命令。
5. error=1 参数无效，2 为发送入队后约 500 ms 无应答，3 为 SDO 终止且 result 存放终止码，4 为应答命令不符，5 为 B 路链路故障。链路故障需要复位。

[CANopen 报文表](canopen/README.md) 中的 NMT、加速 SDO 和固定 PDO 适用于此 RTL。A 路只模拟位置响应，不含运动控制和安全联锁。B 路专用于 SDO，其他管理帧或 PDO 可直接接 canopen_can_link。两路没有自动转发。

## W5500 Socket

外接 W5500，采用复位默认的每个 Socket 收发各 2 KiB。一个状态机串行服务 sn=0～7，切换编号前必须等待上一条命令结束。IP、端口和 MAC 按自然数填写，驱动自动按网络序发送。

|op|操作|参数和结果|
|---|---|---|
|0|初始化|检查版本 04，配置 mac、local_ip、netmask、gateway|
|1|打开|先关闭所选 Socket，再配置 mode、local_port、peer_ip、peer_port|
|2|查询|status 返回 Sn_SR，TCP 监听 14、建立 17、对端关闭 1C、UDP 22、关闭 00，均为十六进制|
|3|发送|length_in 为 1～2048，UDP 不超过 1472。等待 SEND_OK，count 返回提交长度|
|4|接收|length_in 为容量 1～2048，按 rx_valid 接收，rx_last 表示本次最后一字节，done 时检查 count|
|5|强制关闭|向 Sn_CR 写 CLOSE|
|6|TCP 断开|发 DISCON，之后用 op=2 查询|

mode=0 为 TCP 客户端，1 为 TCP 服务端，2 为 UDP 单播或广播，3 为组播。打开 TCP 返回后再用 op=2 轮询，连接建立后才能传输。服务端每个 Socket 一条连接。TCP 需应用层自行分帧。接收允许在 CLOSE_WAIT 读出剩余数据。

**UDP 发送示例**

1. 给定 mac=48'h020000000032、local_ip=32'hC0A80132、gateway=32'hC0A80101、netmask=32'hFFFFFF00，执行 op=0。
2. 设置 sn=0、mode=2、local_port=5000、peer_ip=32'hC0A80164、peer_port=6000，执行 op=1。
3. 在空闲时 tx_we 连续两拍拉高，第一拍 tx_addr=0、tx_byte=8'h6F，第二拍 tx_addr=1、tx_byte=8'h6B。随后 tx_we 拉低，length_in=2，保持目的 IP 和端口，执行 op=3。PC 在 192.168.1.100 的 6000 端口收到 ok。
4. PC 回发到 192.168.1.50 的 5000 端口。重复执行 op=4 并设置 length_in=2048，保存 rx_byte，使用 source_ip 和 source_port 获取发送者。先接收数据再等 done。空 UDP 包无 rx_valid，成功且 count=0。
5. 广播可把目的地址改成 32'hC0A801FF 或 32'hFFFFFFFF。组播在 op=1 前设 mode=3、peer_ip=32'hEF010203、local_port=peer_port=6000。驱动推导组 MAC 并在打开前写入，之后发送沿用组地址。

reason=0 成功，1 暂无数据或发送空间不足，可重试。2 参数不合法，3 轮询超限，4 版本不符，5 Socket 状态错误，6 发送超时，7 UDP 包超过容量且仍保留。2～7 同时置 error。LIMIT 为轮询次数。超时后建议查状态并关闭重建，避免无条件重复发送。发送缓存是所有编号共用的 2048 字节 RAM。

## LAN9252

lan9252 接 SPI PDI。先执行 op=0，检查 BYTE_TEST 和 HW_CFG.READY。芯片未就绪时延迟后重试。op=1 读，op=2 写。addr 为 0x000～0xFFF 字节地址，size 为 1、2、4，须自然对齐。写入使用 wdata 低位。例 addr=12'h130、size=2、op=1，done 且无 error 后读取 rdata[3:0] 得 AL 状态。操作前后均轮询 CSR_BUSY，超过 POLL_LIMIT 报错。仅覆盖主机探测及 ESC 寄存器访问，未实现 EtherCAT 主站、完整从站栈、PRAM、邮箱或 CoE。

## 88E1111 与 MAC 用户口

[mac_socket](phy88e1111/mac_socket.sv) 是基础 IPv4 端点。链路为 88E1111 ↔ GMII/RGMII ↔ MAC 和帧 FIFO ↔ mac_socket。PHY 仍需正确初始化，参考 [MDIO 与接口配置](phy88e1111/README.md)。MAC 应校验并剥离 FCS，负责前导码、最小帧填充和帧间隔。输入和输出都从目的 MAC 第一个字节开始，帧尾用 last 标记，valid 与 ready 同高时交付。必须有支持暂停的缓存，不能直接接 RGMII 引脚。

- 复位前配置 mac、local_ip、local_port、peer_ip、peer_mac、peer_port 和 mode，运行时保持稳定。采用静态下一跳 MAC，会回应针对本机的 ARP 请求，不主动解析下一跳。相同网段填对端 MAC，跨网段填网关 MAC。
- mode=0 时等 cmd_ready 再给 connect 一拍。mode=1 时自动等待一个对端。TCP 建立后 connected=1，关闭时等 cmd_ready 后给 close 一拍。mode=2 直接收发 UDP。广播把 peer_mac 设为全一，peer_ip 设为广播地址。mode=3 根据组地址推导 MAC，外部网络及 MAC 过滤器需放行该组，没有 IGMP 入组协议。
- ready 时依次用 tx_we、tx_addr、tx_byte 写入最多 512 字节，再设 length 和 send 一拍。sent 在 UDP 帧交给 MAC 或 TCP 对端确认后产生。收到时直接消费 rx_valid、rx_byte、rx_last，读取 source_ip、source_port。fault 表示命令错误、复位报文或等待超时。
- 适用于受控链路的单连接演示，建议请求和应答交替。只允许一段未确认数据，接收 TCP 段最多 512 字节，采用固定窗口和实验初始序号。缺少完整重传、拥塞控制、乱序重组、零窗口处理、TIME_WAIT、IP 分片、VLAN 和空 UDP 报文通知，适用于受控链路验证。需要通用 TCP/UDP Socket 时优先选择 W5500 方案。

## 验证

请按[总说明](README.md)运行 ModelSim 回归和 Vivado 综合。SPI 引脚、CANopen、双路控制器及网络帧的逐拍激励见 [tb_drivers](tests/tb_drivers.sv)、[tb_canopen](tests/tb_canopen.sv)、[tb_dual](tests/tb_dual.sv)、[tb_mac](tests/tb_mac.sv)。
