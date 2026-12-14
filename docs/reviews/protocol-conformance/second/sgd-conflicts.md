# SGD 四处命令目标的第二次核对

以 2026-12-13 本地 [P1134473-11EN Rev A](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf) 及[首轮报告](../sgd.md)为基准。四项中，一项取得 Zebra 现行机型手册的独立语法依据，一项找到旧版印刷证据，两项仍缺对应动作的明确指令。本文只核对文献，不修改实现，也未向设备发送指令。是否已计入自动化通过数以本轮 SGD 结果为准。

| 操作 | 独立交叉证据 | 验收判断 |
| --- | --- | --- |
| `setvar usb.mirror.path` | [编程指南第 1058 页](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-usb-mirror-path.html)写入示例与第 1048 页的应用目录相同。[ZD421/ZD621 P1123730-06EN Rev A 第 235 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/product/zd421-zd621-ug-en.pdf#page=235)、[同系列在线操作指南](https://docs.zebra.com/us/en/printers/desktop/zd421-and-zd621-desktop-printers-user-guide/c-zd421-zd621-ug-usb-host-port-and-link-os-usage-examples/t-zd421-zd621-ug-exercise-1-copy-files-to-a-usb-flash-drive-and-perform-usb-mirror.html)以及 [ZE511/ZE521 P1117212-03EN 第 115 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/product/ze511-ze521-ug-en.pdf#page=115)均直接列出 `! U1 setvar "usb.mirror.path" "path"`。同页另列 `usb.mirror.appl_path`，两者默认值分别为 `zebra` 和 `zebra/appl`。 | **有直接语法证据。** 可为上述机型建立独立写入用例。两份手册对文件传输方向和目录位置的解释有差异，具体写入效果及其他机型仍待验证。 |
| `getvar rfid.antenna_sweep` | [当前编程指南第 1527 页](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-rfid-commands-/r-sgd-rfid-antenna-sweep.html)和独立的 [RFID Programming Guide 3 P1062165-05EN 第 66 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/rfid3-pg-en.pdf#page=66)均查询 `rfid.adaptive_sweep`。2017 年 [P1062165-003 Rev A 第 80 页](https://cpws.zebra.com/cpws/docs/ait/KA_files/8973/rfid3-pg-en.pdf#page=80)查询 `rfid.adaptive_antenna`。2019 年 [P1062165-004 Rev A 第 82 页，经销商镜像](https://www.alcaidc.com/public/Product/manual/ZD500R/ZD500R%20RFID%20Programming%20Guide%203.pdf#page=82)则直接印出 `! U1 getvar "rfid.antenna_sweep"`。 | **旧版有直接记录，现行版仍冲突。** 找到了 2019 年版的第三方副本，未核实相同版本厂商原站文件。第 1641 页还并列列出 adaptive_antenna 与 antenna_sweep，三种目标不能视为同义。 |
| `setvar device.unpause` | [当前第 791 页](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)两个动作都指向第 737 页的 `device.pause`。[较早版本第 740 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=740)及[另一版第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703)仅在 do 中明确使用 unpause。[厂商校准文章](https://support.zebra.com/article/000034877)也只给出了 do。 | **仍缺 setvar 直接依据。** do 的空字符串和 now 不能推导成 setvar 参数。第 1631、1655、1678 页只证明命令名被列入支持表。 |
| `getvar wlan.region_code` | [当前第 1486 页](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-region-code.html)与[早期第 1256 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=1256)查询的都是第 1412 页单独定义的 `wlan.country_code`。[Link-OS 6.2 发布说明第 49 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v6.2-ReleaseNotes.pdf#page=49)分别列出地区和国家设置，某些机型两者的默认值不同。 | **仍缺 getvar 直接依据。** 第 1648、1671、1696 页的支持矩阵和明确的 setvar 均不能单独证明查询形式，不能用国家代码的响应代替地区。 |

## 复核方式

逐页核对完整操作名、属性名、引号与参数。检索 PDF 文本时合并下划线前后的换行，独立核对容易混淆的相邻章节和厂商按机型发布的操作指南。网络索引有旧版分页，表内编程指南页码一律按本地版本。下列 SHA-256 对应直接下载并核对页文的文件。

| 资料 | SHA-256 |
| --- | --- |
| P1117212-03EN | `9507429cd567d3d196a65aaa59767506b059eadb523ed45d6a1d581647869196` |
| P1062165-05EN | `00943e14952633b22b97341c233a736f0ce53d0cf1846af6ae9a9f3aeb13c8e8` |
| P1062165-004 Rev A，经销商镜像 | `f31b9260faedaca48e080248ea9ccb8593ac6c9ab55ceab9ee169b55cd7e1b6e` |

若后续单独安排设备验收，可按编程指南第 611 页保留对应型号及固件的 allconfig 属性、访问级别和脱敏响应。对于地区及 RFID 的读取，需分别验证属性实际返回值。对于恢复打印和 USB 路径的写入，需核实状态变化与各自作用范围。未在本轮执行这些设备操作。

## 交叉证据补记

[Zebra 支持文章 000014662](https://support.zebra.com/article/000014662)明确区分地区和国家，表内写明 `wlan.region_code`，并说明如何分别查询两者。索引中代码示例却写作 `wlan.region _ code`，同组国家代码样例也出现分隔空格。这能支持旧款 QLn 有地区查询意图。删除引号内的空格属于对文档的修订推断，未将其按现行版逐字节证据入账。文章中的分组值不能用于替代所有固件的返回值。

本批两个入口都实际加入了 `setvar usb.mirror.path` 和历史读取 `getvar rfid.antenna_sweep`，分别与 USB 应用目录和另两种 RFID 查询分开。两条未登记的候选继续保留在原始 1,490 项清单中。未根据恢复打印的标题新增未经证实的写操作。
