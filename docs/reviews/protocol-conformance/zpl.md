# ZPL II 软件符合性复核

基准为 [Zebra ZPL Programming Guide P1134473-11EN Rev A](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf)，文件摘要和页码见 [manuals.json](manuals.json)。本次仅验证软件。Zebra SGD 单独计数。

| 范围 | 复现与修正 | 独立证据 |
| --- | --- | --- |
| 原生参数省略 | 第 54、94–95、104、148–149、326–327 页。允许打印速度简写 `^PR4` 和 `^BCN,,N,N,N,A` 继承前置 `^BY` 的条高。中间保留分隔符，尾部可省略。 | [命令测试](../../../koi_printer_command/test/zpl_defaults_contract_test.dart) 按手册写入参数与预期字节。53 种命令的 1,836 个参数位置组合，逐个验证短列表及完整列表。另测枚举、上下限、自定义分隔符和无效输入。 |
| 字体、条码与字段 | 第 62–63 页 `^A@` 可复用字体。第 78、111、142 页的 PLANET、MicroPDF417、UPC-A 条高上限为 9,999 点。第 190 页 `^FD` 允许 3,072 字节。第 351 页 `^ST` 保留省略的钟表字段。 | 上述测试和 [官方变体回归](../../../koi_printer_command/test/official_command_variants_test.dart)。第 146 页两幅示例图明确使用 `^BXN,10,200` 和 `^BXN,10,200,,,,,2`，空转义符由固件决定。显式转义符仍检查前缀及分隔符冲突。 |
| 标签模板与预览 | `zplBarcodeHeight` 定义默认点高，`inheritZplHeight` 控制继承。9 种一维码在使用时显式写入 `^BY`。旧模板保留固定高度，切换后仍保留原值。无默认高度、越界或跨协议使用时拒绝输出。 | [SDK](../../../koi_printer_command/test/zpl_height_inheritance_test.dart)、[编辑器](../../../koi_printer_editor/test/zpl_barcode_inheritance_test.dart)、[预览](../../../koi_printer/test/zpl_label_preparation_test.dart) 分别检查实际字节、JSON、切换行为、条高与可读文字位置。 |
| 结构化速度 | 第 54、326–327 页。`zplPrintSpeed`、`zplSlewSpeed`、`zplBackfeedSpeed` 允许数字字符串和字母代号。全部省略时不写 `^PR`。预览提示速度会影响后续标签。 | [速度回归](../../../koi_printer_command/test/zpl_print_rate_contract_test.dart) 覆盖 8 种参数位置组合、代号、JSON 和跨协议拒绝。[编辑器回归](../../../koi_printer_editor/test/zpl_print_rate_test.dart) 覆盖设置、清除及预览提示。 |
| 延迟切纸 | 第 306 页正文另有目录未列的 `~JK`。需预先处于 `^MMD` 模式。SDK 标记需单独发送，编辑器阻止在其前后拼接指令。 | [原生指令编辑器回归](../../../koi_printer_editor/test/zpl_native_sequence_test.dart) 覆盖顺序、逆序以及重复追加。未向设备发送指令。 |

## 手册内的写法冲突

- 第 181 页格式行写作 `~DV`，标题、正文与第 183 页字体示例均使用 `~DY`。按示例编码。
- 第 318 页格式行写作 `^PL`。[该页标题和正文](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-pl.html)、[第 321 页的引用](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-pn.html) 和 [KR403 支持说明](https://support.zebra.com/article/000015696) 均使用 `~PL`。保留控制前缀。

## 复查

在项目根目录运行以下命令。命令层 276 项、预览与作业 31 项通过。编辑器原有 47 项回归及新增速度用例通过。

```sh
(cd koi_printer_command && dart test --concurrency=1 test/zpl* test/native* test/official_command_variants_test.dart test/koi_json_serialization_test.dart)
(cd koi_printer && flutter test --no-pub --concurrency=1 test/zpl_label_preparation_test.dart test/zpl_job_contract_test.dart)
(cd koi_printer_editor && flutter test --no-pub --concurrency=1 test/zpl_barcode_inheritance_test.dart test/zpl_print_rate_test.dart test/zpl_native_sequence_test.dart test/native_command_catalog_widget_test.dart test/inspector_roundtrip_test.dart)
```

这些组合只穷举所列样本的参数位置。仍需逐分支补齐设备状态、固件差异、字段数据语义、回包和上层等价性证据。结构化标签继续拒绝通用的 `speed` 和 `density` 设置，原生 `^PR`、`^MD` 的编码证据独立保留。尚不能判定整个 ZPL II 已严格符合手册。
