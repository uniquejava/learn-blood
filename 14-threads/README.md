# 14 · 多线程求和

[目录](../README.md#章节目录) · [上一章](../13-lazy/) · [动手练习](#动手练习) · [下一章](../15-pool/)

上一章用一百万项成绩比较了四种求和方法。分数从 0 到 99 循环，每项达到 60 分就加 5 分计入总和。要算总分，全部一百万项都得读，但不必由同一个线程读完。

把成绩分成几块，分别求和再相加，结果仍然是 33,800,000。不同的块可以交给不同的线程同时计算。下面是程序分别用 1、2、4、8 个工作线程算出的总分。

```text
workers=1 sum=33800000
workers=2 sum=33800000
workers=4 sum=33800000
workers=8 sum=33800000
```

## 分开算，再相加

每一块都可以用同一个函数求和。`sum` 借用一块成绩，只更新自己的局部变量 `total`。用 `[59, 60, 90]` 验证，59 被略过，另外两项变成 65 和 95，合计 160。即使某一块是空的，也可以把它的和 0 照常加到总和里。

```rust
@inline(never)
priv fn sum(scores: Vec<u64>) -> u64 {
    let total: u64 = 0
    for score in scores {
        if score >= 60 { total += score + 5 }
    }
    total
}
```

为了比较串行和并行求和的耗时，`@inline(never)` 要求编译器保留对 `sum` 的调用，避免把它的函数体直接展开到某一处调用点。计算规则本身与这个属性无关。

这里把生成输入和分块合在了一起。`batches(n, workers)` 直接生成 `workers` 个向量，拼起来应当与一次生成的 `n` 项成绩完全相同。因此要用全局位置 `start + j` 来算分数，其中 `start` 是这一块在原表里的起始下标，`j` 是块内的下标。若改成 `j % 100`，每块都会从 0 分重新开始，除非块边界刚好是在第 100 项的倍数处，否则这已经是另一份成绩表了。

```rust
priv fn batches(n: u64, workers: u64) -> Vec<Vec<u64>> {
    assert workers > 0
    let chunks: Vec<Vec<u64>> = []
    let start: u64 = 0
    for i in 0..workers {
        let size = n / workers + (if i < n % workers { 1 } else { 0 })
        let chunk = Vec.with_capacity<u64>(size)
        for j in 0..size { chunk.push((start + j) % 100) }
        chunks.push(move chunk)
        start += size
    }
    chunks
}
```

103 项分 4 块，整除得到 25，余下 3 项各给前三块一项，长度就是 26、26、26、25。创建块时用 `Vec.with_capacity` 预留空间，填好后用 `move chunk` 把整块交给外层列表。以第二块为例，它在原表中的起点是 26，所以第一项是 26 分，接着是 27、28。

## 把一块成绩交给线程

先把 `[59, 60, 90]` 交给一个工作线程。创建线程和取回小计是两件事。`spawn` 成功时先给出一个句柄，主线程稍后用它调用 `join`，才拿到那一块的和。下面这段代码放在声明了 `needs { std.sys.Threads }` 和 `fails { std.sys.IoError }` 的函数里。

```rust
let chunk: Vec<u64> = [59, 60, 90]
let handle = match std.sys.Thread.spawn(move chunk, { move scores => sum(scores) }) {
    .Ok(thread) => thread,
    .Err(err) => fail err.error,
}
let total = std.sys.Thread.join(move handle)
```

`spawn` 的第一个参数是要交过去的数据。第二个参数是线程要执行的闭包。这里有两处 `move`，调用处的 `move chunk` 把向量所有权交出去，闭包声明里的 `move scores` 则让线程里的参数接收这份所有权。闭包只把它借给 `sum`，返回一个 `u64`。编译器用 `std.Portable` 检查传入的类型和返回类型能否跨线程。调用 `spawn` 的函数需要 `std.sys.Threads` 服务。

Java 的 `Thread.join()` 等线程退出，计算结果往往还要从 `FutureTask.get()` 取。这里的句柄是 `Thread<u64>`，`join(move handle)` 等待结束后直接返回 160，同时消费句柄。这样的句柄叫作线性值。`move` 可以把它交给别的函数，但最终得有一处消费它，而且只能消费一次。在线程已启动的正常路径上，如果忘了处理句柄，编译器会报 `linear_not_consumed`。

还有另一条路径。系统拒绝创建线程时，`spawn` 返回 `.Err(err)`。这段小程序用 `fail err.error` 把原因作为 `std.sys.IoError` 传出去。要是已经启动了几个线程，后面有一个没能启动，直接退出就拿不到前面的结果了。我们还可以把这一块留给主线程算。虽然调用时已经写了 `move chunk`，启动失败时 `spawn` 会通过 `err.arg` 把原向量还回来。

## 先启动各块，再收结果

假定前两块是 A 和 B。若启动 A 后马上 `join`，B 得等 A 算完才有机会开始。把两个句柄都留下来，再按顺序取回结果，两块计算就有机会重叠。B 可能先完成，即使收结果时先等的是 A。

```rust
@derive(Copy)
priv struct Report { total: u64, fallback: u64 }

priv fn parallel(move chunks: Vec<Vec<u64>>) -> Report needs { std.sys.Threads } {
    let handles: Vec<std.sys.Thread<u64>> = []
    let total: u64 = 0
    let fallback: u64 = 0
    for chunk in move chunks {
        match std.sys.Thread.spawn(move chunk, { move scores => sum(scores) }) {
            .Ok(handle) => handles.push(move handle),
            .Err(err) => {
                total += sum(err.arg)
                fallback += 1
            },
        }
    }
    for handle in move handles {
        total += std.sys.Thread.join(move handle)
    }
    Report { total, fallback }
}
```

`for chunk in move chunks` 按块取走所有权，循环中才能把这一块交给 `spawn`。成功的句柄被移动进 `handles`，最后用同样的方式取出，再逐个交给 `join`。返回的 `Report` 只有两个整数，`@derive(Copy)` 让这个汇总值也可以按值复制。

如果第二块启动失败，`sum(err.arg)` 在主线程算第二块，已启动的第一块仍可继续计算。主线程将本地计算的小计和收回的小计相加，每块只算一次。`fallback` 记下有多少块改由主线程计算，包括失败后在本地处理的空块。

测试不用耗尽系统线程就能走到失败分支。把线程服务换成 `std.sys.Threads.Denied`，每次创建都会被拒绝。

```rust
provide { std.sys.Threads.Denied } {
    let report = parallel(batches(1000000, 4))
    assert report.total == 33800000 && report.fallback == 4
}
```

四块都在主线程算完，所以总和保持不变，回退次数为 4。换回系统的线程服务，工作线程就有机会在多个 CPU 核心上同时求和。至于省下的计算时间够不够抵消线程创建的成本，还得实际测量。

## 多建几条线程值不值

`bench` 模式先生成向量，再计时。计时包含启动线程、求和、等待、汇总和释放向量。如果原始数据已经存在一张大表里，还需要单独考虑切分的成本。`workers=0` 时由主线程直接求和，释放输入也算在计时内。`workers=1` 时只开一条工作线程，由它做完全部计算。测量结束后还要检查总和正确且 `fallback == 0`，否则有些块是主线程代算的，测出的就不是指定线程数下的耗时。

在 macOS 15.7.4 arm64 上，用[课程指定的 Blood 版本](../README.md#快速上手)运行 Release 构建。每次运行时，各档轮换执行顺序，预热 5 轮，再记录 20 轮，程序输出每档的耗时中位数。为减小调度波动的影响，一共运行了 5 次。每档得到 5 个数，按从小到大排列，表中取第 3 个。

| 新建工作线程 | 中位耗时（ns） |
|---:|---:|
| 0，主线程直接计算 | 658,646 |
| 1 | 625,937 |
| 2 | 494,416 |
| 4 | 423,312 |
| 8 | 378,874 |

只开一条工作线程，求和仍由一条线程完成。尽管还要启动和等待它，这一档的中位耗时却比主线程直接计算少了约 33 微秒。单凭这两个数，无法分离出启动线程的开销。分给 8 条线程时，中位耗时比主线程直接计算低约 42%，但 5 次运行中有 1 次是 4 条线程更快。线程调度和机器负载都会影响结果，不能把 8 当成固定的最佳线程数。第 15 章会把同一百万项切成 64 块，看看工作线程能否复用。

## 动手练习

`Thread.spawn` 需要原生线程，本章运行和实测用原生后端。先从仓库根目录进入[练习包](starter/)确认起点。

```sh
cd 14-threads/starter
blood check
blood test --list
blood test --tag step1
```

静态检查应成功，测试列表有 7 条。最后一条命令选中 3 条，目前 `sum` 和 `batches` 只返回占位值，所以 3 条都失败。

| 位置 | 任务 | 验证 |
|---|---|---|
| [scores.blood](starter/scores.blood) · 步骤 1 | 完成 `sum` 和 `batches`。留意无法整除的情况，以及 2 条成绩分成 4 块时最后两块为空 | `blood test --tag step1`，3 条通过 |
| [scores.blood](starter/scores.blood) · 步骤 2 | 完成 `parallel`，失败时在当前线程处理退回的向量，最后取完已启动线程的结果 | `blood test --tag step2`，4 条通过 |
| [main.blood](starter/main.blood) · 步骤 3 | 补全 `demo`、`denied` 和 `compare`，使用已有的模式分发和 `benchmark` | 运行下面四条命令 |

```sh
blood run
blood run -- denied
blood run --release -- compare
blood run --release -- bench
```

默认模式先用一次整数运算单独验证 `spawn` 和 `join`。把向量换成 `21u64`，闭包换成 `{ move x => x * 2 }`，输出 `21 × 2 = 42`，再用 `parallel` 计算一小块，输出 `sum=160 fallback=0`。拒绝模式应输出 `sum=33800000 fallback=4`。对照模式给出开头的四行，基准模式另外列出 0、1、2、4、8 档的中位耗时。

```sh
blood test
blood check
blood lint main.blood
blood lint scores.blood
blood lint benchmark.blood
blood lint thread_tests.blood
blood build
```

确认 7 条测试和其他检查都成功。对照参考实现时，只需比较 `diff -u scores.blood ../solution/scores.blood` 和 `diff -u main.blood ../solution/main.blood`。

### 看编译器怎样处理遗漏的句柄和已经转走的值

在章目录运行 [lab.sh](lab.sh)。脚本在临时目录检查错误版，再检查并运行修正版。

```sh
cd ..
./lab.sh
```

也可以用 `./lab.sh join` 或 `./lab.sh move` 单跑一项。[join.bad](labs/join.bad) 在拿到句柄后离开函数，触发 `linear_not_consumed`。[修正版](labs/join.fixed) 用 `join` 取得 42，消费掉句柄。

[move.bad](labs/move.bad) 在线程启动后又用 `scores.len()`，触发 `use_after_move`。[修正版](labs/move.fixed) 在移交向量前先记下长度。可以在临时练习包里再改一步，让闭包返回收到的向量，给 `join` 取回的值另起名字，再断言新向量的第二项是 60。旧变量已经在 `spawn` 时转走，归还的是一个可重新绑定的返回值。

### 对照 Java 和 Rust

在章目录执行 [compare/run.sh](compare/run.sh)。它需要 JDK 17 和支持 Rust 2021 的编译器，比较三种语言输出的四档求和结果。默认运行参考包，加参数 `starter` 可以改跑刚写完的版本。

```sh
./compare/run.sh
./compare/run.sh starter
```

[Java 示例](compare/Grades.java)把每块数组交给独立的 `FutureTask`，通过 `get()` 取计算结果。线程启动后，提交方依然持有数组引用。代码靠约定确保两边不会同时写同一个数组。[Rust 示例](compare/grades.rs)用 `move` 闭包接收向量。Rust 允许丢弃 `JoinHandle` 让线程独立运行，Blood 在这里要求交代每个句柄的去向。

### 用两次改动分清正确性和耗时

先把 `parallel` 改成每次启动后立即等待，保留失败时的本地计算。重新跑测试，结果仍应正确，再用 `blood run --release -- bench` 观察耗时。随后恢复原来的等待位置，将基准输入改为 10,000 项，并把校验和输出中的总和同步改成 338000。数据变少后，哪一档耗时最低？

[上一章 · 用迭代器查成绩](../13-lazy/) · [目录](../README.md#章节目录) · [下一章 · 任务池与结构化并发](../15-pool/)
