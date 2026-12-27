# Learn Blood 课程回顾与进阶加练

[返回章节目录](README.md#章节目录) · [已完结专题](#已完结的进阶并发与终极实战) · [跨章加练](#给已通关-21-章的加练挑战) · [深入 Blood 生态](#继续深入-blood-生态)

> 全套 21 章（第 01–14 章基础与核心机制、第 15–19 章进阶并发专题、第 20 章终极综合实战、第 21 章属性测试与模型检查）均已完成并可一键验收。完整目录与上手指南见 [README.md](README.md#章节目录)。

---

## 已完结的进阶并发与终极实战

原先规划的进阶并发五部曲与终极综合实战均已落地，全部包含 `starter/`、`solution/` 与自动化验证：

| 章节 | 解决的核心问题 | 配套对照 / 实验 |
|---|---|---|
| [15 · 任务池与结构化并发](15-pool/README.md) | 64 块百万成绩对比串行、原生线程与 `PoolTasks` 调度成本 | `./lab.sh` · Java `ForkJoinPool` / Rust |
| [16 · 等待网络时谁占着线程](16-io-concurrency/README.md) | 16 路慢速本地 HTTP 请求，比较 `Reactor` 与 `Tasks` 在不同并行宽度下的耗时 | Java 21 虚拟线程 / Go goroutine / Rust |
| [17 · Channel 与背压](17-channel/README.md) | 三段下载流水线，用有界 Channel 锁住峰值并防止报错死锁 | `./lab.sh` · Java `BlockingQueue` / Go / Rust `mpsc` |
| [18 · 共享状态与互斥](18-mutex/README.md) | 100 元账户并发转出两笔 80 元，对比 `Shared<Mutex<T>>` 与 Channel Actor | `./lab.sh` · Java `synchronized` / Go / Rust `Arc<Mutex<T>>` |
| [19 · 超时、取消与竞争](19-timeout/README.md) | 双镜像 `Tasks.Deterministic` 确定性 `race` / `race_ok` 竞速与 `with_timeout` 零残留清理 | Java `Future` / Go `context` / Rust |
| [20 · 本地图书订购服务](20-bookstore/README.md) | 串联中文目录导入、SQLite 事务回滚、DI 运费/通知、并发防超卖与 REST API | 全链路 8 条集成与并发测试 + 本地持久化服务 |
| [21 · 属性测试与模型检查](21-verify/README.md) | `std.Tape` 分页属性测试自动收缩（535 → 1）+ `pkg/verify` 库存状态机穷举证明 | VM `--replay` 复现 + 4 个状态、6 条合法转移和 2 个非法动作 |

---

## 给已通关 21 章的加练挑战

学完全部 21 章之后，可以挑下面三道跨章综合题继续打磨工程手感：

1. **增强版待办（结合 04 + 10）**：给 [第 04 章](04-todo/solution/) 加上 `search 关键字` 和 `undo 编号`——要求用 `Option`/`Result` 清晰区分“没传关键字”和“没搜到匹配项”，并且查询命令绝不改写 `tasks.json`。
2. **持久化的书店服务端（结合 06 + 07 + 08）**：把 [第 06 章](06-api/solution/) 的内存书单换成 [第 07 章](07-sqlite/solution/) 的 SQLite 数据库，再用 [第 08 章](08-download/solution/) 的下载器并发请求一本存在和一本不存在的书，确认成功的照常落盘。
3. **带规则注入的惰性报告（结合 09 + 12 + 13）**：给 [第 13 章](13-lazy/solution/) 接入类似 [第 09 章](09-injection/solution/) 的及格线 `service`，不复制整份成绩单，并用测试证明“只找第一位达标学生”时会提前停下来。

---

## 继续深入 Blood 生态

如果你想探索更多 Blood 原生能力，Blood 自带的离线指南已经覆盖得很细致，随时可以在终端运行：

- `blood guide ui`：构建跨平台原生桌面界面与 TUI 应用（仓库未纳入 GUI 示例，避免给 `verify.sh` 增加 GPU / 系统库依赖）；
- `blood show --docs cli.Command`：使用 `@derive(cli.Command)` 与 `@derive(cli.Value)` 自动生成子命令与参数解析；
- `blood guide ffi`：通过 `@ptr` 与 C 语言库零开销互操作；
- `blood guide perf`：分配追踪、热点剖析与 `@budget(max_heap_allocs: 0)` 零分配约束；
- `blood guide packages`：查看官方内置包生态（HTTP、TLS、gRPC、SQLite、Postgres、Parquet、Regex、PDF 等）。
