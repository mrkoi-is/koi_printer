# 贡献者入门

当前工作版本为 **0.3.0，尚未发布**。本指南说明仓库已有的开发、复现与验证方式；功能状态和剩余限制见 [ROADMAP](ROADMAP.md)。

## 准备工作区

使用 Flutter **3.50.1**、随附的 Dart **3.14.0**、Git 和 Python 3。[.fvmrc](.fvmrc) 固定 Flutter 版本，依赖版本以根目录锁文件为准。

从仓库根目录执行：

```bash
flutter --version
dart --version
python3 --version
flutter pub get --enforce-lockfile
```

已有 FVM 的环境可将 Flutter 命令替换为 `fvm flutter ...`。四包通过 [根 pubspec.yaml](pubspec.yaml) 组成 Pub Workspace，共用 [根锁文件](pubspec.lock)；依赖解析在根目录完成。

0.3.0 目前不能直接作为 hosted 依赖安装。仓库内使用 workspace 解析；本仓库的四包消费模拟使用版本一致的本地路径与覆盖配置。本地路径成功不代表 pub.dev 已有该版本。

无需打印机的编辑器入口：

```bash
cd koi_printer_editor
flutter build web --no-pub --target example/lib/main.dart
python3 -m http.server 8080 --bind 127.0.0.1 --directory build/web
```

在本地浏览器打开 `http://127.0.0.1:8080`。模板加载、Mock Data、中文预览和可见错误提示的实际步骤见 [编辑器快速开始](koi_printer_editor/README.md)。桌面三栏布局的已测视口为 1440×1000，窄窗口适配尚未验收。

## 找到对应模块与公开入口

| 模块 | 公开导出入口 | 改动通常涉及 |
|---|---|---|
| command | [koi_printer_command.dart](koi_printer_command/lib/koi_printer_command.dart) | 文档、元素、复制/序列化、布局、协议编码与诊断 |
| connection | [koi_printer_connection.dart](koi_printer_connection/lib/koi_printer_connection.dart) | 会话、适配器、扫描、超时和关闭 |
| SDK | [koi_printer.dart](koi_printer/lib/koi_printer.dart) | 模板展开、配置、统一作业队列、预览、状态与远程协议 |
| editor | [koi_printer_editor.dart](koi_printer_editor/lib/koi_printer_editor.dart) | 完整 Manifest 状态、编辑历史、本地模板库与界面 |

业务集成示例使用上述 `package:...` 入口。内部实现的位置以导出文件为线索，不把某个 `lib/src` 路径的存在视为独立公开契约。具体 API、旧数据读取和破坏性调整见 [MIGRATION.md](docs/remediation/0.3.0/MIGRATION.md)。

当前打印链为“模板 → 数据展开 → 配置 → 校验与布局 → 编码 → 会话队列 → 传输结果”。Service 和 Manager 使用 `submit(KoiPrintRequest(...))`；command 渲染返回含诊断的 `KoiRenderResult`。`transferred` 只说明底层写入完成，不证明实体出纸。支持范围以 [协议能力表](docs/remediation/0.3.0/CAPABILITIES.md) 为准，预览仍有内置字体与固件差异。

## 缩小复现，再验证修改

复现材料可以包含工具链版本、最小文档或 Manifest、合成数据、协议/型号配置，以及预期和实际结果。连接问题可用注入的假适配器、阻塞写入或回环服务复现；协议问题保留原始字节和独立预期数据；界面问题保留触发步骤与实际可见结果。

下面每条命令在对应目录执行，均使用已有测试入口：

| 运行目录 | 最小回归命令 | 参考用例 |
|---|---|---|
| `koi_printer_command` | `dart test test/protocol_contract_test.dart --reporter=expanded` | [独立协议字节断言](koi_printer_command/test/protocol_contract_test.dart) |
| `koi_printer_connection` | `flutter test --no-pub test/router_error_regression_test.dart --reporter=expanded` | [异步异常、超时和会话](koi_printer_connection/test/router_error_regression_test.dart) |
| `koi_printer` | `flutter test --no-pub test/print_request_contract_test.dart --reporter=expanded` | [作业预检与结果](koi_printer/test/print_request_contract_test.dart) |
| `koi_printer_editor` | `flutter test --no-pub test/first_use_provider_scope_test.dart --reporter=expanded` | [真实路由结构下的编辑器回归](koi_printer_editor/test/first_use_provider_scope_test.dart) |

回归用例表达修复后应成立的行为。旧审计的观察性探针通过只表示复现了缺陷，不能作为修复证明。变更说明中列出复现条件、最终行为、实际运行的命令和退出码，并区分未执行的设备或平台。

## 完整质量检查与覆盖率

以下命令重新从仓库根目录执行。使用新的输出目录保留本次证据，避免覆盖已有审计验收：

```bash
python3 tool/run_quality.py --repeat 1 --output build/quality/my-change
```

需要检查重复运行稳定性时：

```bash
python3 tool/run_quality.py --repeat 3 --output build/quality/my-change-stability
```

