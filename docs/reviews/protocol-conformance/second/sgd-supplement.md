# Zebra SGD 18 项疑点补充查证

2026-12-13 核对 [第二轮复核表](sgd-review.tsv) 中的 3 项动作、11 项动词冲突和 4 项前缀残缺。**5 项找到同名、同动词且前缀完整的厂商语法或实例，1 项有明确的连接编号替换规则，12 项仍未找到直接依据。** 本次只补充文献记录，保留原复核标记。

| 类别 | 完整语法或实例 | 厂商替换规则 | 未获直接依据 |
| --- | ---: | ---: | ---: |
| Do 小节 | 2 | 0 | 1 |
| 查询或设置动词冲突 | 2 | 0 | 9 |
| 单行前缀残缺 | 1 | 1 | 2 |

页码以 [ZPL Programming Guide P1134473-11EN Rev. A](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf) 本地快照为准。该版第 607–610 页说明单行命令采用 `! U1` 前缀，读取无值，写入和动作可带值。判定“完整”要求其他 Zebra 资料在同一目标上明确给出前缀、动词、变量及适用参数位置。历史资料可为兼容写法提供依据，无法据此认定最新固件已验证。下列“旧版 A”和“旧版 B”分别指 Zebra 编程指南 P1012728-010、P1099958-001。

## 其他厂商资料提供了完整语法或实例

