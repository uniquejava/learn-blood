# Learn Blood

通过 14 个循序渐进的 Workshop 实战项目来学 Blood：从终端猜数字起步，一路写出 JSON 配置、REST API、SQLite 存储，再到所有权、闭包、迭代器与多线程并行计算。

每一章都拆成两个独立 Blood 包——**`starter/`（练习起点，带 `TODO(Step N)` 与分步测试）** 和 **`solution/`（完整参考答案）**；如果你平时写 Java 或 Rust，重点章节也备好了直接可跑的跨语言对照。

[快速上手](#快速上手) · [已有章节](#已有章节) · [把三章串起来](#把三章串起来) · [常用命令与工具](#常用命令与工具) · [后续路线图](ROADMAP.md)

---

## 快速上手

提前安装 [Blood 0.0.23](https://github.com/anomalyco/blood/releases/tag/v0.0.23) 和 Clang 16+。按下面两步走就能进入状态：

1. **先玩一把成品（`solution/`）**：
   ```sh
   git clone https://github.com/uniquejava/learn-blood.git
   cd learn-blood/01-guess/solution
   blood --version
   blood run
   ```
   试着输入越界的 `17`、非法字符 `abc`，再猜出正确答案（按 `Ctrl+D` 可随时退出）。

2. **再进 `starter/` 从红变绿**：
   ```sh
   cd ../starter
   blood check
   blood test --list
   blood test --tag step1
   ```
   还没填代码时，跑 `blood test --tag step1` 看到红灯是**正常现象**。打开[第 1 章实战手册](01-guess/README.md)，按 **Step 1 → Step 2 → Step 3** 补全 `starter/main.blood`，每一步跑一次 `blood test --tag stepN` 直到变绿；全部完成后用 `blood test && blood check && blood lint main.blood && blood build` 验收，并可与 `../solution/` 对照。

---

## 已有章节

### 第一阶段 · 命令行与数据基础（01–04）

| 章 | 实战手册 | 练习起点 | 你会学到 |
|---|---|---|---|
| 01 | [猜数字](01-guess/) | [starter](01-guess/starter/) | 函数、`if` 表达式、逐行读输入、`Option` 与 `??` 兜底 |
| 02 | [学生成绩](02-grades/) | [starter](02-grades/starter/) | `struct`、`Vec`、`Map`，以及区分“考了 0 分”和“缺考” |
| 03 | [读写 JSON 配置](03-config/) | [starter](03-config/starter/) | `@derive(std.Json)` 编解码、错误传播与 `MemFs` 内存文件测试 |
| 04 | [命令行待办清单](04-todo/) | [starter](04-todo/starter/) | 同 `namespace` 多文件包、JSON 持久化、退出码与 `Env.Test` |

### 第二阶段 · 网络服务与数据库（05–08）

> 第 05–08 章首次运行需联网拉取外部依赖，缓存后即可凭各章里的 `package.lock` 离线复现。

| 章 | 实战手册 | 练习起点 | 你会学到 |
|---|---|---|---|
| 05 | [HTTP 客户端](05-client/) | [starter](05-client/starter/) | 发送 GET 请求、校验 HTTP 状态码、用 `Client.Stub` 模拟 200/404 |
| 06 | [图书 API](06-api/) | [starter](06-api/starter/) | `@derive(http.Api)` 路由契约、`layer` 实现与 Loopback 回环测试 |
| 07 | [SQLite 增删改查](07-sqlite/) | [starter](07-sqlite/starter/) | `bsqlite` 参数绑定防注入、`defer` 自动关闭连接 |
| 08 | [并发下载](08-download/) | [starter](08-download/starter/) | `PoolTasks` + `Client.Reactor` 并发请求，做到部分失败不丢弃成功项 |

### 第三阶段 · Blood 核心机制（09–14）

> 第 11、14 章附带 `./lab.sh` 编译器报错实验；第 11–14 章附带 `./compare/run.sh` 跨语言对比脚本。

| 章 | 实战手册 | 练习起点 | 你会学到 |
|---|---|---|---|
| 09 | [书店运费与依赖注入](09-injection/) | [starter](09-injection/starter/) | `service`、`layer`、`bundle` 与 `provide` 作用域依赖替换 |
| 10 | [Option、Result 和默认端口](10-option-result/) | [starter](10-option-result/starter/) | 区分“参数缺失（`Option`）”与“具体错误（`Result` / `fails` / `catch`）” |
| 11 | [改名与所有权](11-ownership/) | [starter](11-ownership/starter/) | 只读视图 `view`、显式 `mut` 借用、`.clone()` 与 `move` 零拷贝 |
| 12 | [闭包与成绩报告](12-closures/) | [starter](12-closures/starter/) | 高阶函数、尾随闭包、变量捕获及 `map` / `any` 及早求值顺序 |
| 13 | [用迭代器查成绩](13-lazy/) | [starter](13-lazy/starter/) | 实现 `std.Iter` 按需推进游标，实测百万条数据的短路与耗时对比 |
| 14 | [多线程求和](14-threads/) | [starter](14-threads/starter/) | `Thread.spawn`、`join` 线性句柄消费与线程创建被拒时的数据回退 |

---

## 把三章串起来

[第 5 章](05-client/)加上 `live` 参数就会请求[第 6 章](06-api/)启动的本地书架，[第 8 章](08-download/)的下载器也从同一书架并发拉取两本书。开两个终端即可体验完整联动（把命令里的 `solution` 换成你做完的 `starter` 同样有效）：

```sh
# 终端 A：启动图书服务端
cd 06-api/solution
blood run
```

```sh
# 终端 B：客户端单本查询 + 并发下载两本
(cd 05-client/solution && blood run -- live)
(cd 08-download/solution && blood run && cat book-1.json book-2.json)
```

终端 B 会依次输出 `#1 Blood`、`saved 2/2` 和两本书的 JSON。试完在终端 A 按 `Ctrl+C` 停止服务即可（若 `18766` 端口被占用，同步修改三章里的端口号）。

---

## 常用命令与工具

| 想做什么 | 执行什么命令 |
|---|---|
| 按步骤验证自己的练习 | 在 `NN-*/starter/` 下跑 `blood test --tag step1`、`step2`… |
| 全章门禁验收 | `blood test && blood check && blood lint *.blood && blood build` |
| 一键校验全仓 14 章 | 根目录运行 [`./verify.sh`](verify.sh)（加上 `VERIFY_COMPARE=1` 会连带跑跨语言对照） |
| 看懂所有权/线性类型报错 | 在 `11-ownership/` 或 `14-threads/` 运行 `./lab.sh` |
| 与 Java / Rust / JS 对照输出 | 在 `11`～`14` 章运行 `./compare/run.sh`（或 `./compare/run.sh starter`；需 JDK 17+ / Rust 2021，13 章另需 Node.js） |
| 查阅内置指南与标准库 | `blood guide list`、`blood map --sig 'std.json.*'`、`blood show --docs std.json.decode` |
