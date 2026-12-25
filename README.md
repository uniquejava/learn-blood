# Learn Blood

通过 14 个循序渐进的小程序来学 Blood：从经典的猜数字游戏起步，一路尝试文件读写、搭建图书 API，到最后用多线程处理一百万条成绩数据。如果你平时写 Java（或 Rust），每一章也都备好了对照写法，方便快速建立直觉。

[第一次运行](#第一次运行) · [章节目录](#已有章节) · [按主题查找](#按主题查找) · [查标准库](#查标准库) · [课程路线图](ROADMAP.md)

## 第一次运行

动手之前，请先安装 [Blood 0.0.23](https://github.com/anomalyco/blood/releases/tag/v0.0.23) 以及 Clang 16 或更高版本。仓库里的每一章都是一个独立的 Blood 包，记得先进入对应章节的目录，再执行命令。

```sh
git clone https://github.com/uniquejava/learn-blood.git
cd learn-blood/01-guess
blood --version
blood run
```

游戏启动后，不妨先输入一个越界的数字 `17` 按下回车，看看边界提示：

```text
猜一个数（1 到 16）> 17
请输入 1 到 16 的整数
猜一个数（1 到 16）>
```

接着再试试 `8`。如果看到“小了”，下次就往 9 到 16 之间猜；如果提示“大了”，就往小的猜。猜中后游戏会自动结束，中途随时想退出也可以在空提示符处按 `Ctrl+D`。

### 运行书里的小例子

正常玩游戏时，答案每次都是随机抽的。不过在[第 1 章的源码](01-guess/main.blood)里，作者特意把判断大小的逻辑拆成了独立的 `hint` 函数，这样写测试时就能把答案固定成 `7` 来验证：

```blood
test "guess seven" {
    assert hint(7, 7) == "猜对了"
}
```

这里第一个 `7` 是你猜的数，第二个 `7` 是预设的答案，`assert` 会检查返回的提示语是否符合预期。

现在在 `01-guess` 目录里运行 `blood test`，默认会有 3 个测试通过。把上面那段测试粘到 `main.blood` 末尾再跑一次，通过数就会变成 4 个。

接下来可以故意搞点破坏：把 `hint(7, 7)` 改成 `hint(6, 7)`。这次测试会挂掉，因为 `6` 明明比 `7` 小，预期却写着 `"猜对了"`；把预期改成 `"小了"`，测试就又绿了。

后面每章的新例子和练习也都可以这样随改随测。准备好了的话，可以先从头读一遍[第 1 章：猜数字](01-guess/)，或者直接 `cd ../02-grades` 跳进[第 2 章：学生成绩](02-grades/)。

## 已有章节

每一章都是独立的 Blood 包，代码和讲解都可以单独运行与阅读；你可以从第 01 章按顺序往下学，也可以直接挑自己感兴趣的主题点进去。

| 章 | 示例 | 试一试 |
|---|---|---|
| 01 | [猜数字](01-guess/) | [固定答案，测试三种提示](01-guess/README.md#比较两个数) |
| 02 | [学生成绩](02-grades/) | [给两名学生取同一个名字](02-grades/README.md#从名单建索引) |
| 03 | [读写 JSON 配置](03-config/) | [把端口改成 `"abc"`](03-config/README.md#从文件读取配置) |
| 04 | [命令行待办清单](04-todo/) | [重启后读回刚才的任务](04-todo/README.md#下次启动时读回清单) |
| 05 | [HTTP 客户端](05-client/) | [同一段 JSON，分别返回 200 和 404](05-client/README.md#给同一段-json-换个状态码) |
| 06 | [图书 API](06-api/) | [用 curl 查一本不存在的书](06-api/README.md#用-curl-查看响应) |
| 07 | [SQLite 增删改查](07-sqlite/) | [保存带单引号的书名](07-sqlite/README.md#插入带单引号的书名) |
| 08 | [并发下载](08-download/) | [让第二个请求返回 503](08-download/README.md#只下载成功一本) |
| 09 | [书店运费与依赖注入](09-injection/) | [让订单刚好达到包邮门槛](09-injection/README.md#测试免运费的临界值) |
| 10 | [Option、Result 和默认端口](10-option-result/) | [比较不传参数和传两个空格](10-option-result/README.md#没传参数和传了空格) |
| 11 | [改名与所有权](11-ownership/) | [改名后查旧成绩表](11-ownership/README.md#用姓名查成绩) |
| 12 | [闭包与成绩报告](12-closures/) | [数一数 `map` 和 `any` 各执行了几次](12-closures/README.md#跟踪-map-和-any-的调用顺序) |
| 13 | [用迭代器查成绩](13-lazy/) | [用一次 `next()` 跳过两个不及格的分数](13-lazy/README.md#连续跳过两个不及格的分数) |
| 14 | [多线程求和](14-threads/) | [把一百万条成绩分给八个线程](14-threads/README.md#比较一到八个线程) |

第 5 至 8 章首次运行时需要联网从 GitHub 拉取依赖，缓存到本地后就可以离线运行了；其余章节都只用到 Blood 标准库。另外，第 8 章的并发下载器需要连接第 6 章的服务端，具体联动方法见[把三章串起来](#把三章串起来)。

## 按主题查找

- **字符串**　[把输入转成整数](01-guess/README.md#读一行输入) · [去掉首尾空格](10-option-result/README.md#用-option-表示缺省参数) · [拼出一行清单](04-todo/tasks.blood)
- **集合**　[按姓名查分数](02-grades/README.md#按姓名查分数) · [给列表加一项](04-todo/README.md#完成第二项任务) · [筛选和转换](12-closures/README.md#筛选和转换成绩) · [迭代器](13-lazy/README.md#实现迭代器)
- **文件和数据库**　[读 JSON](03-config/README.md#从文件读取配置) · [写 JSON](03-config/README.md#把配置写回另一个文件) · [绑定 SQL 参数](07-sqlite/README.md#插入带单引号的书名)
- **HTTP**　[发送 GET 请求](05-client/README.md#发送-get-请求) · [定义路由](06-api/README.md#按编号找书) · [并发下载](08-download/README.md#一次发出两个请求)
- **函数和服务**　[替换依赖](09-injection/README.md#用-provide-选择实现) · [返回错误](10-option-result/README.md#用-result-返回地址或错误) · [尾随闭包](12-closures/README.md#尾随闭包)
- **所有权**　[借用](11-ownership/README.md#只读借用和可变借用) · [移动](11-ownership/README.md#用-move-转移姓名) · [复制](11-ownership/README.md#用-clone-复制姓名) · [返回视图](11-ownership/README.md#返回姓名的只读视图)
- **线程**　[启动线程](14-threads/README.md#在线程里做乘法) · [用 `join` 取回结果](14-threads/README.md#用-join-取回小计) · [处理创建失败](14-threads/README.md#线程创建失败时取回数据)

## 把三章串起来

[第 5 章](05-client/)默认用一段写死的 JSON 模拟服务端响应，如果加上 `live` 参数，它就会真正去请求[第 6 章](06-api/)启动的本地书架；[第 8 章](08-download/)的下载器也是从这个书架一次把两本书拉下来。

想看三章联动的效果，可以开两个终端，都先停在仓库根目录 `learn-blood`。在终端 A 启动服务端，等它打印出监听地址：

```sh
cd 06-api
blood run
```

接着切到终端 B，先用客户端查第一本书，再一口气下载两本。用括号把命令包起来，跑完后当前目录还会保持在仓库根目录：

```sh
(cd 05-client && blood run -- live)
(cd 08-download && blood run && cat book-1.json book-2.json)
```

第一条命令会输出 `#1 Blood`，第二条则会打印 `saved 2/2`，随后把两本书的 JSON 内容打出来（书名分别是 Blood 和 Java）。注意下载器会覆盖 `08-download` 目录下原有的同名文件。

试完后在终端 A 按 `Ctrl+C` 停掉服务即可。万一你本机的 `18766` 端口已经被占用了，把这三章源码里的端口号一起改掉就行（[第 3 章](03-config/)的配置文件只归它自己用，不受影响）。

## 查标准库

在任意章节目录下，都可以随时用 `blood map` 搜函数、用 `blood show` 看文档甚至直接读标准库源码。比如想查第 3 章用到的 JSON 解码函数：

```sh
blood map --sig 'std.json.*'
blood show --docs std.json.decode
blood show std.json.decode
```

如果想系统翻一翻语法和核心概念，可以运行 `blood guide list` 看看有哪些内置指南——比如 `blood guide ownership` 专门讲所有权，`blood guide effects` 讲服务依赖和错误处理。

## 测试和语言对照

- **改了某章代码**　直接在本章目录跑 `blood test`。如果动到了 `main` 入口，记得再顺手跑一下 `blood check` 和 `blood run`，因为单元测试有时不会覆盖到 `main`。
- **整仓一键体检**　在仓库根目录执行 [`./verify.sh`](verify.sh)，脚本会按顺序为每一章跑完测试、类型检查、静态检查和构建，整个过程不需要启动任何服务端。
- **围观编译报错**　第 11 章和第 14 章里各带了一个 `./lab.sh` 脚本，它会先用故意写错的代码触发编译器报错，再对照展示修正后的版本。
- **跨语言对照**　单纯学习 Blood 示例不需要安装 Java 或 Spring。如果你想顺便跑通第 11 至 14 章里的 `./compare/run.sh` 对照脚本，则需要准备 JDK 17+ 和支持 Rust 2021 的工具链，第 13 章还需要额外准备 Node.js。
