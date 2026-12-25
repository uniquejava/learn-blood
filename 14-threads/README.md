# 14 · 原生线程、所有权与并行计算

[课程目录](../README.md) · [上一章](../13-lazy/) · [入口](main.blood) · [分块与求和](scores.blood) · [六个测试](thread_tests.blood) · [基准](benchmark.blood) · [下一步：任务池与结构化并发](../ROADMAP.md#并发与并行)

把一百万条成绩分给四个线程。前两个已经开始算，第三个却没能启动。**第三块成绩已经 `move` 出去了，谁还能拿到它？前两个线程要不要等？**

先用三条成绩看清一次交接，再把同一段代码放大到一百万条。题目沿用第 13 章，保留至少 60 分的成绩，每项加 5 后求和。

从仓库根目录进入本章。需要 Blood 0.0.23 的原生构建环境，`Thread.spawn` 在 Wasm 和 Blood VM 中不支持。前六个实验只用 Blood。最后的对照脚本还需要 JDK 17+ 和支持 Rust 2021 的 `rustc`。

```sh
cd 14-threads
blood run
blood test
```

正常创建线程时，`blood run` 会打印两行。

```text
21 × 2 = 42
sum=160 fallback=0
```

## 实验 1 · 谁在算 21 × 2？

看 [main.blood](main.blood) 的 `demo`。先猜一猜，哪一行可以确定子线程已经结束？

```blood
let handle = match std.sys.Thread.spawn(21u64, { move x => x * 2 }) {
    .Ok(thread) => thread,
    .Err(err) => fail err.error,
}
let answer = std.sys.Thread.join(move handle)
```

1. `spawn` 尝试创建一条专用的操作系统线程。第一个参数是交给它的数据，第二个参数是[第 12 章](../12-closures/)学过的闭包。这里显式传入 21，闭包不需要捕获外部变量。
2. 成功时，调用方拿到 `Thread<u64>`。尖括号里写的是子线程最终交回的类型。子线程可能还没开始执行，也可能已经算完了。
3. `join` 等待线程退出，回收句柄并返回 `42`。等它返回，当前线程就可以使用这次计算的结果。

把闭包改成 `{ move x => x + 2 }` 再运行。第一行会变成 23。把它改回来，接下来用同样的方法交接一整块成绩。

## 实验 2 · 子线程如何把分数交回来？

第二行的输入是 `[59, 60, 90]`。59 被跳过，60 和 90 分别变成 65、95，总和是 160。`fallback=0` 表示没有任何一块需要主线程代算。

打开 [scores.blood](scores.blood)，找到 `parallel`。`demo` 只交给它一块数据，下面先看成功路径。

```text
主线程                                  工作线程
拥有 [59, 60, 90]
    │
    ├── spawn(move chunk, …) ────────► 拥有 scores
    │                                      │
保存 Thread<u64>                       sum(scores) 借用并遍历
    │                                      │
    └── join(move handle) ◄──────────── 返回 160
```

跨线程传过去的是一个拥有数据的 `Vec<u64>`。到了工作线程内，`sum(scores)` 只需要借用它。跨线程的参数和返回值都要满足 `std.Portable` 约束。本例没有多个线程同时写入同一个 `total`，每个线程只算自己的小计，最后由主线程相加。

多块数据时，有两种很像的写法。预测哪一种能让两块计算重叠。

```text
甲    启动 A → 等 A → 启动 B → 等 B
乙    启动 A → 启动 B → 等 A → 等 B
```

甲在启动 B 前已经等完了 A。乙先把成功创建的句柄全部存入 `handles`，再用第二个循环逐个 `join`。即使主线程先等 A，B 也可以先算完。**等待的顺序不决定完成的顺序。** 操作系统最终是否同时调度它们，还取决于可用核心和负载。

## 实验 3 · 子线程很快就结束了，还要 join 吗？

```sh
./lab.sh join
```

对照[错误版](labs/join.bad)和[修正版](labs/join.fixed)。脚本在临时目录编译错误版，核对诊断，再检查并运行修正版。

```text
rejected linear_not_consumed: linear value `handle` must be consumed before scope exit
```

[第 11 章](../11-ownership/)讲过，一个普通的拥有者可以让值在作用域结束时释放。这里多了一条规则。`Thread<T>` 是 `linear struct`，正常离开作用域前必须恰好消费一次。可以把句柄返回给调用方，让它接手责任，也可以像这里一样直接 `join(move handle)`。

即使工作只需要一次乘法，编译器也不允许把手里的句柄忘在局部变量里。看似普通的 `for handle in move handles` 也很关键。循环逐个取走句柄，`join` 消费的是它拥有的那个值。

## 实验 4 · join 完之后，原来的 scores 回来了吗？

```sh
./lab.sh move
```

[错误版](labs/move.bad)让工作线程返回成绩条数，然后在主线程里核对。

```blood
assert std.sys.Thread.join(move handle) == scores.len()
```

编译器报 `use_after_move`。`spawn(move scores, …)` 已经交出了向量，`join` 只带回闭包的返回值，本例是一个整数。等待再久也不会让旧变量恢复可用。

[修正版](labs/move.fixed)在 `move` 前取出 `let count = scores.len()`。主线程只需要一个数字，没必要克隆整份数据。如果确实还需要向量，可以让工作线程把向量作为结果交回来，用一个新绑定接收它。

## 实验 5 · 线程创建失败，成绩去了哪里？

```sh
blood run -- denied
```

```text
sum=33800000 fallback=4
```

这次一次也没创建成功。看 [main.blood](main.blood) 的 `denied`，它用[第 9 章](../09-injection/)的 `provide` 给同一个 `parallel` 换上 `std.sys.Threads.Denied`。不用耗尽系统线程就能稳定重现失败。

```blood
match std.sys.Thread.spawn(move chunk, { move scores => sum(scores) }) {
    .Ok(handle) => handles.push(move handle),
    .Err(err) => {
        total += sum(err.arg)
        fallback += 1
    },
}
```

回到开头的第三块。成功时，子线程接手参数，主线程保存句柄。创建失败时，`Thread.SpawnError` 带回 `err.error` 和原本交出去的 `err.arg`。旧变量 `chunk` 依然不可用，主线程从错误值里借出这份成绩，就地算完，再尝试启动第四块。最后还要等所有成功启动的线程。

假设只有第三块创建失败，每块 250,000 项。

| 块 | 数据由谁处理 | 主线程从哪里拿到小计 |
|---|---|---|
| 1、2、4 | 三个工作线程 | 三次 `join`，各得 8,450,000 |
| 3 | 主线程 | `sum(err.arg)` 得 8,450,000 |
| 合计 | 四块各算一次 | 33,800,000，`fallback=1` |

这里要分清两种失败。`spawn` 返回 `.Err` 时，入口还没有运行。如果工作线程已经启动，业务计算可能失败，可以让它返回[第 10 章](../10-option-result/)的 `Result`，在 `join` 后处理。不要把工作已经执行过的情况也当成可以安全重试的创建失败。

[测试](thread_tests.blood)还检查了 `.Denied` 和退回向量的每个元素。只核对总和，发现不了两条成绩交换位置的问题。

## 实验 6 · 八个线程能快八倍吗？

```sh
blood run --release -- bench
```

### 先检查有没有漏算

一百万项是 `0 到 99` 这 100 个数重复一万次。每组中有 40 项及格，加分后的总和为 `(65 + 104) × 40 ÷ 2 = 3380`。一万组正好是 **33,800,000**。

直接写 `n / workers` 会漏掉余数。试着把 103 条分给 4 个线程，先在纸上写出每一块的起点，再对照 [batches](scores.blood)。

| 块 | 原始下标，含两端 | 长度 | 分数 |
|---|---|---:|---|
| 1 | 0–25 | 26 | 0 到 25 |
| 2 | 26–51 | 26 | 26 到 51 |
| 3 | 52–77 | 26 | 52 到 77 |
| 4 | 78–102 | 25 | 78 到 99，再接 0、1、2 |

前三块各多拿一个。生成每块时用 `(start + j) % 100`。若误写成 `j % 100`，每块都会从零开始。偏偏一百万除以 1、2、4、8 得到的块长全是 100 的倍数，四组大样本都抓不到这个错误。可以真的改一遍，运行 `blood test`，看看哪个小样本先发现它，再还原。

### 明确计时范围

[benchmark.blood](benchmark.blood) 打印的 `workers` 只数新建的工作线程。`0` 是主线程直接计算，`1` 是主线程新建一条线程并等它交回全部结果。两者都只有一个线程做求和。

- **开始前**，直接生成各块独立拥有的向量。实际业务如果先拿到一个大数组，还要单独估算切分或复制的成本。
- **计时内**，消费输入、创建线程、计算、等待、汇总和释放输入。主线程基线同样消费输入，所有方案共用 `sum`。
- **结束后**，检查总和，确认 `fallback == 0`。每组预热 5 次，测 20 次，每轮轮换先后顺序，排序后取中间两次的平均值。输出单位是纳秒。

### 本机实测

macOS 15.7.4，arm64，Blood 0.0.23。同一个 Release 可执行文件连续运行三次。下表将每次的 `median_ns` 除以一百万，保留三位小数。

| 新建工作线程 | 第一次 ms | 第二次 ms | 第三次 ms |
|---:|---:|---:|---:|
| 0，主线程直接算 | 0.655 | 0.651 | 0.667 |
| 1 | 0.663 | 0.637 | 0.634 |
| 2 | 0.497 | 0.511 | 0.490 |
| 4 | 0.420 | 0.448 | 0.435 |
| 8 | 0.377 | 0.355 | 0.318 |

以第二次实测为例，`0.651 ÷ 0.355 ≈ 1.83`。这台机器上，八个工作线程把耗时缩短了约 45%。线程创建和回收要时间，多个核心会争用内存带宽，主线程也需要汇总。单凭这张表无法判断哪一项影响最大。

再看 0 和 1。第一轮新建一条线程稍慢，后两轮稍快。两者都只用一个线程算分，调度和缓存状态也会变化。不能拿两行的差值当作精确的线程启动成本。第 13 章复用同一个输入向量，这里的计时包含输入释放，跨章比较时也要留意。

## 实验 7 · Java、Rust、Blood 各自把什么交给了线程？

```sh
./compare/run.sh
```

脚本实际编译运行 [Blood](scores.blood)、[Java](compare/Grades.java) 和 [Rust](compare/grades.rs)，逐行比较下面的结果。三种语言都用独立数据块，先启动再等待。这里核对答案，不做跨语言测速。

```text
workers=1 sum=33800000
workers=2 sum=33800000
workers=4 sum=33800000
workers=8 sum=33800000
```

### Java · 线程和计算结果是两个对象

```java
var task = new FutureTask<>(() -> sum(chunk));
var thread = new Thread(task);
thread.start();
```

等所有线程启动后，对每一对对象执行下面两步。

```java
thread.join();
total += task.get();
```

[Thread.join()](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/java/lang/Thread.html#join()) 等待线程结束，返回 `void`。[FutureTask.get()](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/java/util/concurrent/FutureTask.html#get()) 等待计算完成并取值。只关心计算结果时，`get()` 本身就能等，这里写出两步是为了观察各自的职责。

Java 的 Lambda 捕获数组引用。局部变量 `chunk` 必须是 final 或 effectively final，但数组元素仍能修改。即使启动后写 `chunk[0] = 0` 能编译，也可能和工作线程的读取发生数据竞争。示例每轮新建一个数组，交给工作线程后主线程不再碰它。

### Rust · 闭包取得向量，句柄可以被丢弃

```rust
let handle = thread::Builder::new()
    .spawn(move || sum(&chunk))
    .expect("创建线程失败");
```

`move` 让闭包拥有 `Vec<u64>`，`&chunk` 是工作线程内部传给 `sum` 的借用。对照 Blood，Rust 在闭包里捕获向量，Blood 把向量作为 `spawn` 的显式参数传入。

[Rust 的 Builder::spawn](https://doc.rust-lang.org/std/thread/struct.Builder.html#method.spawn) 创建失败时返回 `io::Error`，没有直接拿回闭包所拥有向量的字段。示例用 `expect` 停下来报告失败。成功时调用 [JoinHandle::join](https://doc.rust-lang.org/std/thread/struct.JoinHandle.html#method.join) 消费句柄，返回 `Result`，可以区分正常返回与子线程 panic。直接丢弃普通的 `JoinHandle` 会让线程分离，失去通过它等待和取回结果的机会。

### Blood · 创建失败与成功各有一条所有权路径

| 问题 | Java 17 示例 | Rust 示例 | Blood 0.0.23 示例 |
|---|---|---|---|
| 启动后主线程还能读原变量吗？ | 能读，需自行避免竞争 | 向量已移入闭包 | 向量已作为参数移交 |
| 谁检查跨线程传递？ | 这段代码靠独占数组的约定 | 编译器检查 `Send` 和生命周期等约束 | 编译器检查参数和返回值的 `Portable` 等约束 |
| 等待后得到什么？ | `join` 返回 `void`，`get` 取值 | `join` 返回 `Result` | `join` 直接返回工作函数的返回值 |
| 能把句柄直接丢掉吗？ | 可以不调用 `join` | 可以，线程分离 | 正常路径上必须消费或转交 |
| 创建失败如何处理？ | 示例让启动错误向外传播 | 示例用 `expect` 报错 | 从 `err.arg` 取回数据，本地计算 |

### 再看第 8 章的两个下载请求

[第 8 章](../08-download/main.blood) 用 `std.tasks.PoolTasks` 和 `http.Client.Reactor`。`execute_all(requests.view_of(), 2)` 里的 2 限制同时在途的请求数量，不能据此推断创建了两条操作系统线程。第一个请求等网络时，另一个请求仍可以推进。

本章的 `parallel(batches(1000000, 2))` 会尝试创建两个专用线程。两块成绩都需要 CPU 时间，如果系统能让它们同时在不同核心执行，才会出现两个求和循环同时运行的情形。前者关心等待期间能否推进别的请求，后者关心同一批运算能否更早完成。

## 课后练习

1. **带回向量。** 复制 [move.fixed](labs/move.fixed) 到一个独立练习包，让闭包返回传入的向量。给 `join` 的结果取新名字，验证第 2 项是 60。原来的 `scores` 能重新使用吗？
2. **故意串行。** 把成功分支改为立刻 `join` 并累加，去掉句柄列表和最后的等待循环。先跑 `blood test`，再测 Release。答案相同能说明发生了并行吗？
3. **缩小任务。** 只改 `benchmark.blood`，保留三语言对照的百万项输入。把基准输入改成 10,000 项，同时更新输出标签和预期总和 338,000。哪一组最快？再恢复一百万项，观察排名是否改变。

想直接查看本机安装版本的约束，可以在本章运行以下命令。

```sh
blood show std.sys.Thread
blood show std.sys.Thread.spawn
blood show std.sys.Thread.join
blood show std.sys.Thread.SpawnError
blood show std.sys.Threads.Denied
```
