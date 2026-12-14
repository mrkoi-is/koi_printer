# SGD 离散参数取值补证

核对 [Zebra P1134473-11EN Rev A](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf) 与第二批的初始[字段清单](fields.tsv)。CPCL 和 ZPL 的 SGD 入口各有 51 个参数尚未直接出现全部候选值，[补录脚本](sgd_choices.py)为每个入口独立构造 164 个取值。每个值采用 3 种封装，各入口新增 492 条输入，共 984 个不同 ID。

| 每个入口 | 操作数 | 不同补录值 | 含三种封装的输入数 |
| --- | ---: | ---: | ---: |
| 固定属性写入 | 45 | 140 | 420 |
| Weblink 两个连接的写入和动作 | 4 | 12 | 36 |
| 用户变量创建和范围修改 | 2 | 12 | 36 |
| 合计 | 51 | 164 | 492 |

字段清单只用于圈定范围和事后比较。每条期望字节均由手册的命令行语法、动词、属性名、取值和封装组合得到。初始补录检查中，每个入口的 164 项与原缺项逐一相等，和该入口原有 8,925 条输入的 ID 交集为零。补录的输入数量与实际执行通过数分开统计，后者以两条软件通路的观察结果为准。

## 证据来源

- 按第 607–608 页检查两种单行结束符和采用 `! U`、`END` 的批量封装。批量样本只包含一个操作，不验证多个设备响应的分隔。164 个取值中，158 个用于 setvar，6 个用于 do。均检查该操作不声明查询响应。
- 152 个标量对应明确的属性、动词及手册取值。第 1363 页分别列出两个连接的 setvar 和 do，对每个组合补查三个非默认值。第 693 页明列交互下载模式的恢复默认值示例，范围超出第 757 页列举的三个网络分支。第 842 页保留已弃用的诊断打印写法。
- 其余 12 个值依据第 795–797 页构造，检验四段创建和三段改范围的冒号位置。覆盖字符串长度、整数、小数、逗号分隔选项及三种 UPDOWN 类型。生成样本时取合法默认值，改范围假设已有同名同类型变量。原样本已覆盖的 INTEGER 创建与 CHOICES 改范围不重复计数。这里不验证设备内变量的创建、持久化或断电行为。
- 第 718 页按 Values 栏完整拼接换行的日期文本，Result 栏的最后一项少一字母。第 1107 页的标题为 Bluetooth 属性，按写入示例采用 `device` 前缀。第 1123 页概述称三档，取值段明确列有第四档。第 607 页的概述要求小写，第 881、1535、1560 页等专章列有大写值，保留专章拼写。第 1496–1497 页采用列出的文本值，未据此推断全部数字别名也已覆盖。

## 适用限制

第 651 页明确保留的 USB 主机端口没有作为通道选择正例。第 718 页排除彩色触摸屏机型，第 1107 页限定无显示器机型。第 881 页的 K 和 S 分别限定 KR403 和 ZE500，第 1117 页的功率等级 3 限定 ZT510、ZT610、ZT620。第 1535 页的多天线选择限定 ZT400 和 ZT600 系列 RFID 打印机，第 1560 页区分 UHF 与 HF。第 968 页的唤醒能力也受无线模块影响。取值证据按各自适用范围分别成立，不能拼成单台打印机的可执行配置。本组只供软件编码核对，未向设备发送指令。

## 复算

在仓库根目录运行以下 Python 片段，可核对补录输入和原有独立样本 ID。需要保留本轮门禁的原始样本文件。

```python
import json
import sys
from pathlib import Path

from tool.conformance.manuals import digest

sys.path.insert(0, "docs/reviews/protocol-conformance/second")
from sgd_choices import requests

base = Path("build/quality/second/accept/gate-03/second")
for protocol in ("cpcl", "zpl"):
    rows = requests(protocol, digest)
    path = base / (protocol + ".sgd") / "cases.jsonl"
    old = {json.loads(line)["id"] for line in path.read_text().splitlines()}
    new = {r["id"] for r in rows}
    assert len(old) == 8925 and len(new) == len(rows) == 492 and not old.intersection(new)
    assert len({r["command"] for r in rows}) == 51
    assert len({(r["command"], tuple(r["args"])) for r in rows}) == 164
```