四协议变更还要检查 [手册清单和独立样本](docs/reviews/protocol-conformance/README.md)。质量入口会比较手册行、表单 ID、SGD 快照和样本摘要，并将输入、实测值与每个测试文件的执行情况写入结果目录。表单变更应列出理由和相对于历史基线的增减。更新预期须先核对厂商资料，再独立复核，保留原失败样本。严禁从生产输出生成正确答案。

[run_quality.py](tool/run_quality.py) 执行锁定依赖解析、覆盖率库存与 README 示例生成、格式检查、静态分析、覆盖率门槛工具测试、四包测试及 SDK example 测试。它保存命令、退出码、LCOV、统计和源码哈希；运行期间源码变化会使整轮证据失效。CI 当前步骤见 [ci.yml](.github/workflows/ci.yml)，本地通过不能替代远端 CI 的实际结果。

### 跨平台稳定性复验

[复跑清单](docs/reviews/2026-12-12-stability/reproduce.md)涵盖浏览器、Android 与 iOS 模拟器、进程中断、TCP 回环、压力测试和独立的 SQLite 对照测试。全量质量脚本会构建 Web 应用，浏览器和模拟器中的实际运行需要单独执行。每次保留新的结果目录，按版本摘要关联各项记录。

### 单包覆盖率

单包覆盖率需要先清理旧产物并记录源码清单。command 使用 Dart 测试，显式转换 VM 原始数据为 LCOV：

```bash
cd koi_printer_command
python3 ../tool/coverage_start.py .
dart test --coverage=coverage/raw --branch-coverage --concurrency=1
dart run coverage:format_coverage --lcov --in=coverage/raw --out=coverage/lcov.info --packages=../.dart_tool/package_config.json --report-on=lib
python3 ../tool/check_coverage.py . --require-branches
```

Flutter 包可用下面的 editor 示例；此段也从仓库根目录开始：

```bash
cd koi_printer_editor
python3 ../tool/coverage_start.py .
flutter test --no-pub --coverage --concurrency=1
python3 ../tool/check_coverage.py .
```

`coverage_start.py` 会重建该包的 `coverage/` 目录。单包手动运行前，库存导入文件可在根目录通过 `python3 tool/generate_coverage_loaders.py` 更新；修改 README Dart 示例后，通过 `python3 tool/generate_readme_compile_test.py` 同步可编译样例。这两步也由完整质量入口执行。

每包的行覆盖率门槛为 **90%**，根据 LCOV 的 `DA` 行计算。源码清单覆盖 `lib/**/*.dart`，库存导入让未被业务用例触达的文件也进入覆盖率采集。缺报告、陈旧清单、旧 LCOV、零分母、遗漏可执行源码或未经允许的 `coverage:ignore` 会失败。command 还根据 LCOV 的 `BRDA` 记录报告分支覆盖率和各文件的未覆盖行号，缺少分支记录时全量检查会失败。

当前例外只按 [coverage_policy.json](tool/coverage_policy.json) 解释：

- 三个原生桥接文件：BLE transport、经典蓝牙 transport、BLE scanner provider，原因逐条写在 policy 中。
- 声明类库和两个私有静态工具构造器按清单及校验器规则处理；纯导出/无可执行内容的文件不产生可执行行。
- TCP 默认桥接已纳入覆盖率；编辑器主体没有排除。传入较低的 `--minimum` 也不会把门槛降到 90% 以下。

规则实现见 [check_coverage.py](tool/check_coverage.py)，正向及失败场景用例见 [test_coverage_gate.py](tool/test_coverage_gate.py)。

## 硬件、字体和分发边界

Fake 适配器、TCP/WebSocket 回环和 Web 构建可以验证软件行为；出纸、中文效果、扫码、毫米尺寸、BLE/经典蓝牙及不同固件仍需设备记录。[HARDWARE.md](docs/remediation/0.3.0/HARDWARE.md) 列出设备矩阵和记录项，未测项保留“待真机验证”。

SDK 与编辑器共用 SDK 资产中的 Sarasa Mono SC 字体。原始文本、归属和来源见 [OFL.txt](koi_printer/assets/fonts/OFL.txt)、[字体说明](koi_printer/assets/fonts/README.md) 与 [PROVENANCE.json](koi_printer/assets/fonts/PROVENANCE.json)。可通过 [资源检查工具](tool/check_bundled_assets.py) 核对实际 Pub/Web 声明和体积。

非发布分发检查已有入口：

```bash
python3 tool/check_distribution.py
```

该脚本使用 `publish --dry-run`，并复制 Pub 实际列出的文件到仓库外运行路径消费者。它会重写审计分发目录的日志和清单，运行前保留需要对照的旧证据。外层 exit 0 只表示本地路径 smoke 通过；每包 warning/hint、dry-run exit 65 和真实 hosted 求解失败仍以子检查日志为准。

仅改文档时，核对链接、命令参数、Dart 示例和 Pub 文件范围即可据实说明验证范围；进入包内的文档变化会影响 payload，需要刷新相应清单/哈希。已有业务测试记录保留其原始源码与时间上下文，不因文档修订改写成一次新的业务验收。
