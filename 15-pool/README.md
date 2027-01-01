# 15 · 任务池与结构化并发

[目录](../README.md#章节目录) · [上一章](../14-threads/) · [动手练习](#动手练习) · [下一章](../16-io-concurrency/)

上一章把一百万项成绩分成 8 块，每块交给一个新线程。假如再细分成 64 块，每个线程就只需检查 15,625 项。求和所用的时间已经很短，创建和回收线程的开销还能忽略吗？

把每一块的求和任务交给线程池，就可以复用已有的工作线程。一个线程算完一块，还能接着处理下一块。下面的三种写法都用同一组成绩，第三种还限制了同时处理的块数。

```text
scope chunks=64 sum=33800000
par_map chunks=64 sum=33800000
bounded max=4 chunks=64 sum=33800000
```

## 子任务能借用外层的成绩表吗？

`sum` 只读成绩表，把每个及格分数加 5 后计入总和。上一章却要用 `move` 把整块成绩交给原生线程。假如只借给线程读，在它读完之前，谁能保证这张表还在？

这里可以把子任务的生存期限制在 `sum_scope` 的一次调用内。用 `scope` 把启动任务和收集结果的代码放在一起，离开这段代码时，子任务一定都已结束。这样，函数借来的成绩表也就可以再借给子任务。

```rust
priv fn sum_scope(chunks: Vec<Vec<u64>>) -> u64 needs { std.tasks.Tasks } {
    scope {
        let tasks: Vec<std.tasks.Task<u64, std.tasks.NoError>> = []
        for i in 0..chunks.len() {
            let t = fork { sum(chunks[i]) }
            tasks.push(move t)
        }
        let total: u64 = 0
        for t in move tasks {
            total += std.tasks.Task.join_ok(move t)
        }
        total
    }
}
```

这种让子任务在所属代码块结束前全部退出的组织方式叫作**结构化并发**。`fork { sum(chunks[i]) }` 把第 `i` 块的计算交给调度器，返回一个任务句柄。把句柄放进 `tasks` 后继续提交下一块，等全部提交完再取小计，和上章把等待移到第二个循环里的做法一样。

句柄的类型 `Task<u64, std.tasks.NoError>` 写出了返回值和错误类型。这里的 `sum` 没有 `fails`，所以 `fork` 的任务用 `NoError` 标记，`join_ok` 直接取回数值。任务有失败类型时改用 `Task.join`，由调用方处理返回的 `Result`。两种等待方法都会消费句柄。即使 `scope` 会等子任务结束，编译器也仍要求持有者处理线性的 `Task`。例如，可以等待并取得结果，也可以把句柄交给 `Task.cancel` 明确取消，离开 `scope` 时仍会等待任务退出。

`sum_scope` 的 `needs { std.tasks.Tasks }` 要求调用环境提供任务调度。程序入口用 `provide { std.tasks.PoolTasks }` 选中进程的线程池。在这个作用域中，64 次 `fork` 提交的任务可以复用同一组工作线程。入口用 `Tasks.width()` 查询调度器允许多少个任务同时执行代码，这个数称为任务池的宽度。本机读到的宽度是 12。即使 64 个任务都已提交，也只会有一部分同时计算。

如果求和依赖某一块恰好先算完，就说明程序有问题。测试还用 `std.tasks.Tasks.Deterministic` 换掉线程池，让调度顺序可以复现，再核对同一套算法的总和。

## 按输入顺序收集小计

这里的子任务只有输入不同，执行的都是同一个 `sum`。`par_map` 能把提交和收集写在一次调用里。

```rust
priv fn sum_par_map(chunks: Vec<Vec<u64>>) -> u64 needs { std.tasks.Tasks } {
    let partials = std.tasks.par_map(chunks.view_of(), { chunk => sum(chunk) })
    let total: u64 = 0
    for partial in partials { total += partial }
    total
}
```

`chunks.view_of()` 借出的是只读切片。Blood 把切片分成几段交给调度器，池的宽度用于分工，调用线程也会参与计算。即使后面的块先算完，返回的 `Vec<u64>` 中第 0 项仍是第 0 块的小计，依此类推。Java 的 `ExecutorService.invokeAll` 也按任务列表的顺序返回结果句柄。这里拿到的已经是小计列表，可以直接相加。

求总和本身不要求小计有序。但如果还要汇报每块的成绩分布，保留顺序就能用小计的位置去找对应的块。在这个例子里，`par_map` 省下的主要是手写任务列表和取结果的循环。

## 给这次计算单独设上限

假设任务池允许 12 个任务并行执行，但程序还要处理别的工作。我们希望算完所有 64 块，同时最多只算 4 块。

```rust
priv fn sum_bounded(chunks: Vec<Vec<u64>>, max_concurrency: u64) -> u64 needs { std.tasks.Tasks } {
    let partials = std.tasks.for_n_bounded(chunks.len(), max_concurrency, { i => sum(chunks[i]) })
    let total: u64 = 0
    for partial in partials { total += partial }
    total
}
```

`for_n_bounded` 接受运行时给出的正整数上限。上限为 4 时，它安排最多四个工作任务，完成一块后再认领下一块。返回值仍按索引排列。空输入则得到空列表，本例最后返回 0。若要自己在 `scope` 里提交，又能事先确定限额，可以写 `scope(max_concurrency = 4)`。这里的 4 必须是整数字面量，函数参数或配置值可以交给 `for_n_bounded`。

三种任务池写法都只借用 `chunks`。因此对照程序可以在同一份向量上依次算三遍，得到开头三个相同的总分。

## 再算一次 64 块需要多久

基准把串行、每块尝试启动原生线程、手写 `scope` 和 `par_map` 放在同一轮里。当原生线程创建失败时，沿用第 14 章的做法在主线程代算。这里的基准只验证总和，输出中没有回退计数。每种方法都从 64 块、合计一百万项的输入开始。计时之前准备输入，计时之内执行求和和释放输入。这组基准没有测量并发上限为 4 的版本。

在 macOS 15.7.4 arm64 上，用[课程指定的 Blood 版本](../README.md#快速上手)运行 Release 构建，池宽度为 12。每次运行时，四种方法轮换执行顺序，各预热 5 轮、记录 20 轮。程序输出每种方法的耗时中位数。共运行 5 次，把每种方法的 5 个结果从小到大排列，表中取第 3 个。

| 方案 | 中位耗时（ns） |
|---|---:|
| `serial`，串行求和 | 621,500 |
| `threads64`，每块尝试新建线程 | 848,229 |
| `pool_scope`，逐块提交任务 | 193,708 |
| `pool_par_map`，并行映射 | 196,229 |

每块只有 15,625 项。每块尝试新建一条线程，总耗时约为串行的 1.36 倍。复用工作线程后，`pool_scope` 和 `pool_par_map` 的耗时分别比串行低约 69% 和 68%。两种任务池写法的中位耗时只差约 2.5 微秒，5 次运行中各有胜负。

选择接口时，先看工作是否适合用同一个函数映射到每块。如果还要安排不同的子任务或决定何时取回某个结果，保留 `scope` 和显式句柄更便于表达。

## 动手练习

从仓库根目录进入[练习包](starter/)。分块、单块求和、串行与原生线程参照都已写好。

```sh
cd 15-pool/starter
blood check
blood test --list
blood test --tag step1
```

静态检查应成功，列表上有 8 条测试。最后一条命令选中 4 条。起点里的 `sum_scope` 总是返回 0，所以空输入通过，其余 3 条失败。

| 位置 | 任务 | 验证 |
|---|---|---|
| [scores.blood](starter/scores.blood) · 步骤 1 | 完成 `sum_scope`。先按块派发，再消费每个句柄 | `blood test --tag step1`，4 条通过 |
| [scores.blood](starter/scores.blood) · 步骤 2 | 完成 `sum_par_map` 与 `sum_bounded`。并发上限为 1、4、64 时都要处理每块 | `blood test --tag step2`，4 条通过 |
| [main.blood](starter/main.blood) · 步骤 3 | 用同一份分块输入补全 `demo` 和 `compare`，保留已有的任务池装配和模式分发 | 运行下面三条命令 |

```sh
blood run
blood run --release -- compare
blood run --release -- bench
```

默认模式先输出本机池宽，再用 1,000 条成绩验证三个求和结果都是 `33800`。对照模式用一百万条成绩输出开头三行。基准模式打印对应的四个耗时。

```sh
blood test
blood check
blood lint main.blood
blood lint scores.blood
blood lint benchmark.blood
blood lint pool_tests.blood
blood build
```

完成后应有 8 条测试通过。对照参考实现时，在当前目录运行 `diff -u scores.blood ../solution/scores.blood` 和 `diff -u main.blood ../solution/main.blood`。

### scope 会等，为什么还要处理句柄

回到章目录，运行 [lab.sh](lab.sh)。脚本在临时目录检查错误版，再检查并运行修正版。

```sh
cd ..
./lab.sh
```

[第一版](labs/task_join.bad) 在 `scope` 里启动计算后，把句柄 `t` 留在变量里，触发 `linear_not_consumed`。[修正版](labs/task_join.fixed) 调用 `Task.join_ok(move t)` 并断言结果为 42。等待子任务退出和消费一个代表子任务的值，是两个各自要满足的条件。

### 核对 Java 与 Rust 的求和结果

在章目录运行对照脚本。它需要 JDK 17 和支持 Rust 2021 的编译器，也可以加 `starter` 参数选择练习版。

```sh
./compare/run.sh
./compare/run.sh starter
```

[Java 示例](compare/Pool.java)在一个 `ForkJoinPool` 上逐个提交任务或统一 `invokeAll`，限四路时另外创建固定大小的线程池。它在 `finally` 里关闭两个执行器。[Rust 示例](compare/pool.rs)用 `thread::scope` 保证线程借用的切片活得够久，给固定数量的线程分段，或让它们从共享计数器认领下一块。脚本逐行核对总和，三种程序各自的调度机制由对应的源码说明。

### 改变任务粒度

在临时练习包里把 [benchmark.blood](starter/benchmark.blood) 的 64 块改成 512 块，同步改输出中的块数，保持总项数和总分不变。再次计时，比较线程创建开销随块数增加的变化。若遇到线程创建回退，单看总分看不出来，可以给原生线程版加上第 14 章的回退计数。

还可以让第 0 块占据一半数据，把其余数据均分给后续块。用 `blood show --docs std.tasks.par_map_dynamic` 查阅动态调度的接口，比较固定分段和动态领取任务时，剩下的小块分别由谁来算。无论怎样调度，第 0 块仍由一个任务独自算完。要缩短它的计算时间，还得把它继续拆开。

[上一章 · 多线程求和](../14-threads/) · [目录](../README.md#章节目录) · [下一章 · 等待网络时谁占着线程](../16-io-concurrency/)