| 本版页 | 操作 | 独立证据与尚存差异 |
| --- | --- | --- |
| 634 | `do alerts.tracked_settings.zbi_notified` | [Link-OS 补编 P1058886-001 第 45 页](https://techdocs.zebra.com/link-os/2-14/webservices/content/link-os-pg-addendum-en.pdf#page=45)、[旧版 A 第 635 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=635)、[旧版 B 第 594 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=594) 的 Do 栏均使用 `! U1 do "alerts.tracked_settings.zbi_notified" "settings.name1,settings.name2,etc."`，值为逗号分隔的设置名列表。本版 Do 栏复制了 setvar，标题另用 `tracked_sgds`。旧资料不证明两者可互换。 |
| 672 | `getvar device.applicator.error_on_pause` | [旧版 B 第 699 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=699) 逐字给出 `! U1 getvar "device.applicator.error_on_pause"` 和返回值 enabled，列举 ZT610、ZT620。本版读取段落却写入 enabled。读取路径应避免执行该写入例。 |
| 903 | `setvar mqtt.conn1.server_address` | [Link-OS 6.7 发布说明第 7–8 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v6.7ReleaseNotes.pdf#page=8) 与 [7.1 发布说明第 46 页](https://prod-www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.1-ReleaseNotes.pdf#page=46) 给出的实例为 `! U1 setvar "mqtt.conn1.server_address" "mqtts://myserver.cloud.com:8883"`。本版原例缺感叹号。两份说明沿用相同示例，计一项。 |
| 1045 | `setvar usb.host.template_list` | [旧版 A 第 926 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=926) 和 [旧版 B 第 929 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=929) 明列 `! U1 setvar "usb.host.template_list" "value"`，说明 fill、up、down 三种操作。本版写入段落使用无值 getvar。历史取值表不支持把本版默认值 on 当作第四种动作。 |
| 1367 | `do weblink.logging.max_entries` | [Link-OS 补编第 76 页](https://techdocs.zebra.com/link-os/2-14/webservices/content/link-os-pg-addendum-en.pdf#page=76)、[旧版 A 第 1175 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=1175)、[旧版 B 第 1187 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=1187) 的 Do 栏均列出 `! U1 do "weblink.logging.max_entries" "value"`，范围 0–10000，零关闭日志。本版 Do 栏重复无值查询。第 1738 页的日志清除动作有不同的目标。 |

## 有明确替换规则，尚缺逐字命令

第 903 页的 `setvar mqtt.conn2.server_address` 在[在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-mqtt-conn1-server_address.html)同样缺少感叹号。[Link-OS 6.7 第 7 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v6.7ReleaseNotes.pdf#page=7) 明确规定 `mqtt.connX` 的 X 可取 1、2，第 8 页给出通用 `server_address` 字段和连接 1 的完整写法。按该规则可以构造连接 2 的单行命令。[MQTT API Guide P1129119-01EN 第 59 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/mqtt-api-guide-en.pdf#page=59) 另有连接 2 的实际 URI 赋值，采用 JSON 传输。两种资料共同支持连接编号及设置意图，但本次未找到连接 2 的完整单行原例，严格逐字计数单列。

## 尚缺直接依据的 12 项

| 本版页 | 操作 | 已查范围与不能替代的原因 |
| --- | --- | --- |
| 633 | `do alerts.tracked_sgds.max_log_entries` | [补编第 44 页](https://techdocs.zebra.com/link-os/2-14/webservices/content/link-os-pg-addendum-en.pdf#page=44)、[旧版 A 第 634 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=634) 与 [旧版 B 第 593 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=593) 的 Do 栏也使用 setvar。本版第 631 页的 do 明确指向 `tracked_settings`，仅拼写近似。 |
| 822 | `getvar ezpl.take_label` | [旧版 A 第 765 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=765) 只有无前缀的 getvar。[当前在线页](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-ezpl-take-label.html) 使用 U!。旧版所述位置与本版所述传感器亮度、默认值均有差异。不能从 setvar 例反推单行读取原文。 |
| 1151 | `setvar interface.network.active.arp_interval` | [旧版 A 第 776 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=776)、[旧版 B 第 747 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=747) 与本版的写入段及三分钟示例均使用带值 getvar。示例叙述支持配置意图，动词仍有冲突。 |
| 1210 | `getvar internal_wired.ip.port_alternate` | [旧版 B 第 1040 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=1040) 的读取仍是无值 setvar。[英文支持文章](https://support.zebra.com/article/000031643)、[法语](https://support.zebra.com/fr/article/000031643)、[墨西哥西语](https://support.zebra.com/es-MX/article/000017562)和[巴西葡语](https://support.zebra.com/pt-BR/article/000030364)实例均写入端口。[PrintSecure 指南第 37 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/printsecure-administration-guide-en.pdf#page=37) 的 getvar 目标仅为 `ip.port_alternate`。 |
| 1265 | `getvar ip.firewall.proxy` | [在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-ip-firewall-proxy.html) 的读取同样缺感叹号。[Link-OS 6.9 第 17 页](https://prod-www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v6.9-ReleaseNotes.pdf#page=17) 使用 setvar 配置代理。查询认证条目的命令不能证明代理 URI 的读取前缀。 |
| 1393 | `getvar wlan.8021x.peap.peap_password` | [在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-8021x-peap-peap-password.html) 读取段印成无值 setvar。单星号结果说明返回内容，不能证明查询动词。[PrintSecure 第 106 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/printsecure-administration-guide-en.pdf#page=106) 只列属性名。 |
| 1395 | `setvar wlan.8021x.peap.peap_username` | [在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-8021x-peap-peap-username.html) 依旧以 getvar 带用户名值。[PrintSecure 第 107 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/printsecure-administration-guide-en.pdf#page=107) 只列设置名。未找到该完整变量的独立 setvar 例。 |
| 1407 | `setvar wlan.band_preference` | [在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-band-preference.html) 写入语法与例子均作带值 getvar。[中文 ZT411/ZT421 第 101 页](https://www.zebra.com/content/dam/support-dam/zh_cn/documentation/unrestricted/guide/product/zt411-zt421-ug-zhcn.pdf#page=101)、[西语 ZT231 第 87 页](https://www.zebra.com/content/dam/support-dam/es_la/documentation/unrestricted/guide/product/zt231-ug-esla.pdf#page=87) 与 [ZE511/ZE521 第 48 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/product/ze511-ze521-ug-en.pdf#page=48) 对应菜单和 SGD 名称，没有逐字写入命令。 |
| 1552 | `getvar rfid.tag.read.result_line2` | [RFID 指南第 90 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/rfid3-pg-en.pdf#page=90)、[旧版 A 第 893 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=893)、[旧版 B 第 892 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=892) 仍用无值 setvar。RFID 第 88 页第一行的 getvar 指向其他变量。 |
| 1553 | `getvar rfid.tag.read.result_line1_alternate` | [RFID 第 89 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/rfid3-pg-en.pdf#page=89)、[旧版 A 第 894 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=894) 与 [旧版 B 第 893 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=893) 写 setvar。RFID 第 91 页的正确查询针对备用第二行。 |
| 1558 | `getvar rfid.tag.test.result_line1` | [RFID 第 94 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/rfid3-pg-en.pdf#page=94)、[旧版 A 第 899 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=899) 与 [旧版 B 第 898 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=898) 均用无值 setvar。测试执行命令只说明如何启动测试，无法确认第一行结果的读取语法。 |
| 1559 | `getvar rfid.tag.test.result_line2` | [RFID 第 95 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/rfid3-pg-en.pdf#page=95)、[旧版 A 第 900 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=900) 与 [旧版 B 第 899 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=899) 同样使用 setvar。两条结果变量的同类排版不能互相证实。 |

## 复查边界

本版 PDF 与对应在线章节逐项核对。通过厂商站点检索历史资料时，以变量全名、目标动词和 `! U1` 为检索项，检查命中的实际命令行，排除仅命中目录、菜单、支持矩阵或其他变量的结果。旧版 A、B 及补编的直接下载在本机出现 TLS 连接失败，这三份采用搜索索引中 Zebra 官方 PDF 的对应页正文，未获得本地全本哈希。未命中只说明本次查证不足。所有机型、固件及实际回包均未通过本次资料工作验证。

本轮另从厂商站点下载并通读相关章节，以下 SHA-256 可用于复核文件版本。

| 文档 | SHA-256 |
| --- | --- |
| Link-OS 6.7 P1105470-15EN | `840fef8d5cc8de9318e53c41cfae4a00b93200fd6ce65146ed79a1bd05c26325` |
| MQTT API Guide P1129119-01EN | `d4d183ea06164831d04d7fe97875233f49f7496252095cbf7c46093d15f53aa7` |
| PrintSecure P1099957-12EN | `38d13afc8442a6cbd9067e739603f929de3c4538101f8f1901e3776793921c28` |
