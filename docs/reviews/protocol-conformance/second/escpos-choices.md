# ESC/POS 参数候选补查

[独立样本](escpos_choices.py)供[字段清单](fields.tsv)中缺少直接正例的 41 个参数使用，涉及 32 个表单。以 9,111 条输入为基线，新增 515 个独立正例，包含 152 条非空回执声明。按表单、参数位置及实际输入字符串复算，覆盖此前缺少的 466 项候选。一个输入可以同时涉及多个选项。样本脚本不读取字段表、实现、程序输出或其他预期集合。

| 证据组 | 表单数 | 新增输入数 | 主要检查 |
| --- | ---: | ---: | --- |
| 字形与排版 | 10 | 114 | 16 点字模、字体别名、字符集和代码页、Shift JIS 两段端点、模块宽度、计数器对齐 |
| 设备配置与查询 | 9 | 384 | 蜂鸣时间和事件、自动布局、串行速率、旧版字节、逐位开关、设备信息和维护计数器 |
| 标签与纸张 | 3 | 6 | 两种标签基准、布局字段省略与 JSON 单项设置 |
| 图形与复合码 | 10 | 11 | 多阶光栅和 BMP、堆叠扩展码与二维复合组件 |

## 样本观察

从首次组合运行的两份观察文件中按完整样本 ID 分别取出上述 515 条，使用独立预期调用 `gate.verify`。两条路径各自有 515 个唯一结果，报文与回执声明均无差异。组合运行中其他协议的结果另行核验。

## 手册核对

- [ESC &](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_ampersand.html) 的字体 C 取宽 8、高 16。[FS 2](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_2.html) 与 [FS ?](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_questionmark.html) 对日文 Shift JIS 选取 EC 40、EC 7E、EC 80、EC 9E，跳过 7F。国际字符集和代码页分别按 [ESC R](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_cr.html) 与 [ESC t](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lt.html) 各机型列出的范围核对。
- [离线蜂鸣](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lparen_ca_fn98.html)与[指定事件蜂鸣](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lparen_ca_fn99.html)中，发声时间 1 至 50 以 100 毫秒为单位，255 是特殊值。仅检查离线构造的报文。[串口速率](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn11.html)采用十进制文本，[旧版字节](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn13.html)仅限 3.01 及更早版本的兼容语法。
- [GS I](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_ci.html) 分别核对单字节 ID、含选择器的 A 类信息及 B 类信息声明，未构造设备身份数据。[GS g 0](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lg_0.html) 和 [GS g 2](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lg_2.html) 的通用类别表按 10 至 79 以及 138 至 207 核查编号和小端编码。[SB-m30 Rev.B 第 116–118 页](https://download4.epson.biz/sec_pubs/bs/pdf/SB-m30_escpos_ja_revB.pdf#page=116)另列切纸计数器 110、111、238、239，前两个可复位。通用类别内的编号仍需按具体机型核对可用性，不能断定每个编号都已分配到某种设备。
- [布局功能 49](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn49.html) 省略原点时保留首个分号。标签样本下边缘至打印起点 6 mm、标签间隙 3.5 mm、切纸位置 2 mm，印区高 40 mm、周期 50 mm。沿用原点的样本假定原设置为标签底边。[功能 51](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn51.html) 省略浓度或停位时，JSON 只包含一项。
- 多阶光栅选用 [GS ( L / GS 8 L 功能 67](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn67.html)、[83](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn83.html) 和 [112](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn112.html) 允许的单色面。BMP 在[标准模式](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_cd_fn67.html)转换为多阶图形。[复合码功能 480](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn480.html) 的组件 49 分别使用 65 和 66，检查存储帧，未断言与全部线性组件均可组合。

## 复核范围

在仓库根目录以 `python3 -B` 导入脚本，将 `cases()` 传给 `tool.check_second.prepare("escPos", ...)`。按 ID 排序的预期集合 SHA-256 为 `c8437155baca9bc5c28b08aba9ff439e8eefc2107e5a402f588a0c8805ed170b`。与第二批基线的 ID 无交集。所有字段选择均为软件样本，未执行蜂鸣、存储、复位或打印。单项选项覆盖无法证明全部参数组合、机型限制、异步响应或纸面效果。
