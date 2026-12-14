# SGD 数值边界补查

[独立输入脚本](sgd_bounds.py)依据 [Zebra P1134473-11EN Rev A](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf)逐项写出值域和报文。第 607–608 页提供单行 CR/LF、空格结尾与批量 END 三种封装。每个入口涉及 22 个写操作，初始字段表有 40 个端点拼写待补，没有数字可省字段需要另加空串。请求检查保留属性拼写、符号和小数位数，越界输入预期在本地报参数错误。实际结果以统一观察为准。

| 页码 | 判据 |
| --- | --- |
| 740–743 | 精度、海拔、经纬度分别核对十进制端点、六位小数表示和两侧相差百万分之一的值。 |
| 814、869 | 最大标签长度以英寸计，支持一位小数。ZT411 无底纸偏移在 203、300、600 dpi 下最大分别为 76、113、225 点，通用样本按取值并集构造。 |
| 899、902 | 两条 MQTT 连接的心跳和重试上限分别为 300、600 秒。第 902 页采用写入示例中的 `intreval`，保留与标题不同的拼写。 |
| 908、950–951、1290、1311、1488 | 远程端口、指示灯半秒计数、镜像计数器、网关间隔与漫游间隔分别核对上下限和邻接整数。 |
| 1209–1210、1321–1322、1325、1447–1448 | 备用端口取有效 TCP 端口，预设无其他服务占用。单连接空闲超时的 0 有独立含义，普通计时从 1 开始。 |
| 971、1094 | 区分绝对浓度、显式正负增量及 ZPL 相对浓度的十分位单位。保留整数字符串与小数写法的差别。 |

## 未核实判据

[第 1094 页及在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-zpl-relative-darkness.html)的相对浓度下界留空。由第 301 页的 `^MD` 最低增量 −30 和第 1094 页的十分位示例，可构造 −300 的兼容探测。[一份第三方 ZD421 配置记录](https://git.styrion.net/iteas/Iteas-weight-station/-/blob/master/captures/20260831-zd421-nach-firmware.txt?ref_type=heads)也列出了该范围，但无法据此推广到所有固件。对应三个封装均标为 `bounds/derived-unconfirmed`，不认定 −300 是厂商通用下限，也没有推断 −301 必定被拒绝。

[第 611 页的 allconfig 示例](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-sgd-printer-commands/c-sgd-json-javascript-object-notation-/c-sgd-get-allconfig-report.html)列出的备用端口范围包含 0，写入章节则要求有效 TCP 端口，故不把 0 当作必须拒绝或可监听的端口。定位、标签长度及浓度的一部分端点在手册以小数给出，整数等值写法另列为表示形式探测。本组只生成离线编码输入，未更改打印机配置。
