# PWM 输出

**工程源文件**　[pwm.sv](pwm.sv)

## 参数与时序

|模块|参数|默认值|含义|
|---|---|---|---|
|pwm|PERIOD|2500|一个周期包含的系统时钟拍数|

PERIOD 为时钟拍数且大于零，50 MHz 下 2500 对应 20 kHz。duty=625 为 25%，0 常低，大于等于 PERIOD 常高。下一周期生效，无互补死区。

时序逻辑使用 clk 上升沿，rst 为同步高有效。

## 例化

以下为父模块内的连接模板。按源码端口位宽声明同名信号，再连接用户逻辑。

```systemverilog
pwm #(
    .PERIOD(2500)
) u_pwm (
    .clk(clk),
    .rst(rst),
    .duty(duty),
    .wave(wave)
);
```

## 仿真

[tb_peripherals](../tests/tb_peripherals.sv)　缩短为 PERIOD=8、duty=2，检查每周期刚好两拍为高电平。运行方式见[根目录说明](../README.md)。
