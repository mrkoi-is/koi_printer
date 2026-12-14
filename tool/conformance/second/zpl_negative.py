"""ZPL manual counterexamples for the remaining parameterized forms."""

FIXED = set(
    """
~HS ~EG ^HT ^LF ^PH ~PH ^PP ~PP ~PS ^HL ~HL ^HR ~DN ^FR ^FS ~JA ~JB ~JC ~JD
~JE ~JG ~JI ~JK ~JL ~JN ~JO ~JP ~JQ ~JR ~JX ~KB ~PR ~WC ^XA ^XB ^XZ ~NR ~NT
~WL ~WR ~HB ~HD ^HH ~HI ~HM ~HU ^WE ^WL ^WX ^RL
""".split()
) | {"^FT <inline>"}


def cases():
    def reject(p, name, args, rule):
        return dict(form=name, args=args.split("|"), page=str(p), expected=None, rule=rule)

    # Independent invalid vectors. Fields are separated by |, preserving omissions.
    for page, sym, fields, height in [
        (68, "2", "44|Y|N|Y", 1),
        (70, "3", "Y|44|N|Y", 2),
        (74, "4", "44|A|4", None),
        (83, "8", "44|Y|N", 1),
        (85, "9", "44|Y|N|Y", 1),
        (87, "A", "44|Y|N|N", 1),
        (94, "C", "44|N|Y|N|A", 1),
        (109, "E", "44|N|Y", 1),
        (114, "I", "44|N|Y", 1),
        (116, "J", "44|Y|N", 1),
        (118, "K", "N|44|Y|N|A|B", 2),
        (120, "L", "44|Y", 1),
        (122, "M", "D|44|Y|N|Y", 2),
        (126, "P", "Y|44|N|Y", None),
        (137, "S", "44|Y|N", 1),
    ]:
        yield reject(page, "^B" + sym, "Q|" + fields, "方向限 N/R/I/B")
        if height:
            args = ["N", *fields.split("|")]
            args[height] = "32001"
            yield reject(page, "^B" + sym, "|".join(args), "高度超出 32000 点")
    for line in """
74;^B4;N|0|A|4;行高倍数至少为 1
60;^A;0|Q|40|20;方向限 N/R/I/B
62;^A@;Q|40|20|E:FONT.TTF;方向限 N/R/I/B
94–95;^BC;N|44|Y|N|N|Q;模式限 N/U/A/D
118;^BK;N|N|44|Y|N|Z|B;起始符限 A–D
122;^BM;N|E|44|Y|N|Y;校验模式限 A–D
148;^BY;11|2.5|50;模块宽度上限 10
148;^BY;2|3.1|50;宽窄比上限 3.0
154;^CF;A|32001|40;高度上限 32000
162;^CN;2;限 0/1
163;^CO;Y|10000|1;缓存上限 9999
165;^CP;3;限 0/1/2
167;^CV;X;限 Y/N
168;^CW;?|R:VAR.TTF;字体代号限 A–Z 和 0–9
178;~DS;R:FONT.GRF|HEX|0001;对象须为 FNT
179;~DT;R:FONT.GRF|HEX|0001;对象须为 DAT
180;~DU;R:FONT.GRF|HEX|0001;对象须为 FNT
181–183;~DY <raster>;R:TEST.GRF|2|HEX|112233;三字节无法组成完整两字节行
181–183;~DY;E:TEST.BMP|J|HEX|0011;类型无 J
181–183;~DY <ar>;R:ANT.GRF|2|5|AA;展开长度无法组成完整两字节行
181–183;~DY <binary font>;E:FACE.TTE|G|1122;字体种类限 T/E
189;^FC;$|$|@;两个时钟指示符相同
190,193;^FD <hex>;ABC;十六进制字节不能只有半字节
191;^FE;^;当前格式前缀不可用
193;^FH;~;当前控制前缀不可用
193,239;^HV <binary>;10000|20|01|03|F;字段编号上限 9999
195;^FL;E:SERIF.TTF|E:MAIN.TTF|2;链接选项限 0/1
200;^FN;10000;字段编号上限 9999
201;^FO <align>;10|10|3;对齐方式限 0/1/2
202;^FP;X|12;路径限 H/V/R
205;^FT <align>;10|10|3;对齐方式限 0/1/2
208;^FW;N|3;对齐方式限 0/1/2
209;^FX;note^XZ;格式前缀会提前结束注释
213;^GD;32001|20|1|B|/;宽度上限 32000
214;^GE;4096|20|2|B;宽度上限 4095
215;^GF <binary>;0|0000;每行至少 1 字节
215;^GF <compressed>;2|5|00AA;展开长度无法组成完整两字节行
217;^GS;Q|40|20;方向限 N/R/I/B
220;^HF;R:TEST.GRF;格式文件扩展名须为 ZPL
221;^HG;R:TEST.ZPL;图形扩展名须为 GRF
226;~HQ;ZZ;查询表无 ZZ
240;^HW;E:*.GRF|z;格式限 c/d
242;^HY;R:TEST.ZPL;图形扩展名限 GRF/PNG
243;^HZ;Q;查询选项无 Q
245;^ID;U:TEST.GRF;设备代号无 U
247;^IL;R:TEST.ZPL;图形扩展名限 GRF/PNG
248;^IM;R:TEST.ZPL;图形扩展名限 GRF/PNG
249;^IS;R:TEST.GRF|X;打印开关限 Y/N
252;^JB;Z;设备限 A/B/E
257;~JF;X;限 Y/N
259–262;^JH;E|99|N|7|Y|E|4|N|500000|Y;每卷标签数下限 100
266–267;^JJ;2|3|x|f|e|d;第三参数限 p/l
269;^JM;C;限 A/B
275;^JS;Z;限 A/R/T
276;~JS;91;百分比上限 90
278;^JU;Z;保存与恢复选项无 Z
279;^JW;X;限 L/M/H
281;^JZ;X;限 Y/N
283;^KD;5;限 0–4
284;^KL;21;语言代号上限 20
285;^KN;ABCDEFGHIJKLMNOPQ|Lobby;名称最多 16 字符
287;^KP <level>;32|5;级别限 1–4
293;^LH;32001|1;横坐标上限 32000
294;^LL;32001|Y;长度上限 32000
295;^LR;X;限 Y/N
298–299;^MA;R|Y|151|5|C;更换打印头阈值上限 150 公里
298–299;^MA;C|Y|2001|5|M;清洁阈值上限 2000 米
300;^MC;X;限 Y/N
302;^MF;S|X;合盖动作限 F/C/L/N/S
303;^MI;X|CLEAN;选项限 R/C
304;^ML;0;长度不得低于两英寸
307;^MN;X;介质类型无 X
309;^MP;Q;保护选项无 Q
311;^MT;X;限 T/D
312;^MU;K;单位限 D/I/M 及其小写
312;^MU <dpi>;D|250|300;基准分辨率无 250
314;^MW;X;限 Y/N
315;^PA;0|1|2|0;第三开关限 0/1
319;^PM;X;限 Y/N
322;^PO;B;方向限 N/I
330;~RO;5;计数器无 5
332;^SC;110|9|O|2|X|A;数据位限 7/8
333;~SD;31;浓度上限 30
333;~SD <decimal>;30.1;浓度上限 30.0
334;^SE;R:TABLE.GRF;编码表扩展名须为 DAT
343;^SO;1|0|0|0|0|0|0;时钟限 2/3
346–347;^SQ;A|Z|Y;目标设备无 Z
349;^SS;101|100|004|0769|180|010|001|070|200;第一参数上限 100
354;^SZ;3;语言版本限 1/2
355;~TA;121;撕纸位偏移上限 120
356;^TB;Q|40|20;方向限 N/R/I/B
357;^TO;U:TEST.GRF|E:COPY.GRF;源设备无 U
361;^WD;U:TEST.ZPL;设备代号无 U
363;~WQ;ZZ;查询表无 ZZ
372;^XF;R:TEST.GRF;格式文件扩展名须为 ZPL
374;^XS;N|X;第二开关限 Y/N
379;^NB;X;限 C/S
380;^NC;3;限 1/2
386;^NP;X;限 P/M
390;^NT;256.0.2.1|office.example.org;IPv4 首字节大于 255
393;^WA;D|X;第二参数限 D/L/R
399;^WP;5|10000;密码最多四位
400;^WR;Y|N|Y|N|7;发射功率表无 7
426–429;^RF;R|Q|2|6|E;数据格式无 Q
427,429;^RF <write password>;AABBCCD|;密码须为八个十六进制字符
431–432;^RLB;4|-1;分区数不可为负
652;! CISDFCRC16;E:TEST|0|0|25623F52;文件名必须指定扩展名
652–653;! CISDFCRC16;R:TEST.NRD|0|0|25623F52;下载目标须为 E 盘，SDK 拒绝显式相反的盘符以免歧义
""".strip().splitlines():
        yield reject(*line.split(";"))
    for mode, page, tail in [
        ("04", 408, ""),
        ("05", 409, "|Demo1"),
        ("06", 409, "|Demo2|Key"),
        ("07", 409, "|Demo3"),
        ("08", 409, "|Demo4"),
        ("10", 410, ""),
        ("11", 410, "|Demo5"),
        ("12", 410, "|Demo6|Key"),
        ("13", 411, "|Demo7"),
        ("14", 411, "|Demo8"),
        ("15", 411, "|Demo9|DEMO|KeyCenter"),
    ]:
        yield reject(
            "406–" + str(page), "^WX " + mode, "Lab^XZ" + tail, "首字段包含格式前缀，无法作为单个参数原样传输"
        )
