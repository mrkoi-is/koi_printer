# Koi Printer 生态系统 — 项目审计与路线图

> **当前版本:** 0.2.0
> **基线环境:** Flutter 3.47.2 / Dart 3.13.2 (Pub Workspace)
> **项目状态:** 架构升级与 0.2.0 发布已就绪，准备推进 pub.dev 开源发布

---

## 1. 当前项目状态总览

### 1.1 核心质量指标

| 子包 | 单元测试数 | 测试覆盖率 | 静态分析 (Lint) | CI 状态 |
| :--- | :---: | :---: | :---: | :---: |
| `koi_printer_command` | 170+ | **>99%** ✅ | 0 错误 ✅ | 通过 ✅ |
| `koi_printer_connection` | 70+ | **>91%** ✅ | 0 错误 ✅ | 通过 ✅ |
| `koi_printer` | 190+ | **>93%** ✅ | 0 错误 ✅ | 通过 ✅ |
| `koi_printer_editor` | 75+ | **>90%** ✅ | 0 错误 ✅ | 通过 ✅ |
| **总计** | **500+** | **>90%** | **0** | **全部就绪** |

---

### 1.2 基础设施与工程化

| 基础设施项 | 状态说明 |
| :--- | :--- |
| **GitHub Actions CI** | ✅ 全包 Pub Workspace 统一依赖安装，包含自动化格式校验、静态分析、测试执行与 90% 覆盖率门槛校验。 |
| **Git Pre-commit Hook** | ✅ 配置于 `.githooks/`，提交前自动执行 `dart format` 与 `flutter analyze` 质量检查。 |
| **版本管理与依赖** | ✅ 统一锁定于单一根目录 `pubspec.lock`，彻底消除各子包分散锁定与路径覆盖冲突。 |
| **跨平台与单测 Fake 驱动** | ✅ 传输层抽离 Transport Port，单测摆脱第三方平台插件 Mock 依赖，实现全内存环境确定性测试。 |
| **文档与示例** | ✅ 全套包级 README、CHANGELOG 及完整业务级示例 App 全面完成中文化与补全。 |

---

### 1.3 核心能力矩阵

```mermaid
graph TB
    subgraph "已交付核心能力 (0.2.0)"
        CMD["koi_printer_command<br/>• ESC/POS + TSPL + CPCL 指令渲染<br/>• 高级 Floyd-Steinberg 图像二值化<br/>• 声明式文档模型与 JSON 序列化"]
        CONN["koi_printer_connection<br/>• universal_ble + flutter_classic_bluetooth<br/>• TCP/IP 局域网网络打印<br/>• 结构化 KoiConnectionException 异常体系<br/>• 代际重连与单输入流响应协调器"]
        PRINTER["koi_printer<br/>• 小票/标签双通道独立管理<br/>• PrintJobQueue 份数收敛 & waitUntilIdle 屏障<br/>• 模板编译引擎 (ForEach 循环展开)<br/>• Schema-v2 持久化 & 设备能力库"]
        EDITOR["koi_printer_editor<br/>• 所见即所得三栏工作台 (组件/画布/检查器)<br/>• 23 种属性检查器与数据源绑定<br/>• 撤销/重做命令栈 & 模板大厅<br/>• WebSocket 局域网远程真机打样"]
    end
    
    PRINTER --> CMD
    PRINTER --> CONN
    EDITOR --> CMD
    EDITOR --> PRINTER
    
    style CMD fill:#4ecdc4,stroke:#333,stroke-width:1px
    style CONN fill:#ff9f43,stroke:#333,stroke-width:1px
    style PRINTER fill:#45b7d1,stroke:#333,stroke-width:1px
    style EDITOR fill:#a29bfe,stroke:#333,stroke-width:1px
```

---

## 2. 功能特性清单与完成度

