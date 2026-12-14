# SGD 机型适用范围核对

2026-12-13 核对 [Zebra P1134473-11EN Rev A 第 1626–1698 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=1626)。73 页共有 74 段表格，第 1650 页同时列出工业与桌面机型。**表中的 X 只表明厂商为该组机型列出此名称。** 它没有区分读、写和执行，也没有声明历史固件适用范围。本次不增加命令样本通过数。

| 原表 | 页码 | 型号列组 | 行数 | X 数 | 全空行数 |
| --- | --- | ---: | ---: | ---: | ---: |
| 工业 | 1626–1650 | 7 | 776 | 3,073 | 85 |
| 桌面 | 1650–1673 | 10 | 771 | 3,922 | 118 |
| 移动 | 1674–1698 | 10 | 780 | 4,098 | 117 |
| 合计 | | 27 | 2,327 | 11,093 | 320 |

[逐行记录](sgd-models.tsv)保留页码、页内行号、名称、每个 X 的位置和逐列标记。每页从 1 开始，只数数据行，跨行名称只占一行。坐标为 PDF 页面左下角起算的百分之一点。按[原表列序与型号](sgd-models-columns.tsv)从左到右读标记，短横线表示空格。工业第二列保留原印刷末尾的斜杠。操作后的 @ 数字指向[逐操作证据表](sgd-proof.tsv)行号，表头为第 1 行。

## 逐操作对照

[操作反查表](sgd-models-operations.tsv)为每条记录列出三张表的页码、行号及标记。同一属性名可以对应多个操作。缺行和空白均不自动解释为不支持。

| 原始来源 | 同名且至少一格 X | 同名各列全空 | 无同名行 | 记录数 |
| --- | ---: | ---: | ---: | ---: |
| 语法 | 1,161 | 38 | 248 | 1,447 |
| 待复核 | 30 | 0 | 9 | 39 |
| 目标冲突 | 4 | 0 | 0 | 4 |
| 补录 | 4 | 0 | 14 | 18 |
| 合计 | 1,199 | 38 | 271 | 1,508 |

其中 `device.unpause` 和 `wlan.region_code` 在三张表的标记均为工业 `---XXXX`、桌面 `-----XXXXX`、移动 `X-X-XXX-XX`。这两项仍保留[动词与目标冲突](sgd-conflicts.md)，不能凭相同标记增补写入或读取命令。

## 差异与歧义

三张表有 880 个不同名称，操作表有 943 个不同名称，按大小写和完整拼写精确匹配 751 个。[未对齐清单](sgd-models-unmatched.tsv)列出仅矩阵出现的 129 个和仅候选或补录出现的 192 个。矩阵的 165 行未匹配记录中，90 行去掉末尾 a 或 b 就会与操作表同名。原表未给出可普遍采用的去尾规则，保留原拼写。

对仅矩阵出现的 129 个名称，在本版矩阵之外的全文中检索独立名称，合并下划线两侧的排版空白，不接受更长属性的前缀或后缀。6 个名称有命中，另 123 个未命中。第 1089 页只在说明中提到 `zpl.command_prefix`。其余五个名称也是章节标题，但正文查询示例使用另一名称。

| 页面 | 原表及章节名 | 示例读取目标 |
| ---: | --- | --- |
| 646 | `capture.channel1.count` | `capture.count` |
| 778 | `device.serial_numbers.wired_ethernet_option_board_date` | `device.serial_numbers.ethernet_option_board_date` |
| 1000 | `sensor.front_bar.ppr_out_thold` | `sensor.front_bar.paper_out_threshold` |
| 1061 | `usb.mirror.success_time` | `usb.mirror.success_time.fm` |
| 1167 | `interface.network.active.server_address` | `interface.network.server_address` |

这五条示例查询均能在操作表找到对应的同页样本。没有把不同拼写当作别名或新增命令。上述检索局限于本版 PDF 的文本层，不能排除其他手册或固件提供了更多属性。

## 复算与校验

在 macOS 仓库根目录准备本轮 `build/quality/conformance/sources/zpl.pdf` 及对应的 `zpl.txt`，执行 `python3 -B docs/reviews/protocol-conformance/second/sgd_models.py`。需要 Python 3.11 以上版本和带 PDFKit 的 Swift 环境。

[核对脚本](sgd_models.py)先校验[来源摘要](../manuals.json)，再调用[逐字坐标提取](sgd_models.swift)，无需加载生产目录。表头按每行坐标及整页文本顺序分别核对。每段的全部名称与 X 数逐项对齐整页文本，并校验各列总数及两项冲突的列序。第 1630、1655、1678 页接续跨行名称，第 1665、1697 页保留错位的 a，第 1680 页第一列的单个 X 右移 1.61 点，均已单列说明。

复算时又在内存中分别删除末行、将一格 X 从第四列移至第一列、改变一个名称的大小写，三个反例均触发校验失败。整页文本与坐标来自同一份 PDF，可检查提取错误，无法验证厂商表格自身是否完全准确。未访问打印机。
