# ESC/POS、CPCL 与 ZPL 剩余端点复核

2026-12-13 按[未见字面值清单](bounds-open.tsv)查了 52 个目标。**14 个 ZPL 字段有数值相同且按手册补零的实际样本。** 其余 38 个目标分别涉及跨参数限制、公开表格范围、机型适用性或未定义的取值。保留全部原始行，未把参考样本算作指定端点的正例。

| 范围 | 行数 | 核对结论 |
| --- | ---: | --- |
| ZPL | 14 | 指定字段的十进制数值相等，原始字面值不同 |
| CPCL | 2 | 与单位换算后的有效区间冲突 |
| ESC/POS | 4 | 同轴起点与终点必须严格递增 |
| ESC/POS | 1 | NV 位图横向字节数超出明文范围 |
| ESC/POS | 2 | 列图颜色表未列出该编号 |
| ESC/POS | 28 | 未找到能支持该端点的机型与参数组合 |
| ESC/POS | 1 | 媒体设置查询的 m 参数未给出取值范围 |

[逐项结果](other-limits.tsv)分列标明同值 ID、参考正例 ID 和参考拒绝 ID。同一条报文可以同时证明多个字段。以下判断不变更门禁分母，也没有将手册未列的值一律判作非法。

## ZPL 的 14 个定宽数字

[Zebra 编程手册 P1134473-11EN 第 349 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=349)要求传感器和 LED 读数采用三位数字，标签点行下界印作 0001。[第 351 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=351)将月、日和时分秒写成两位数。核对时对整条命令比对原始字节，再逐字段检查十进制相等。

- `zpl/^SS/917ab2cf2c3d3e0bd275` 对应 `^SS000,000,000,0001,000,000,000,000,000`，含 9 个下界。
- `zpl/^ST/179c5c503e3d5db97ffd` 对应 `^ST01,01,1998,00,00,00,M`，采用 24 小时制，含本表的 5 个下界。

这里没有判定单个字符 0 或 1 能否作为未补零的 API 输入，也未验证设备校准及实际时钟。

## CPCL 的两个 SETFF 输入

[CPCL P1073699-001 第 232 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=232)要求第二参数 FeedSkip 在换算后为 5–50 点。任意正常计量单位的零均无法换算成五点。裸命令和单指令工具会话各保留第一参数 120，分别对照第二参数 5 与 0。显式零不能替代省略参数或直接写 SGD 变量。非零小数仍依赖设备单位。

## ESC/POS 的 36 个目标

### 可直接判定的组合与范围

- [GS ( Q 功能 49](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cq_fn49.html)按纸宽与起印方向限定各轴范围，且每轴都要求起点小于终点。在最大坐标 4799 上以 4799 为起点，或在非负坐标上以 0 为终点，均无法组成合法矩形。四项分别关联 4798 至 4799 或 0 至 1 的相邻正例，以及该轴两端相等的拒绝样本。拒绝样本验证严格顺序，不等同于逐个发送这四个极端值。
- [FS q](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lq.html)明确把横向字节数限制为 1–1023。两个长度字节虽能表示 65535，不能据此扩大范围。参考样本实际使用 1023。应对单图及多图分别检查宽度 1024 且载荷长度正确时的拒绝，排除实际由长度错误引发的拒绝。
- [GS ( L 与 GS 8 L 功能 113](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn113.html)的色号表列有 49、50、51，c 还与机型有关。两种封装都缺少使用 255 的列图依据。图案数据字节 d 可以为 255，不能借此证明色号 c 也能取 255。还需单独核查色号 52 和 255 的处理及兼容范围。

### 尚缺机型或取值依据

| 条目 | 行数 | 未解决的问题 |
| --- | ---: | --- |
| [DLE DC4 功能 3](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_dc4_fn3.html) | 8 | 五个参数均依机型而异。停止与连续响铃有专用意义，不能将其推广为全部字段可取零或 255。 |
| ESC ( A [功能 48](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lparen_ca_fn48.html)及[功能 97](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lparen_ca_fn97.html) | 3 | 缺功能 48 的重复 255 次与周期 1 的明确依据。功能 97 的定时格式不能直接继承预设音型的次数范围。 |
| [FS ( L 功能 80](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lparen_cl_fn80.html) | 1 | 十进制文本可写两位，仅凭长度不能确认 99 对指定机型有效。 |
| [FS q](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lq.html)、[列图功能 113](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn113.html)与 [GS v 0](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lv_0.html) | 6 | NV 纵向尺寸、两种列图的宽高及旧光栅行数均需机型数据。列图与光栅数据的排列和长度公式不同。 |
| GS ( E [功能 3](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn03.html)、[4](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn04.html)、[5](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn05.html)、[6](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn06.html) | 4 | 内存开关、保留位和自定义项需逐机型确认。字节 255 不自动对应有效编号。 |
| GS ( M [功能 1/49](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cm_fn1.html)、[2/50](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cm_fn2.html)、[3/51](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cm_fn3.html) | 6 | 两种功能号写法均需查证其存储区编号，未找到 255 的适用机型。 |
| [GS ( E 功能 52](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn52.html) | 1 | 报文格式含 m，范围段只说明总长、功能号和介质串。已有 m 为零的参考样本，255 的语法待核实。 |

## 核对方法

在仓库根目录执行 `python3 -B docs/reviews/protocol-conformance/second/other_limits.py build/quality/second/accept`。[核对脚本](other_limits.py)只读取本地结果。它核对原始样本锁和附加样本摘要，用 ID 关联原生与 SDK 两组观察，重放相关预期。输出的 Epson 编号指[指令索引](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/commands.html)行号，Zebra 编号为印刷页码。未向设备发送指令。
