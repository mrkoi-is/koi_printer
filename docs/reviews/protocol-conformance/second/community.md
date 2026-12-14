# 社区方案复核与回执测试

本轮只在本地构造命令和模拟输入。外部项目用于发现边界和设计反例，未引入运行依赖，未向打印机发送任何作业。厂商资料与社区实现有差异时保留原始差异。

## Zebra 与 SGD

[Link-OS Android 示例](https://github.com/ZebraDevs/LinkOS-Android-Samples)及厂商 [GET](https://techdocs.zebra.com/link-os/latest/pc_net/content/v503685/html/89a3f753-9073-8ccb-7a60-f44f6448a02e)、[SET](https://techdocs.zebra.com/link-os/latest/pc_net/content/v503685/html/ba5ee37c-d465-53e4-be28-b384d9f282c2) 接口将不同操作分开。因此按动词与完整键名核查两个协议入口，逐一比较字节和回执。

[Zebra 支持示例](https://support.zebra.com/article/000034877)使用 do "device.unpause" "now"。两个入口都通过了这条测试。[同名手册页](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)的设置示例使用 device.pause，无法据此确认 setvar device.unpause。[区域设置支持文章](https://support.zebra.com/article/000014662)中键名排版存在空格，无法解决 getvar wlan.region_code 与 wlan.country_code 的差异。保留[两项争议](sgd-conflicts.md)，不把相邻键或其他动词的成功算作通过。1,490 个文档候选中确认 1,488 个，另有 18 项补充操作，每个入口各 1,506 项。

[Zebra 编程指南第 263–265 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=263)说明交互模式会输出控制台头和版本。先复现缺失的声明，再修复 ^JI 的交互分支与 ~JI，检查关闭交互、关闭回显、默认值、前缀和分隔符。仅验证接收窗口与路由，未模拟完整 ZBI 解释器。

## TSPL 与 CPCL

[fintrace 的状态命令](https://github.com/fintrace/tspl2-driver/blob/master/src/main/java/org/fintrace/core/drivers/tspl/commands/status/TSPLStatusPollCommands.java)区分单字节和八字节轮询。按本项目手册保留原始结尾，未照搬该实现附加的换行。[tspl-core 的协议说明](https://github.com/thermal-label/tspl-core/blob/main/docs/protocol/tspl.md)提示二进制数据及分包边界。对八字节状态帧的七个间隙逐一选择切分或连续，共 128 种输入，另查四种帧标记错误。单字节路径分别遍历 0 至 255 和超长输入。CPCL 的语义按本项目自己的协议契约核对。

## ESC/POS 与预览

[python-escpos](https://python-escpos.readthedocs.io/en/latest/printer_profiles/capabilities.html) 和 [escpos-php](https://github.com/mike42/escpos-php) 都提供机型能力配置。未将通用配置视为机型实测。按 Epson [GS a](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_la.html)、[GS j](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lj.html) 区分订阅、首次上报和后续事件。另按 [GS ( E](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce.html)、[GS ( C](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cc.html)、[FS ( L](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lparen_cl.html) 的功能号分别审查写入、定位和查询。空回执声明仅说明当前请求未声明同步读取，不能推断链路无数据。

[BinaryKits.Zpl](https://github.com/BinaryKits/BinaryKits.Zpl/blob/develop/README.md) 可作为本地渲染对照。字体映射和设备资源会影响结果，仍需独立的资源、字体与设备状态样本。见[预览记录](preview.md)。

## 复核入口

[专项测试](community_contract_test.dart)通过八项。[双路径审核](direct_reply.py)先查源文件及输入和两路结果摘要，对新增的每个空回执预期分别篡改两条路径，删除整条结果、删除字段、插入错误回执、移除刺激字节。每项要求识别八次篡改。PNG 允许不同的无损压缩流，必须独立通过头、长度、校验码与解压后原始内容检查。[逐条结果](direct-reply.tsv)只列新增复核及待核对项。重跑命令见[分层记录](results.md)。

## CPCL 终止行

[Zebra CPCL 第 44 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=44) 的总览与[第 47 页正文](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=47)不一致。[Labelize 解析器](https://github.com/GOODBOY008/labelize/blob/829f49c51840e20ed84577ba6020cf8ab49ec388/src/parsers/cpcl/parser.rs)及其[示例](https://github.com/GOODBOY008/labelize/blob/829f49c51840e20ed84577ba6020cf8ab49ec388/testdata/unit/cpcl_2d_graphics.cpcl)使用 ENDAZTEC。[Brother 兼容指令表](https://download.brother.com/welcome/docp100393/cv_rj42_td4d_eng_ptemp_309.pdf#page=139)也区分两种码制。按 Zebra 专门章节验证现有实现，[8 个独立测试](aztec_contract_test.dart)覆盖四种命令名与文本、二进制入口各 4 条成功和 4 条拒绝输入。仅检查本项目字节与拒绝行为，未运行外部渲染器，未把其他品牌的支持情况推及所有 Zebra 固件。

## 依赖上下文的 25 个样本

[上下文测试](context_contract_test.dart)读取本次直接回执复核导出的冻结输入。按 Epson [分块握手](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cc.html)区分 ACK 后仍有数据和已经结束两种会话。另按 [DLE DC4 功能 3](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_dc4_fn3.html)区分启动和停止蜂鸣，[GS ( E 功能 51](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn51.html)核对介质设置。CPCL 的 16 个格式调用、6 个延迟调用和 TSPL 的 2 个程序调用均用模拟连接检验同一组字节的两条处理路径。对有输出的文件，调用方指定四字节响应，分两次送达。对无输出的文件，检查发送完成以及写入字节。文件本身的执行、任意回执长度和真实时序仍未证实。

## Zebra 开源应用与历史机型

按 [SmartKiosk 示例](https://github.com/ZebraDevs/SmartKiosk-Print-Demo/blob/23ef0a45b6dcf91d3b9cf0c6216a140752e48b17/app/src/main/assets/copy_config.txt)选取 6 条配置和 1 条校准操作，分别从 CPCL 与 ZPL 的专用 SGD 入口核对字节。首次测试把校准指令固有的空字符串误作调用参数，改用无参调用后仍逐字节要求在报文中输出双引号空串。区域写入与国家写入是不同的键。社区 [Zebra 模拟器](https://github.com/codyps/zpl/blob/65ba626db180bfb5b9002275718c681a0278d55b/zebra-simulator/README.md)也将解除暂停列为 do 动作。以上均未证明争议的另外两个动词。

[旧版无线配置指南第 21 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/wirelessconfig-h1-en.pdf#page=21)另列 wlan.international_mode。用通用 CPCL 入口完成了读取、写入 on 和写入 off 的组包和声明测试。该历史键未纳入 1,490 项现行指南候选，也未计入专用 SGD 目录通过项。历史机型的适用范围、专用表单和跨入口等价仍须单独核验。