| 模块 | 功能特性 | 小票模式 | 标签模式 | 状态 |
| :--- | :--- | :---: | :---: | :---: |
| **模板与渲染** | 文本、多列文本、分割线、二维码、条码、图片 | ✅ | ✅ | 已完成 |
| | 切刀模式控制 (全切/半切/不切) | ✅ | — | 已完成 |
| | 标签绝对坐标、边框矩形、直线、反显块 | — | ✅ | 已完成 |
| | 图像二值化 (灰度阈值 / 误差扩散抖动) | ✅ | ✅ | 已完成 |
| | 模板 ForEach 循环动态展开 | ✅ | ✅ | 已完成 |
| **连接与通信** | 低功耗蓝牙 (BLE) 自动 MTU 协商与分片发送 | ✅ | ✅ | 已完成 |
| | 经典蓝牙 SPP (Android) 与 MFi (iOS) | ✅ | ✅ | 已完成 |
| | TCP 局域网网络打印与自动重连 | ✅ | ✅ | 已完成 |
| | 物理扫码枪键盘高速事件全局拦截 | ✅ | ✅ | 已完成 |
| | 半双工硬件状态查询 (纸尽/开盖/就绪) | ✅ | ✅ | 已完成 |
| **调度与管理** | 小票/标签独立双队列调度 | ✅ | ✅ | 已完成 |
| | 打印份数 (Copies) 单点收敛与防重 | ✅ | ✅ | 已完成 |
| | 适配器热替换 `waitUntilIdle` 屏障与并发串行化 | ✅ | ✅ | 已完成 |
| | 持久化绑定存储 (Schema v2，兼容 0.1.x) | ✅ | ✅ | 已完成 |
| **可视化编辑器** | 三栏工作台 (组件面板 / 画布 / 属性面板) | ✅ | ✅ | 已完成 |
| | 23 种专有属性检查器 (Inspector) | ✅ | ✅ | 已完成 |
| | 数据字段双花括号绑定 (`DataBindingField`) | ✅ | ✅ | 已完成 |
| | 设计态与真实数据注入双模式预览 | ✅ | ✅ | 已完成 |
| | 撤销 / 重做命令历史栈 (`Undo / Redo`) | ✅ | ✅ | 已完成 |
| | 模板大厅 (预设模板加载、另存为、JSON 导入导出) | ✅ | ✅ | 已完成 |
| | WebSocket 局域网免配 IP 远程真机打样 | ✅ | ✅ | 已完成 |

---

## 3. 后续规划与发布路线

### 阶段一：0.2.0 开源发布准备（当前阶段）
- [x] 完成 Pub Workspace 统一依赖收敛与 CI 自动化配置
- [x] 完成底层传输层解耦与 Fake Transport 单元测试构建
- [x] 完成统一异常模型与并发代际重连防护
- [x] 完成打印份数去重与适配器并发安全屏障
- [x] 全生态文档与 CHANGELOG 全面补全及中文化
- [ ] 发布 0.2.0 版本到 pub.dev

### 阶段二：工业级硬件扩展（0.3.0 规划）
- [ ] **USB 传输适配器**：实现基于原生 USB OTG / USB Host 的免驱直连打印。
- [ ] **多状态主动心跳轮询**：增强半双工状态查询在持续监控模式下的容错与残余数据清洗机制。
- [ ] **CPCL 复杂面单排版增强**：进一步丰富 CPCL 多字体与图形矢量指令。

### 阶段三：云端与生态协作（0.4.0 规划）
- [ ] **Koi Cloud 模板中心**：提供标准的云端 REST API 与客户端缓存策略，实现免发版 OTA 动态更新排版。
- [ ] **Web 端离线编辑器**：提供纯 WebAssembly / Flutter Web 构建的独立运行设计器。

---

## 4. 交付与验收标准

1. ✅ 4 个子包单测覆盖率均 ≥ 90%，GitHub Actions CI 全绿；
2. ✅ 编辑器支持小票与标签双模式、数据绑定下拉、双模式预览与撤销重做；
3. ✅ 模板大厅支持预设加载、JSON 导入与导出；
4. ✅ 修复份数重复放大缺陷，经严格回归测试验证；
5. ✅ 全套文档、CHANGELOG 与示例工程清晰完整，采用标准中文呈现；
6. 🔲 完成 pub.dev 官方平台发布。
