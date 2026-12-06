# Koi Printer 审计修复路线与验证状态

> 最新修复：CHG-01/02已完成本地修复，一轮794项测试通过。见[本轮报告](docs/remediation/0.3.0/change-review-fixes/REPORT.md)。后文保留历史阶段记录。

> 当前最新：发布复核12项已完成本地修复，一轮786项测试通过。见[修复报告](docs/remediation/0.3.0/release-fixes/REPORT.md)。下文保留各历史阶段记录。

当前本地工作版本为 **0.3.0**，环境为 Flutter 3.47.2 / Dart 3.13.2。工作范围是四模块审计的 33 项修复与本地验证，**未发布、未部署、未推送**。此前“0.2.0 发布就绪”“全部就绪”的说明已失效。

## 当前依据

- [完整代码审核报告](docs/reviews/2026-11-11/完整代码审核报告.md) 和 [33 项原始 findings](docs/reviews/2026-11-11/findings.json) 是历史基线，不将观察性探针通过当成修复证明。
- [修复进度](docs/remediation/0.3.0/PROGRESS.md) 记录实施状态和检查中发现的问题。
- [逐项闭环](docs/remediation/0.3.0/RESOLUTIONS.md) 与 [机器可读处置](docs/remediation/0.3.0/resolutions.json) 对应每个原始 ID。
- [API/数据迁移](docs/remediation/0.3.0/MIGRATION.md)、[协议能力表](docs/remediation/0.3.0/CAPABILITIES.md)、[硬件验收记录](docs/remediation/0.3.0/HARDWARE.md) 分别说明新行为、明确拒绝的能力和未验证设备。

## 验证状态

历史审计基线为 580 项测试通过，但覆盖率曾遗漏编辑器主体，原数字不能继续当作当前质量指标。当前以清理旧产物、逐包完整业务源码清单、每包 90% 门槛、源码哈希及退出码为准。

最终冻结源码（含首次使用路由与点号字段修复）已连续三轮通过四包与 SDK 示例检查，共 768 项测试；每包均超过 90% 门槛，详见 [本地验收报告](docs/remediation/0.3.0/RESULT.md)、[三轮退出码](docs/remediation/0.3.0/evidence/checks.json) 与 [源码哈希](docs/remediation/0.3.0/evidence/source-sha256.json)。这些是本地证据，不代表远端 GitHub CI 成功。

历史 [preflight 记录](docs/remediation/0.3.0/preflight/checks.json) 中 SDK 曾失败，资产核查前已验收的 765 项快照另存于 [accepted-765-before-assets](docs/remediation/0.3.0/accepted-765-before-assets/SNAPSHOT.md)。各次运行不拼接为最终通过。

覆盖率源码清单包括未执行的业务文件；三个原生桥接层文件以及声明/私有工具构造器例外在 [coverage_policy.json](tool/coverage_policy.json) 明确列出。编辑器主体没有排除，门槛没有降低。单包达到门槛仍需逐文件审查，完全未测的实际业务路径应补行为用例。

仓库包含 [GitHub Actions 配置](.github/workflows/ci.yml)。**本轮没有远端 GitHub CI 成功证据**；本地检查通过和 CI 配置存在都不等于 GitHub Actions 已全绿。

## 实施路线

| 阶段 | 实施范围 | 验收依据 |
|---|---|---|
| 0 | 覆盖率导入清单、LCOV 转换、陈旧产物拒绝与回归基线 | 门槛工具负向用例、干净目录报告 |
| 1 | 会话隔离、超时、取消、幂等释放、Manager 生命周期、SDK 状态查询 | 旧任务不串设备、Zone 零泄漏、阻塞写入与释放竞态 |
| 2 | 完整 copyWith、文档/Manifest v2、稳定 ID、递归模板作用域 | 非默认字段往返、旧模板读取、源路径与缺失字段诊断 |
| 3 | 原生协议字节、能力诊断、配置贯通、共享布局与预览 | 独立字节断言、纸宽/DPI/MTU/切刀约束 |
| 4 | 编辑器历史、Schema、本地模板库、局域网接收/回执 | 保存重载、拖动撤销、只读预览、ACK/取消/查询/去重 |
| 5 | 重复整轮质量检查、迁移文档和 33 项证据收口 | 同一源码快照全部 P1 回归通过、四包门槛与示例通过 |

阶段 0～5 的本地修复与证据收口已完成。所有 P1 通过回归，33 项均有明确处置。硬件、远端 CI 与实际分发仍按下列边界记录。

## 能力边界与后续工作

现有输出继续使用 ESC/POS、TSPL、CPCL 原生指令。未可靠实现的属性在发送前诊断失败，默认不静默省略或自动栅格化。预览对打印机内置字体、固件 QR 和机械进纸是近似。

“云同步”已更名并落实为本地模板库；局域网打样使用显式 WebSocket 地址和作业回执，不承诺免配 IP。接收端会话内去重，重启后旧作业可能为 unknown，不自动重新打印。

全部实体设备验收仍待执行，包括 ESC/POS 58/80mm、TSPL 间隙/黑标/连续纸、CPCL 203/300dpi，及 BLE、经典蓝牙、TCP。USB 适配、云模板中心和更广的厂商方言不属于本轮完成承诺，后续应按实际需求单独立项。

本地验收完成后仍不能据此宣称发布就绪。实际发布需要用户明确提出，届时再确认远端 CI、包发布检查、目标平台原生构建与设备验证结果；本轮不执行这些外部动作。

## 非发布分发核实

四包 dry-run 已执行但存在警告；按实际 Pub 文件清单复制到仓库外的路径消费者通过，真实 hosted 0.3.0 解析未通过。细节见 [分发验收](docs/remediation/0.3.0/distribution/REPORT.md)。没有更改账号或上传包。

## 字体与应用资源核查

Sarasa Mono SC 1.0.37 已与官方发布包逐字节核对，OFL 原文和归属进入 Pub/Web 产物，CupertinoIcons 缺失资源警告已消除。字体保持未裁剪；体积及首次无缓存传输估算见 [资源核查报告](docs/remediation/0.3.0/font-review/REPORT.md)。有限桌面视觉证据见首次使用报告；首帧延迟没有实测证据。

## 首次使用验收

已在本地浏览器走通模板加载、中文示例预览及非法 JSON 提示，并修复 Provider 路由与点号 Schema 的两处问题。仓库外 README smoke 6 项通过；最终源码重新完成三轮 768 项验收。Noto 缺字回退警告、窄窗口和硬件限制保持可见，见 [首次使用报告](docs/remediation/0.3.0/first-use/REPORT.md)。

## Noto 首次使用警告续查

已确认触发字符为切纸装饰中的 U+FE0F，改用已有 Material 图标。中文字体与原生打印字节不变，正式 Web 的首屏、预览、模板数据和刷新检查无回退警告。该小修另完成一轮 769 项质量检查；历史三轮 768 项基线保留，见 [Noto 报告](docs/remediation/0.3.0/noto-fallback/REPORT.md)。
