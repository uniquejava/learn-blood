# Learn Blood · 给 Java 开发者的 Blood 实验课

从一个可以猜的数字开始，动手做 HTTP 并发下载，再用书店结算和端口配置对照 Java 与 Blood 的依赖注入和错误处理。每章都是独立的 Blood 包，进入章节目录后再运行命令。只想先学 JSON？直接从 [03 配置文件](03-config/) 开始。

## 学到哪里了？

[课程路线图](ROADMAP.md)按开发场景列出已覆盖的能力、待补的实验和每个阶段的自测题。**当前已写到第 14 章，下一章计划用任务池重做百万条成绩求和。**

| 学习阶段 | 学完能做什么 | 进度 |
|---|---|---|
| 命令行与数据 | 读输入、处理集合、把配置和待办存到文件 | [01–04](ROADMAP.md#前三个阶段的自测) 已完成 |
| 服务与存储 | 调用和提供 HTTP API、操作 SQLite、处理部分下载失败 | [05–08](ROADMAP.md#前三个阶段的自测) 已完成 |
| 语言机制 | 替换依赖、传播错误、判断数据归属、比较集合处理方式 | [09–13](ROADMAP.md#前三个阶段的自测) 已完成 |
| 并发与并行 | 为计算和等待选择执行方式，处理协作、超时和取消 | [14](14-threads/) 已完成，[15–19](ROADMAP.md#并发与并行) 已规划 |
| 工程实践 | 建模、拆包、流式处理数据，交付一个可复测的服务 | [后续选题](ROADMAP.md#工程实践) |

## 第一次运行

```sh
git clone https://github.com/uniquejava/learn-blood.git
cd learn-blood
blood --version
cd 01-guess
blood run
blood test
```

在终端输入数字并回车。猜中后程序退出，也可以按 Ctrl+D 结束。用编辑器打开 `main.blood`，先改一句提示，再跑测试，看看是哪条断言发现了变化。

本课程用 Blood **0.0.23** 编写，`package.blood` 固定了版本。构建需要 Clang 16+。第 1 至 4 章和第 9 至 14 章只用标准库。第 5 至 8 章带有 `package.lock`，首次运行时需要访问 GitHub 或使用本机已有的依赖缓存。无需手动克隆编译器仓库。HTTP 示例只连接本机，SQLite 使用内存库。

## 已有章节

| 章 | 做什么 | 重点 | 建议先试 |
|---|---|---|---|
| [01](01-guess/) | 猜数字 | 分支、循环、随机数 | 输入 17 |
| [02](02-grades/) | 学生成绩 | Vec、Map、Option | 区分缺考和零分 |
| [03](03-config/) | JSON 配置 | 派生、读写、错误传播 | 把端口改成字符串 |
| [04](04-todo/) | 待办清单 | 包、文件分工、可变借用 | 重启后完成任务 |
| [05](05-client/) | HTTP 客户端 | 请求、状态码、替身 | 用 404 返回合法 JSON |
| [06](06-api/) | REST 服务 | service、layer、路由 | 查不存在的书 |
| [07](07-sqlite/) | SQLite 增删改查 | 参数绑定、资源释放 | 插入含单引号的书名 |
| [08](08-download/) | 并发下载器 | 并发上限、所有权、局部失败 | 比较串行和并发 |
| [09](09-injection/) | 书店结算与 Spring 依赖注入 | service、layer、needs、provide、bundle | 替换运费策略 |
| [10](10-option-result/) | 端口配置与 Java 异常处理 | Option、Result、`?`、`??` | 比较不传参数与传空字符串 |
| [11](11-ownership/) | 改名后的成绩表 | Ownership、Borrow、Move、Clone、Copy、View | 运行 `./lab.sh 4` 观察借用冲突 |
| [12](12-closures/) | 用闭包生成成绩报告 | 高阶函数、尾随闭包、捕获、map、filter、any、count | 运行 `blood run -- trace` 观察调用顺序 |
| [13](13-lazy/) | 只找第一个 90 分 | 惰性求值、迭代器、生成器、循环融合 | 运行 `blood run --release -- bench` 测一百万条数据 |
| [14](14-threads/) | 并行计算一百万条成绩 | 原生线程、所有权转移、join、创建失败时取回数据 | 运行 `blood run -- denied` 模拟四次创建失败 |

每章先预测输出，再跑示例，最后做练习。Java 片段用来对照语义，省略了 import 和部分外层类。`blood run` 运行的是 Blood 源码，无需安装 Java、Spring 或数据库服务。

第 11 章和第 14 章分别有六组和两组故意触发编译错误的实验。进入对应章节目录后运行 `./lab.sh`，脚本会核对诊断并运行对应的修正版。第 11 至 14 章各有可选的 `./compare/run.sh`，需要 JDK 17+ 和支持 2021 edition 的 Rust 工具链。第 13 章的四语言对照还需要 Node.js，单独跑百万条性能实验只需 Blood 和本机构建环境。这些实验均独立于根目录的常规验证。

## 查 API 和排错

在任一章节目录执行下面的命令。单引号让 shell 把星号原样传给 Blood。

```sh
blood guide list
blood guide ownership
blood guide effects
blood map --sig 'std.json.*'
blood show --docs std.json.decode
blood show std.json.decode
```

改代码时先运行 `blood test`。测试只检查它触达的代码，改完入口后还要运行 `blood check` 和 `blood run`。在仓库根目录运行 `./verify.sh` 会逐章测试、检查类型、对本章源码做 lint 并构建。它不启动服务器，也不要求手动输入。首次编译 HTTP 和 SQLite 依赖可能较慢。

## 把三章串起来

终端 A 进入 `06-api` 运行 `blood run`，保持窗口打开。终端 B 从仓库根目录执行以下命令。

```sh
(cd 05-client && blood run -- live)
(cd 08-download && blood run && cat book-1.json book-2.json)
```

看到 `#1 Blood` 和 `saved 2/2` 就完成了。回到终端 A 按 Ctrl+C。若端口 18766 被占用，先确认占用者，或将这三章源码里的端口一起换掉。第 3 章配置文件是独立练习，不会改变服务端口。
