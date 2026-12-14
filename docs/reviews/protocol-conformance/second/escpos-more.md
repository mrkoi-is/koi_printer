# ESC/POS 单一正例表单补查

[追加样本](../../../../tool/conformance/second/escpos_more.py)按第二批基线的[表单记录](form-proof.tsv)选取 97 个带参数且只有一个正例的表单。对其中 96 个表单独立编写 215 条成功预期，含 10 条非空回执声明。所有预期均有明确的回执字段。样本 ID 与第二批基线的 8,896 条输入无交集，各追加报文本身也互不重复。若某些基础枚举曾在第一批出现，不将其累计为额外的语法分支。

**另 1 个保留未决。** [GS ( E 功能 52](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn52.html) 在格式中列出单字节 m，范围段给出长度 17、功能号 52 及带结尾零的介质名，介质表只列出 `LinerFreeLabel`。该页没有给出 m 的可选值。基线的 m 为 0，尚无证据证明 m 为 1 或 48 也合法。未把相同值改写成另一种数字文本来增加覆盖数。

| 样本组 | 表单数 | 输入数 | 核对重点 |
| --- | ---: | ---: | --- |
| 排版和字形 | 23 | 84 | 位掩码、数字别名、机型字符表、十六位坐标、小端边界、32 个制表位、单字定义及字码 |
| 设备与计数器 | 15 | 26 | 蜂鸣格式、事件对、带定位的布局、可复位与累计计数器、递减与停止 |
| 设置 | 22 | 44 | 记录次序、单字符区间、名称长度、旧版字节、模式切换、存储区与自动载入 |
| 图形及符号 | 14 | 28 | 图形键、分辨率、位图跨字节行宽、二进制符号存储上界、复合码线性类型 |
| 一维码 | 22 | 33 | 校验位可选长度、压缩与非压缩输入、偶数位、代码集切换、应用标识及控制字节 |

## 首次观察的差异

[FS ( E 功能 64 英文版](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lparen_ce_fn64.html)和[日文版](https://download4.epson.biz/sec_pubs/pos/reference_ja/escpos/fs_lparen_ce_fn64.html)都将事件初始值单独列出。每个事件 a 的开关 n 可取十进制 48 或 49，每条命令包含 1 至 5 组。初次复跑时，原生请求与 SDK 序列均拒绝下列两项非默认设置。两项预期保留，未按运行结果更改。

| 十六进制输入 | 预期报文 | 核对内容 |
| --- | --- | --- |
| `40 31` | `1C 28 45 04 00 40 02 40 31` | 启用开机时打印顶部标志 |
| `40 31 41 30 42 30 43 31` | `1C 28 45 0A 00 40 02 40 31 41 30 42 30 43 31` | 四个事件均切换为与初始值相反的设置 |

功能号和固定选择器占两字节，长度取 2 加两倍事件数。机型可用事件、行首条件和页模式限制另行验证。

## 手册与解释范围

- 行号取自 [Epson 命令索引](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/commands.html)。[ESC D](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_cd.html) 的末尾零不计入位置数。[FS 2](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_2.html) 的字码和位图尺寸分别按日文 JIS、中文机型取值。不同机型的参数范围取并集，未假定一台设备支持全部组合。
- [GS ( M 功能 1](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cm_fn1.html) 的通用手册只说明存储区 m 因机型而异。[Epson SB-m30 Rev.B 第 76–77 页](https://download4.epson.biz/sec_pubs/bs/pdf/SB-m30_escpos_ja_revB.pdf#page=77) 明确给出功能 1 可取 1、49，功能 2、3 可取 0、1、48、49。功能号和存储区别名分别核验。
- [GS ( E 功能 13](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn13.html) 按版本区分蓝牙名称的高字节和不同长度。[功能 51](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn51.html) 的两种停纸方式与六种浓度组合扣除基线已有组合，核对剩余 11 种完整 JSON。未验证设备持久化或传感器响应。
- [PDF417](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn080.html)、[MaxiCode](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn280.html)、[Aztec](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn580.html) 和 [Data Matrix](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn680.html) 的存储帧长度均计入固定的三个字段。上界按各功能长度表分别减三。验收范围限于存储命令，不据此断定数据能装入单个可打印符号。
- [GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) 采用功能 A 的 NUL 结尾或功能 B 的显式长度。UPC-E 压缩与展开使用同一示例号的两种表示，Code 93 含零和 127。通过检查不能推断硬件输出的可读性。

## 独立复核

在仓库根目录可单独核查样本来源、目标、数量和输入去重。按 ID 排序的预期摘要为 `7879bb3689ac3e334e9d75b02bd747e4261c0a0a268ccbf90f909939b34cf3fc`。执行结果由[统一补查](more.py)分别通过原生路径、SDK 序列和编辑器核对。编辑器在每个追加表单中取一个成功样本。

```sh
python3 -B - <<'PY'
from pathlib import Path
import sys
sys.path.insert(0, "docs/reviews/protocol-conformance/second")
from more import collect, gate

target, rows = collect(Path("build/quality/second/accept"), "escPos")
assert target - {r["command"] for r in rows} == {"GS ( E <fn=52>"}
assert len(rows) == len({bytes(r["expected"]["bytes"]) for r in rows}) == 215
print(gate.signature(sorted(rows, key=lambda r: r["id"])))
PY
```
## 修复与回归

[开关校验](../../../../koi_printer_command/lib/src/native/koi_esc_pos_control_commands.dart)分别检查事件与开关。旧测试将 41 30 误判为非法，现检查其实际编码，并用 41 32 验证非法开关。[专项测试](../../../../koi_printer_command/test/epson_native_user_contract_test.dart)逐一检查五个事件及全部 256 个开关字节，另查 32 种五项组合、缺项、错误事件及长度越界。原误拒报文在两条路径均已得到正确字节。
