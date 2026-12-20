# W5500 硬件 Socket

**工程源文件**　[w5500_socket.sv](w5500_socket.sv)、[w5500_spi.sv](w5500_spi.sv)、[w5500_spi_packet.sv](w5500_spi_packet.sv)

**本地调用关系**　w5500_socket → w5500_spi_packet → w5500_spi。将本目录所有 .sv 文件加入工程即可，子模块无需重复例化。

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|w5500_socket|CLK|50000000|逻辑时钟频率，Hz|
|w5500_socket|HZ|2000000|SPI时钟上限，Hz|
|w5500_socket|LIMIT|10000|命令及状态轮询上限|

外部复位后等芯片就绪。空闲时设置参数并让 start 拉高一拍。busy 期间等待，最终在 done 读取 error、reason 和 count。接收期间必须同时保存 rx_valid 对应的字节。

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

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
w5500_socket #(
    .CLK(50000000),
    .HZ(2000000),
    .LIMIT(10000)
) u_w5500_socket (
    .clk(clk),
    .rst(rst),
    .start(start),
    .busy(busy),
    .done(done),
    .error(error),
    .op(op),
    .sn(sn),
    .mode(mode),
    .mac(mac),
    .local_ip(local_ip),
    .gateway(gateway),
    .netmask(netmask),
    .local_port(local_port),
    .peer_ip(peer_ip),
    .peer_port(peer_port),
    .tx_we(tx_we),
    .tx_addr(tx_addr),
    .tx_byte(tx_byte),
    .length_in(length_in),
    .status(status),
    .reason(reason),
    .count(count),
    .source_ip(source_ip),
    .source_port(source_port),
    .rx_valid(rx_valid),
    .rx_byte(rx_byte),
    .rx_last(rx_last),
    .cs_n(cs_n),
    .sck(sck),
    .mosi(mosi),
    .miso(miso)
);
```

## 仿真

[tb_drivers](../tests/tb_drivers.sv)　对照引脚字节检查初始化、TCP 打开、UDP 收发、组播和指针回绕。运行方式见[根目录说明](../README.md)。
