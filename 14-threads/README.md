# 14 · 启动线程并取回结果

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../13-lazy/) · [任务池与结构化并发](../ROADMAP.md#并发与并行)

[用 join 取回小计](#用-join-取回小计) · [线程创建失败时取回数据](#线程创建失败时取回数据) · [比较一到八个线程](#比较一到八个线程) · [源码和练习](#源码和练习)

这一章可以单独阅读，我们用“把一百万条成绩拆给多个线程计算”为例，讲清楚 Blood 的原生线程：核心只有两个函数，`Thread.spawn` 负责启动子线程，`Thread.join` 等它跑完并把结果带回来——顺便看看在 Blood 里，如果线程万一创建失败，你还能把交出去的数据完整拿回来。

在本章目录运行 `blood run`，就能看到一个极简热身结果（需要原生构建环境；Wasm 和 Blood VM 暂不支持 `Thread.spawn`）：

```text
21 × 2 = 42
sum=160 fallback=0
```

## 在线程里做乘法

先看 [main.blood](main.blood) 里的 `demo`，它把数字 `21` 和一段乘法逻辑一块丢给 `spawn`：

```blood
let handle = match std.sys.Thread.spawn(21u64, { move x => x * 2 }) {
    .Ok(thread) => thread,
    .Err(err) => fail err.error,
}
let answer = std.sys.Thread.join(move handle)
```

这三步其实非常直白：

1. `spawn` 尝试拉起一条专用的操作系统线程，第一个参数是交给它的数据，第二个参数是[第 12 章](../12-closures/)学过的闭包（这里直接把 `21u64` 显式传进去，闭包压根不用捕获外面的变量）。
2. 创建成功时拿到一个 `Thread<u64>` 句柄，尖括号里写着子线程以后会交回的类型。此时子线程可能还没开跑，也可能已经算完收工了。
3. 最后调用 `join` 等它退出、回收句柄并把 `42` 拿到手，主线程这才能安心用上这个结果。

不妨动手把 `{ move x => x * 2 }` 改成 `{ move x => x + 2 }` 再跑一次，第一行就会变成 `23`。玩完记得改回来，下面我们要用完全相同的套路把整块成绩交给工作线程。

## 用 join 取回小计

算分规则还是[第 13 章](../13-lazy/)那套：及格分数加 5 分。面对 `[59, 60, 90]`，59 被跳过，60 和 90 变成 65 和 95，合计 160；`fallback=0` 说明没有哪一块需要主线程亲自兜底代算。

打开 [scores.blood](scores.blood) 里的 `parallel` 函数。`demo` 只传了一块数据，先顺着这张图看清所有权是怎么跨线程交接的：

```text
主线程                                  工作线程
拥有 [59, 60, 90]
    │
    ├── spawn(move chunk, …) ────────► 接管 scores
    │                                      │
保存 Thread<u64>                       sum(scores) 只读借用并求和
    │                                      │
    └── join(move handle) ◄──────────── 交回 160
```

跨线程传出去的是拥有所有权的 `Vec<u64>`；进到工作线程以后，`sum(scores)` 只需借用它就好。所有跨线程的参数和返回值都必须满足 `std.Portable` 约束；而且因为每个工作线程只算自己那一小块，互不碰同一个 `total`，最后由主线程统一汇总，天然就没有写冲突。

如果手里有 A、B 两块数据，`join` 写在哪里，直接决定两块算得能不能重叠：

```text
甲    启动 A → 等 A → 启动 B → 等 B
乙    启动 A → 启动 B → 等 A → 等 B
```

甲的写法把“并发”写成了串行——启动 B 之前早把 A 等完了；乙先把所有启动成功的句柄存进 `handles`，再另起一个循环逐一 `join`。注意：就算主线程先去等 A，B 也完全可能先算完干等着，**等待的顺序不代表完成的顺序**（至于操作系统到底让不让它们真正同时跑在不同 CPU 核心上，还得看可用核心数和系统负载）。

## 遗漏 join 的编译错误

```sh
./lab.sh join
```

跑完对比一下[错误版](labs/join.bad)和[修正版](labs/join.fixed)（脚本会在临时目录检查错误版是否按预期报错，再验证并运行修正版）。错误版会撞上这句：

```text
rejected linear_not_consumed: linear value `handle` must be consumed before scope exit
```

[第 11 章](../11-ownership/)里普通的值离开作用域时编译器会顺手释放掉，但 `Thread<T>` 是个 `linear struct`（线性结构体）——规矩更严：正常离开作用域前必须**恰好消费一次**！你可以把句柄转交给调用方，或者像本例一样用 `join(move handle)` 消耗掉，哪怕子线程只算了个小小乘法，也不准把句柄丢在局部变量里不管不顾。所以后面那个看似普通的 `for handle in move handles` 也很关键——循环逐个把句柄取走，送进 `join` 完成消耗。

## 移动后的向量

```sh
./lab.sh move
```

[错误版](labs/move.bad)想让工作线程返回成绩条数，并在主线程里拿旧变量 `scores` 核对：

```blood
assert std.sys.Thread.join(move handle) == scores.len()
```

编译器二话不说报了 `use_after_move`：`spawn(move scores, …)` 早把向量送出去了，`join` 只带回闭包的返回值（这里是个数字），等再久也不会让旧变量死而复生。

[修正版](labs/move.fixed)的解法很干脆——在 `move` 之前先把 `let count = scores.len()` 记下来。主线程既然只想知道长度，何必克隆整条向量？当然，要是后面真还需要用原向量，直接让工作线程把向量本身作为结果交回来、用新变量接住就行。

## 线程创建失败时取回数据

假如线程创建干脆失败了呢？在下面这个测试里，我们故意禁止创建任何子线程，第一块 `[59, 60]` 算得 65，第二块 `[90]` 算得 95，两块都退回给主线程亲自算，所以 `fallback` 等于 2：

```blood
test "two batches without worker threads" {
    provide { std.sys.Threads.Denied } {
        let report = parallel([[59, 60], [90]])
        assert report.total == 160
        assert report.fallback == 2
    }
}
```

哪怕把数据拉到一百万条分成四块，用 `denied` 模式跑一遍，主线程照样能兜底算出完整总和：

```sh
blood run -- denied
```

```text
sum=33800000 fallback=4
```

奥秘就在 `main.blood` 里的 `denied` 借用了[第 9 章](../09-injection/)学的 `provide`——直接给同一份 `parallel` 代码塞入 `std.sys.Threads.Denied`，不用真把系统线程耗光，就能稳稳测试创建失败的分支：

```blood
match std.sys.Thread.spawn(move chunk, { move scores => sum(scores) }) {
    .Ok(handle) => handles.push(move handle),
    .Err(err) => {
        total += sum(err.arg)
        fallback += 1
    },
}
```

留意 `.Err(err)` 这条分支：`spawn` 失败时返回的 `Thread.SpawnError` 不光带有错误原因 `err.error`，还贴心地把你刚才交出去的数据通过 `err.arg` 完整还了回来！虽说原本的 `chunk` 变量已经作废了，但主线程可以直接从错误值里借出这份成绩本地算完，再接着发下一块，最后再去 `join` 那些成功启动的线程。

举个例子：假设一共四块，每块 250,000 项，只有第 3 块创建线程失败了：

| 块编号 | 谁来算这一块 | 主线程怎么拿到小计 |
|---|---|---|
| 1、2、4 | 三个工作线程 | 三次 `join`，各自交回 8,450,000 |
| 3 | 主线程自己兜底 | 调 `sum(err.arg)` 得到 8,450,000 |
| 合计 | 四块不重不漏各算一遍 | 33,800,000，`fallback=1` |

这里要特别区分两种“失败”：`spawn` 返回 `.Err` 说明线程根本没起成功，任务一行都没跑过，本地直接重算安全得很；要是线程已经启动、业务代码跑了一半才失败，那应该让工作函数返回[第 10 章](../10-option-result/)的 `Result`，等 `join` 之后再处理——可别把已经运行过的任务当作创建失败随便重跑。

另外，[测试文件](thread_tests.blood)不仅测了 `.Denied`，还逐一核对了退回向量的每个元素——光核对总和的话，两条成绩换了顺序可抓不出来。

## 比较一到八个线程

```sh
blood run --release -- bench
```

### 先检查有没有漏算

一百万条数据还是 `0` 到 `99` 循环一万遍，标准答案依然是 **33,800,000**。

拆分数据时有个老坑：直接写 `n / workers` 会把余数丢掉！试着把 103 条数据分给 4 个线程，可以先在草稿纸上划一划每块的起止位置，再对照 [scores.blood](scores.blood) 里的 `batches`：

| 块 | 原始下标（含两端） | 长度 | 包含的分数 |
|---|---|---:|---|
| 1 | 0–25 | 26 | 0 到 25 |
| 2 | 26–51 | 26 | 26 到 51 |
| 3 | 52–77 | 26 | 52 到 77 |
| 4 | 78–102 | 25 | 78 到 99，再接 0、1、2 |

余数 3 会依次分给前三块，所以前三块各多拿 1 条。而且生成每块时必须写 `(start + j) % 100`；要是手滑写成 `j % 100`，每一块都会傻傻地从 0 重新数起——偏偏一百万除以 `1, 2, 4, 8` 得到的块长全都是 `100` 的整数倍，四组百万级大样本居然全都能蒙混过关！不信你可以故意改错一下跑 `blood test`，看看哪个小样本测试第一时间把它揪出来（记得改完还原）。

### 明确计时范围

[benchmark.blood](benchmark.blood) 打印的 `workers` 只统计新建的工作线程数：`0` 代表主线程单枪匹马直接算，`1` 代表主线程新拉起 1 条工作线程并等它交回全部结果——注意，这两个档位实际干活的都只有 1 条线程。

- **计时前**：先把各块各自拥有的向量造好（实际业务里如果起点是一个现成大数组，还得另算切分或复制的成本）。
- **计时内**：把消费输入、拉起线程、计算、等待、汇总以及释放输入全都包进来（主线程基线 `0` 也同样消费输入，所有档位共用同一个 `sum`）。
- **计时后**：校验总和等于 `33800000` 且 `fallback == 0`。每档先预热 5 轮、正式测 20 轮，每轮轮换出场顺序，最后排序取中间两次的平均值（单位是纳秒）。

### 本机实测

测试环境：macOS 15.7.4、arm64、Blood 0.0.23。对同一个 Release 可执行文件连跑三次，下表是每次把 `median_ns` 除以一百万后保留三位小数的结果：

| 新建工作线程 | 第一次 ms | 第二次 ms | 第三次 ms |
|---:|---:|---:|---:|
| 0（主线程直接算） | 0.655 | 0.651 | 0.667 |
| 1 | 0.663 | 0.637 | 0.634 |
| 2 | 0.497 | 0.511 | 0.490 |
| 4 | 0.420 | 0.448 | 0.435 |
| 8 | 0.377 | 0.355 | 0.318 |

拿第二次实测来看，`0.651 ÷ 0.355 ≈ 1.83`——在这台机器上，8 个工作线程把耗时压低了约 45%。之所以没到 8 倍加速，是因为创建和回收线程本身要花时间、多核心还会抢内存带宽、主线程也得汇总，光看这张表还分不出哪一项拖得最狠。

再瞄一眼 `0` 和 `1` 两行：第一轮新建线程稍微慢了一点，后两轮反而稍微快了点。因为两者实际都在用一条线程算分，系统调度和 CPU 缓存波动轻易就能盖过差异，千万别拿这两行的差值当成精确的“线程启动成本”。此外，[第 13 章](../13-lazy/)是复用同一个输入向量，而这里的计时把释放输入也算进去了，跨章对比数字时记得把这一点记在心里。

## Java 和 Rust 对照

```sh
./compare/run.sh
```

这个脚本会实际编译运行 [Blood](scores.blood)、[Java](compare/Grades.java) 和 [Rust](compare/grades.rs) 三个版本，逐行核对下面四组结果（三版都用独立数据块，先全部启动再统一等待；这里只对齐结果，不做跨语言跑分）：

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

等所有线程都启动完，再对每一组执行下面两步：

```java
thread.join();
total += task.get();
```

Java 里职责分成了两半：[Thread.join()](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/java/lang/Thread.html#join()) 只管等线程退出（返回 `void`），而 [FutureTask.get()](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/java/util/concurrent/FutureTask.html#get()) 才负责拿回返回值（其实只要结果的话，单调 `get()` 也会顺便等完，拆开写方便看清各自分工）。

这里还要留神一个坑：Java Lambda 捕获的是数组引用，虽说局部变量 `chunk` 得是 final 或事实不可变，可数组里面的元素依然能改。哪怕主线程在启动后手滑写一句 `chunk[0] = 0`，照样能编过，运行时就会和工作线程撞出数据竞争——所以示例里每轮专门新建数组，交出去后主线程绝对不再碰。

### Rust · 闭包取得向量，句柄可以被丢弃

```rust
let handle = thread::Builder::new()
    .spawn(move || sum(&chunk))
    .expect("创建线程失败");
```

`move` 让闭包直接接管了 `Vec<u64>`，里面的 `&chunk` 再借给 `sum`。对比一下：Rust 是靠闭包捕获把向量带过去的，Blood 则是把向量当成 `spawn` 的显式参数传过去的。

至于失败路径，[Rust 的 Builder::spawn](https://doc.rust-lang.org/std/thread/struct.Builder.html#method.spawn) 创建失败只返回 `io::Error`，并没有直接附带把闭包里的向量退回来的字段，所以示例用 `expect` 报错退出。成功时调用 [JoinHandle::join](https://doc.rust-lang.org/std/thread/struct.JoinHandle.html#method.join) 消费句柄并拿到 `Result`（还能区分正常返回还是子线程 panic）。另外在 Rust 里，就算把 `JoinHandle` 直接丢掉也能编过——线程只是变成后台分离状态，代价是再也没法等它或拿结果了。

### Blood · 创建失败与成功各有一条所有权路径

| 对比维度 | Java 17 示例 | Rust 示例 | Blood 0.0.23 示例 |
|---|---|---|---|
| 启动后主线程还能读原变量吗？ | 能读，全靠程序员自律别乱改 | 向量已移进闭包，主线程不能再碰 | 向量已作为参数移交，主线程不能再碰 |
| 谁来把关跨线程安全？ | 本例靠各自独占数组的约定 | 编译器检查 `Send` 和生命周期等约束 | 编译器检查参数和返回值的 `Portable` 等约束 |
| 等待后拿到什么？ | `join` 返回 `void`，`get` 取返回值 | `join` 返回 `Result` | `join` 直接返回工作函数的返回值 |
| 能把句柄顺手扔掉吗？ | 可以不调 `join` | 可以，线程会分离 | 正常路径上必须消费或转交，漏了编不过 |
| 线程创建失败怎么办？ | 示例让异常往外抛 | 示例直接 `expect` 停下 | 从 `err.arg` 把数据拿回来，主线程自己算 |

### 再看第 8 章的两个下载请求

回头对照一下[第 8 章的并发下载](../08-download/main.blood)：那里用的是 `std.tasks.PoolTasks` 和 `http.Client.Reactor`。`execute_all(requests.view_of(), 2)` 里的那个 `2`，限制的是“同时在途的请求数量”，可别误以为它开了两条操作系统线程——第一个请求在傻等网络回包时，另一个请求就能顺便推进。

而这一章的 `parallel(batches(1000000, 2))` 是实打实去申请两条专用线程。两块成绩都需要实打实的 CPU 算力，只有系统真把它们调度到不同核心上同时开算，才会同时跑起来。前者解决的是“等 I/O 的时候别干耗着”，后者解决的是“怎么让纯计算早点干完”。

## 源码和练习

[入口](main.blood) · [分块与求和](scores.blood) · [六个测试](thread_tests.blood) · [基准](benchmark.blood)

1. **把向量再带回来**：把 [move.fixed](labs/move.fixed) 拷到一个独立练习包里，改让闭包把传入的向量原封不动作为返回值交回来；用新变量接住 `join` 的结果，验证第 2 项确实是 `60`。想一想：原来的 `scores` 变量这时候能重新使用吗？
2. **故意写成假并发**：把 `parallel` 的 `.Ok` 分支改成当场 `join` 并累加，删掉 `handles` 列表和后面的等待循环。先跑 `blood test`，再测 Release 耗时——答案一样，能说明发生了并行吗？
3. **把任务缩成 100 倍小**：只改 `benchmark.blood`（不动三语言对照的百万项输入），把基准输入改成 `10,000` 项，同步更新输出标签和预期总和 `338,000`。跑完看看这回哪一档最快？再恢复成一百万项，感受一下线程调度开销和计算规模之间的拉锯。

如果想直接翻看本机安装的线程 API 和约束定义，在本章目录运行下面几条命令即可：

```sh
blood show std.sys.Thread
blood show std.sys.Thread.spawn
blood show std.sys.Thread.join
blood show std.sys.Thread.SpawnError
blood show std.sys.Threads.Denied
```
