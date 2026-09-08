## 0.2.0

* 支持 Pub Workspace 单一工作区模式，对齐 Flutter 3.47.2 / Dart 3.13.2 规范。
* 连接层全面适配强类型配置体系与 `KoiConnectionException` 异常模型。
* 打印队列收敛并唯一管理打印份数（Copies），修复标签单据份数相乘的缺陷。
* 完善 `KoiPrintJobQueue.clear()`，确保取消任务时正确通知并唤醒等待中的 Completer。
* 引入 `waitUntilIdle` 屏障与 `_bindingTail` 串行化，彻底解决打印任务执行途中热替换适配器的数据竞争。
* 升级 `KoiDeviceInfo` 持久化模型至 Schema Version 2，并提供对 0.1.x 旧版配置的向下兼容平滑迁移。
* 补充全面的多机绑定、并发重连与份数防重回归测试用例。

## 0.1.0

* 首次开源版本发布。
* 提供模板引擎（TemplateEngine）、连接管理与指令渲染统一业务门面。
* 支持小票机（Ticket）与标签机（Label）双机独立生命周期与状态管理。
