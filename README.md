# Learn Blood

通过 21 个循序渐进的实战项目系统掌握 Blood：从命令行与数据基础起步，逐步构建 HTTP 服务、SQLite 存储与并发下载，深入依赖注入、错误处理、所有权、闭包、迭代器与原生线程，再攻克任务池、I/O 并发、有界背压通道、共享互斥与超时取消，亲手拼装出一座本地图书订购服务，最后再用属性测试与有限状态模型检查给代码上双保险。

每一章都包含一份实战手册（`README.md`）和两个独立 Blood 包：**`starter/`**（带 `TODO(Step N)` 与分步测试的练习起点）和 **`solution/`**（完整参考答案）。第 11、14、15、17、18 章另附编译器报错实验 `./lab.sh`，第 11–19 章附跨语言对照 `./compare/run.sh`（Java / Rust，第 13 章另含 JS，第 16–19 章另含 Go）。

[快速上手](#快速上手) · [章节目录](#章节目录) · [联动演示](#联动演示) · [常用命令](#常用命令) · [进阶加练 ↗](ROADMAP.md)

---

## 快速上手

开始前请安装 [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25) 和 Clang 16+。若终端提示找不到 `blood`，请将安装目录（常见为 `~/.blood/bin` 或 `~/.local/blood`）加入 `PATH`。

1. **克隆仓库，先体验第 1 章成品（`solution/`）**

   第 1 章是猜 **1–16** 之间的整数。运行后可以试着输入越界的 `17`、非法字符 `abc`，再猜出正确答案；按 `Ctrl+D` 可随时退出。

   ```sh
   git clone https://github.com/uniquejava/learn-blood.git
   cd learn-blood/01-guess/solution
   blood --version
   blood run
   ```

2. **切到练习起点（`starter/`），确认初始状态**

   还没补全代码时，下面最后一条 `blood test --tag step1` 报红灯是**正常现象**：

   ```sh
   cd ../starter
   blood check
   blood test --list
   blood test --tag step1
   ```

3. **按手册分步完成并验收**

   打开[第 1 章实战手册](01-guess/README.md)，按 **Step 1 → Step 2 → Step 3** 补全 `starter/main.blood`：
   - Step 1、Step 2 用 `blood test --tag step1`、`blood test --tag step2` 验证直到变绿；
   - Step 3（`main` 主循环）用 `blood check` 和 `blood run` 亲自试玩验证。

   全部完成后，运行下面的验收命令，再与 `../solution/` 对照：

   ```sh
   blood test && blood check && blood lint main.blood && blood build
   ```

---

## 章节目录

### 第一阶段 · 命令行与数据基础（01–04）

> 本阶段无外部依赖，离线即可运行。

| 章 | 实战手册 | 代码 | 你会学到 |
|---|---|---|---|
| 01 | [猜数字](01-guess/README.md) | [starter](01-guess/starter/) · [solution](01-guess/solution/) | 函数、`if` 表达式、逐行读输入、`Option` 与 `??` 兜底 |
| 02 | [学生成绩](02-grades/README.md) | [starter](02-grades/starter/) · [solution](02-grades/solution/) | `struct`、`Vec`、`Map`，区分 0 分与缺考 |
| 03 | [读写 JSON 配置](03-config/README.md) | [starter](03-config/starter/) · [solution](03-config/solution/) | `@derive(std.Json)` 编解码、错误传播与 `MemFs` 内存文件测试 |
| 04 | [命令行待办清单](04-todo/README.md) | [starter](04-todo/starter/) · [solution](04-todo/solution/) | 同 `namespace` 多文件包、JSON 持久化、退出码与 `Env.Test` |

### 第二阶段 · 网络服务与数据库（05–08）

> 本阶段首次运行需联网拉取外部依赖，缓存后可凭各章里的 `package.lock` 离线复现。

| 章 | 实战手册 | 代码 | 你会学到 |
|---|---|---|---|
| 05 | [用 HTTP 读取一本书](05-client/README.md) | [starter](05-client/starter/) · [solution](05-client/solution/) | 发送 GET 请求、校验状态码，用 `Client.Stub` 模拟 200/404 |
| 06 | [提供图书 API](06-api/README.md) | [starter](06-api/starter/) · [solution](06-api/solution/) | `@derive(http.Api)` 路由契约、`layer` 实现与 Loopback 回环测试 |
| 07 | [用 SQLite 保存书名](07-sqlite/README.md) | [starter](07-sqlite/starter/) · [solution](07-sqlite/solution/) | `sql`、`@derive(sql.Row)` 自动行映射与 `sql.sqlite.Memory` 内存库 |
| 08 | [并发下载两本书](08-download/README.md) | [starter](08-download/starter/) · [solution](08-download/solution/) | `PoolTasks` + `Client.Reactor` 并发请求，部分失败不丢弃成功项 |

### 第三阶段 · Blood 核心机制（09–14）

> 本阶段无外部依赖；第 11、14 章附 `./lab.sh` 报错实验，第 11–14 章附 `./compare/run.sh` 跨语言对照（Java / Rust，第 13 章另含 JS）。

| 章 | 实战手册 | 代码 | 你会学到 |
|---|---|---|---|
| 09 | [给同一本书换运费](09-injection/README.md) | [starter](09-injection/starter/) · [solution](09-injection/solution/) | `service`、`layer`、`bundle` 与 `provide` 作用域依赖替换 |
| 10 | [给命令行端口设默认值](10-option-result/README.md) | [starter](10-option-result/starter/) · [solution](10-option-result/solution/) | 区分参数缺失（`Option`）与具体错误（`Result` / `fails` / `catch`） |
| 11 | [给学生改名与所有权](11-ownership/README.md) | [starter](11-ownership/starter/) · [solution](11-ownership/solution/) | 只读视图 `view`、显式 `mut` 借用、`.clone()` 与 `move` 零拷贝 |
| 12 | [用闭包统计成绩](12-closures/README.md) | [starter](12-closures/starter/) · [solution](12-closures/solution/) | 高阶函数、尾随闭包、变量捕获及 `map` / `any` 及早求值顺序 |
| 13 | [用迭代器查成绩](13-lazy/README.md) | [starter](13-lazy/starter/) · [solution](13-lazy/solution/) | 实现 `std.Iter` 按需推进游标，实测百万条数据的短路与耗时对比 |
| 14 | [多线程求和](14-threads/README.md) | [starter](14-threads/starter/) · [solution](14-threads/solution/) | `Thread.spawn`、`join` 线性句柄消费与线程创建被拒时的数据回退 |

### 第四阶段 · 进阶并发专题（15–19）

> 除第 16 章复用 `http` 锁文件外其余各章均无外部依赖；第 15、17、18 章附 `./lab.sh` 报错实验，第 15–19 章附 `./compare/run.sh` 跨语言对照（第 15 章 Java / Rust；第 16–19 章 Java / Go / Rust，第 16 章 Java 对照需 JDK 21+）。

| 章 | 实战手册 | 代码 | 你会学到 |
|---|---|---|---|
| 15 | [任务池与结构化并发](15-pool/README.md) | [starter](15-pool/starter/) · [solution](15-pool/solution/) | `PoolTasks`、`scope`/`fork`、`par_map` 与 `for_n_bounded`，实测 64 块任务调度成本 |
| 16 | [等待网络时谁占着线程](16-io-concurrency/README.md) | [starter](16-io-concurrency/starter/) · [solution](16-io-concurrency/solution/) | `http.Client.Reactor` 与 `Tasks` 并发拉取慢速本地服务，比较不同并行宽度下的耗时 |
| 17 | [Channel 与背压](17-channel/README.md) | [starter](17-channel/starter/) · [solution](17-channel/solution/) | 有界 `Channel`、`Sink` 引用计数自动收口、背压限流与 `errdefer` 防死锁 |
| 18 | [共享状态与互斥](18-mutex/README.md) | [starter](18-mutex/starter/) · [solution](18-mutex/solution/) | `Shared<Mutex<T>>` 临界区保护、失败自动解锁与零锁 Channel 独占账本 Actor |
| 19 | [超时、取消与竞争](19-timeout/README.md) | [starter](19-timeout/starter/) · [solution](19-timeout/solution/) | `Tasks.Deterministic` 确定性 `race`、`race_ok`、`with_timeout` 与零残留清理 |

### 第五阶段 · 终极综合实战与验证（20–21）

> 第 20 章复用 `http` 与 `bsqlite` 锁文件，串联前 19 章核心能力；第 21 章通过 `test_deps` 引入 `verify`，补齐 Blood 最具特色的属性测试与模型检查。

| 章 | 实战手册 | 代码 | 你会学到 |
|---|---|---|---|
| 20 | [本地图书订购服务](20-bookstore/README.md) | [starter](20-bookstore/starter/) · [solution](20-bookstore/solution/) | 中文目录导入、SQLite 事务回滚、DI 运费/通知、并发抢购不超卖与 REST API |
| 21 | [属性测试与模型检查](21-verify/README.md) | [starter](21-verify/starter/) · [solution](21-verify/solution/) | `std.Tape` 随机属性测试、自动收缩与 `--replay`、`pkg/verify` 状态机穷举证明 |

---

## 联动演示

学完第二阶段后，可以把[第 05 章](05-client/README.md)（HTTP 客户端）、[第 06 章](06-api/README.md)（图书 API）和[第 08 章](08-download/README.md)（并发下载）连在一起跑一遍：客户端加上 `live` 参数就会请求本地图书 API，下载器也会从同一服务并发拉取两本书。

开两个终端，并确保**两个终端都位于仓库根目录**（如果还停留在 `01-guess/starter/`，先执行 `cd ../..`；把下面命令中的 `solution` 换成做完的 `starter` 同样有效）：

```sh
# 终端 A：启动图书 API
cd 06-api/solution
blood run
```

```sh
# 终端 B：单本查询 + 并发下载两本书
(cd 05-client/solution && blood run -- live)
(cd 08-download/solution && blood run && cat book-1.json && echo && cat book-2.json && echo)
```

终端 B 会依次输出 `#1 Blood`、`saved 2/2` 和两本书的 JSON（下载生成的 `book-1.json`、`book-2.json` 已被 `.gitignore` 忽略）。试完在终端 A 按 `Ctrl+C` 停止服务即可；若 `18766` 端口被占用，同步修改这三章代码里的 `18766`（`08-download` 仅在 `solution/main.blood` 中预置了该端口，`starter` 需自行填写）。

通关全书后，也可以直接进入[第 20 章](20-bookstore/README.md)运行 `blood run` 体验完整的本地图书订购验收流程，或用 `blood run -- serve` 起一个监听 `127.0.0.1:18768` 的持久化书店服务。

---

## 常用命令

| 想做什么 | 执行目录 | 命令 |
|---|---|---|
| 查看本章测试标签 | `NN-*/starter/` | `blood test --list` |
| 按步骤验证练习 | `NN-*/starter/` | `blood test --tag <标签>`（如 `step1`、`step2`，以 `--list` 输出为准） |
| 全章门禁验收 | `NN-*/starter/` 或 `solution/` | `blood test && blood check && blood lint *.blood && blood build`（与 [`verify.sh`](verify.sh) 保持一致时可跳过 `package.blood`） |
| 一键校验全仓 21 章 | 仓库根目录 | [`./verify.sh`](verify.sh)（加 `VERIFY_COMPARE=1` 会连带跑跨语言对照，需下述工具链） |
| 观察所有权 / 线性类型报错 | `11`、`14`、`15`、`17`、`18` 章目录 | `./lab.sh` |
| 与其他语言对照运行 | `11`–`19` 章目录 | `./compare/run.sh`（或加 `starter`；需 JDK 17+、Rust 2021，第 13 章另需 Node.js，第 16 章需 JDK 21+，第 16–19 章另需 Go） |
| 查阅内置离线指南 | 任意目录 | `blood guide list` |
| 查阅标准库签名与文档 | 任意章节的 `starter/` 或 `solution/` | `blood map --sig 'std.json.*'`、`blood show --docs std.json.decode` |

---

## 下一步

通关全部 21 章后，可以前往 **[进阶路线与跨章加练 →](ROADMAP.md)** 查看全套课程回顾、3 道跨章综合加练题，以及进一步探索 Blood UI、CLI 派生、FFI 与性能分析的离线指南入口。
