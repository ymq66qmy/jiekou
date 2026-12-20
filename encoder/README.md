# AB 相编码器

**工程源文件**　[quadrature.sv](quadrature.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|quadrature|固定接口|无可调参数|32位有符号位置|

00→01→11→10→00 为正方向，反向减计数。每周期四计数，1000 线编码器每转 4000。两位同时变化置 invalid 一拍。无消抖和 Z 相，初始化后用当前位置作相对零点。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
quadrature u_quadrature (
    .clk(clk),
    .rst(rst),
    .a(a),
    .b(b),
    .position(position),
    .invalid(invalid)
);
```

## 仿真

[tb_peripherals](../tests/tb_peripherals.sv)　依次输入 00、01、11、10、00，等待同步延迟后检查 position=4。运行方式见[根目录说明](../README.md)。
