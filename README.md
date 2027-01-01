# Learn Blood

这本书面向熟悉 Java、初次接触 Blood 的程序员。全书共 22 章。你会先写几个能在终端里运行的小程序，再做一家网上书店。一本书从登记书名到有人下单，途中会遇到数据库、网络请求和并发修改。最后，门店原有的 C 收银台也能用上 Blood 写的结账逻辑。

从[猜数字](01-guess/)开始，按顺序读到[待办清单](04-todo/)，就能独立写一个会保存数据的命令行程序。各章都能单独运行。想沿着一个项目往下读，可以跟着[一本书从入库到结账](ROADMAP.md#一本书从入库到结账)走。

[章节目录](#章节目录) · [快速上手](#快速上手) · [联动演示](#联动演示) · [常用命令](#常用命令) · [跨章练习](ROADMAP.md) · [精读笔记](notes/)

## 章节目录

### 第一部分　命令行程序怎样处理输入

猜数字时，程序可以把输错的文字当作 0 来处理，因为答案最小是 1。查成绩时，0 却是一个有效的分数。前两章讨论什么时候可以用默认值，后两章把这个问题带到配置文件和待办清单里。初次运行时没有清单文件，可以从空清单开始。如果旧文件还在，只是读不出来呢？

| 章 | 正文 | 本章的问题 | 代码 |
|---|---|---|---|
| 01 | [猜数字](01-guess/README.md) | 怎样用 `Option` 区分空行和输入结束？ | [练习](01-guess/starter/) · [参考](01-guess/solution/) |
| 02 | [学生成绩](02-grades/README.md) | 用 `Map` 按姓名查分，怎样区分考了 0 分和没有成绩记录？ | [练习](02-grades/starter/) · [参考](02-grades/solution/) |
| 03 | [读写 JSON 配置](03-config/README.md) | 文件能读，内容却不能解码成 `Config`，错误出在哪一步？ | [练习](03-config/starter/) · [参考](03-config/solution/) |
| 04 | [命令行待办清单](04-todo/README.md) | 标记完成和查看清单的输出完全一样，怎样验证只有前者会保存修改？ | [练习](04-todo/starter/) · [参考](04-todo/solution/) |

### 第二部分　图书目录的客户端、服务端和存储

第 05 章先用一份预设的 HTTP 响应写客户端。第 06 章实现它要访问的接口，第 08 章再用同一个接口下载两本书的目录记录。第 07 章单独介绍 SQLite，读完可以尝试[让图书服务从数据库读取目录](ROADMAP.md#让图书服务从-sqlite-读取目录)。

| 章 | 正文 | 本章的问题 | 代码 |
|---|---|---|---|
| 05 | [用 HTTP 读取一本书](05-client/README.md) | 404 的响应体也能解码成一本书，客户端应该接受它吗？ | [练习](05-client/starter/) · [参考](05-client/solution/) |
| 06 | [提供图书 API](06-api/README.md) | 一份 `http.Api` 声明怎样同时生成路由和测试客户端？ | [练习](06-api/starter/) · [参考](06-api/solution/) |
| 07 | [用 SQLite 保存书名](07-sqlite/README.md) | 参数绑定和行映射各管哪一步？查不到记录时返回什么？ | [练习](07-sqlite/starter/) · [参考](07-sqlite/solution/) |
| 08 | [并发下载两本书](08-download/README.md) | 请求完成的先后顺序不定，怎样把成功的响应写到正确的文件里？ | [练习](08-download/starter/) · [参考](08-download/solution/) |

### 第三部分　从函数签名读懂一段程序

前面几章已经用过 `needs`、`?` 和 `.clone()`。这里回到函数和调用方之间的约定，讨论由谁提供依赖、如何传递错误，以及函数返回后谁还可以使用传入的数据。

| 章 | 正文 | 本章的问题 | 代码 |
|---|---|---|---|
| 09 | [给同一本书换运费](09-injection/README.md) | 两次调用 `receipt(2)`，为什么一次收 86 元，一次收 80 元？ | [练习](09-injection/starter/) · [参考](09-injection/solution/) |
| 10 | [给命令行端口设默认值](10-option-result/README.md) | 怎样用 `Option`、`fails` 和 `Result` 分开处理参数缺失和端口无效？ | [练习](10-option-result/starter/) · [参考](10-option-result/solution/) |
| 11 | [给学生改名](11-ownership/README.md) | 旧索引要保留原名，新索引能否直接接管名单中的姓名？ | [练习](11-ownership/starter/) · [参考](11-ownership/solution/) |

### 第四部分　从遍历成绩单到并行求和

先用五个分数观察闭包的调用顺序，再用一百万项成绩比较几种求和方法。第 13 至 15 章的基准程序使用相同的输入和计分规则，便于分别考察内存分配、线程创建和任务调度的成本。

| 章 | 正文 | 本章的问题 | 代码 |
|---|---|---|---|
| 12 | [用闭包统计成绩](12-closures/README.md) | `any` 找到一项就停，前面传给 `map` 的闭包执行了几次？ | [练习](12-closures/starter/) · [参考](12-closures/solution/) |
| 13 | [用迭代器查成绩](13-lazy/README.md) | 只找第一个达标值时，能否连后面的分数都不读？ | [练习](13-lazy/starter/) · [参考](13-lazy/solution/) |
| 14 | [多线程求和](14-threads/README.md) | 如果有一条线程没能创建，谁来计算分给它的那一批？ | [练习](14-threads/starter/) · [参考](14-threads/solution/) |
| 15 | [任务池与结构化并发](15-pool/README.md) | 分成 64 块计算，就需要创建 64 条线程吗？ | [练习](15-pool/starter/) · [参考](15-pool/solution/) |

### 第五部分　并发程序在等什么

计算成绩时，各个任务几乎互不相干。换回图书下载器，任务会等网络、等写盘，也可能等另一个任务释放资源。并发度相同的两段程序，耗时和内存占用都可能相差很大。

| 章 | 正文 | 本章的问题 | 代码 |
|---|---|---|---|
| 16 | [等待网络时谁占着线程](16-io-concurrency/README.md) | 任务池宽度只有 2，16 个 HTTP 请求的等待时间能重叠多少？ | [练习](16-io-concurrency/starter/) · [参考](16-io-concurrency/solution/) |
| 17 | [Channel 与背压](17-channel/README.md) | 写入比下载慢，容量为 2 的通道能把积压限制在多少页？ | [练习](17-channel/starter/) · [参考](17-channel/solution/) |
| 18 | [共享状态与互斥](18-mutex/README.md) | 余额 100 元，同时支出两笔 80 元，谁有权修改账本？ | [练习](18-mutex/starter/) · [参考](18-mutex/solution/) |
| 19 | [超时、取消与竞争](19-timeout/README.md) | 最快的镜像返回了错误，还要继续等吗？超时后谁清理临时文件？ | [练习](19-timeout/starter/) · [参考](19-timeout/solution/) |

### 第六部分　从网上下单到门店结账

第 20 章实现一家网上书店。顾客下单时，程序在同一个事务里扣减库存、写入订单，等事务提交后再通知顾客下单成功。第 21 章先验证订单列表的分页算法，再为书店设计一项预留服务。假设同一种书有三本，反复预留和取消之后，总数还会是三本吗？第 22 章回到第 09 章的运费问题。门店要换掉结账逻辑，同时保留原有的收银台和承运商的报价程序。

| 章 | 正文 | 本章的问题 | 代码 |
|---|---|---|---|
| 20 | [本地图书订购服务](20-bookstore/README.md) | 两位顾客抢最后一本书，怎样保证只提交一笔订单？ | [练习](20-bookstore/starter/) · [参考](20-bookstore/solution/) |
| 21 | [属性测试与模型检查](21-verify/README.md) | 如何从一次分页失败找出更小的反例？库存模型能验证到哪一步？ | [练习](21-verify/starter/) · [参考](21-verify/solution/) |
| 22 | [让 C 和 Blood 一起结账](22-ffi/README.md) | 门店和承运商都在用 C，怎样只把中间算总价的函数换成 Blood？ | [练习](22-ffi/starter/) · [参考](22-ffi/solution/) |

## 快速上手

每章的「动手练习」集中说明要修改的函数、测试标签和预期结果。各章的 `starter/` 都是独立的练习包，各自指定 Blood 版本和依赖。跳读时无须先完成前面的练习。

本书在 Apple 芯片的 Mac 上用 [Blood 0.0.30](https://github.com/anomalyco/blood/releases/tag/v0.0.30) 验证了示例和性能数据。构建时需要 Apple Clang 17+ 或上游 Clang 18+。Linux ARM64 需要 Clang 18+。Windows ARM64 和非 ARM64 目标需要 Clang 16+。第 05 至 08、16、20、21 章使用外部包。

全书的 `solution/` 组成一个工作区，由根目录的 [workspace.blood](workspace.blood) 统一指定 Blood 版本和依赖授权，共用一份 [package.lock](package.lock)。首次运行参考实现时，即使只跑第 01 章，也可能需要联网下载其他章节的依赖。

```sh
git clone https://github.com/uniquejava/learn-blood.git
cd learn-blood
blood --version
(cd 01-guess/solution && blood run)
```

想从零开始写，可以在每章的 `scratch/` 里自己创建 `package.blood` 和 `main.blood`，写完再对照 `solution/`。Git 只跟踪 `scratch/` 里的占位文件 `.gitkeep`，个人练习留在本机，需要另行备份。

想用现成的测试逐步补全代码，就进入 `starter/`。以猜数字为例，起点能通过静态检查，包含 4 条测试。第一组的 2 条测试都会失败，因为判断大小的函数还只返回空字符串。

```sh
cd 01-guess/starter
blood check
blood test --list
blood test --tag step1
```

按[第 01 章的练习](01-guess/README.md#动手练习)补全 `main.blood`。练习包和参考包有时连测试数量也不同，保留练习包里的测试，只对照自己实现的函数。

## 联动演示

在仓库根目录启动第 06 章的图书服务。

```sh
(cd 06-api/solution && blood run)
```

服务运行期间，从仓库根目录分别调用两个客户端。第 05 章的 `live` 参数把预设的响应换成真实的 HTTP 请求。

```sh
(cd 05-client/solution && blood run -- live)
(cd 08-download/solution && blood run && cat book-1.json && echo && cat book-2.json && echo)
```

```text
#1 Blood
saved 2/2
{"id":1,"title":"Blood"}
{"id":2,"title":"Java"}
```

这三个包约定使用端口 `18766`。第 08 章会写入或覆盖当前目录的两个 JSON 文件。换用自己的练习包时，检查下载器请求的端口是否与服务端一致。

第 20 章的订购服务可以独立运行。`(cd 20-bookstore/solution && blood run)` 会在内存数据库中演示下单。要跨进程保留订单，见[第 20 章的练习](20-bookstore/README.md#动手练习)。

## 常用命令

| 执行位置 | 命令 | 用途 |
|---|---|---|
| 练习包 | `blood test --list`、`blood test --tag step1` | 列出测试或只运行一组。具体标签见各章练习 |
| 练习包 | `blood test && blood check && blood build` | 运行本章练习测试、检查并构建练习包 |
| 仓库根目录或参考包 | `blood test` | 运行全书参考实现的测试，不包含练习 |
| 仓库根目录或参考包 | `blood test lesson01` | 只测试第 01 章参考实现，其他章替换两位章号 |
| 参考包 | `blood run`、`blood build` | 运行或构建当前章的参考实现 |
| 练习包或参考包 | `blood lint main.blood` | 检查指定源文件。多文件包按需替换文件名 |
| 练习包或参考包 | `blood map --sig 'std.json.*'`、`blood show --docs std.json.decode` | 查看标准库签名和文档 |
| 第 09、11、14、15、17、18 章目录 | `./lab.sh` | 对照编译器拒绝的写法和修正后的版本 |
| 第 11 至 19 章目录 | `./compare/run.sh` 或 `./compare/run.sh starter` | 用同一组数据核对不同语言的输出 |
| 第 22 章目录 | [`./run.sh`](22-ffi/run.sh) | 用 C 收银台核对静态库和动态库，设置 `VERIFY_DART=1` 还会核对 Dart |
| 仓库根目录 | [`./verify.sh`](verify.sh) | 测试、检查、lint 并构建所有参考包，检查练习起点并列出测试，运行报错实验 |

第 22 章的收银台脚本使用 macOS 或 Linux 的 shell 和 Clang。Dart 对照可选。第 11 至 19 章的跨语言对照需要 JDK 17+ 和 Rust 2021。第 13 章还用到 Node.js，第 16 至 19 章还用到 Go，第 16 章的虚拟线程需要 JDK 21+。在仓库根目录执行 `VERIFY_COMPARE=1 ./verify.sh` 可以一起运行这些对照。

[按项目阅读、跨章练习与后续计划](ROADMAP.md)
