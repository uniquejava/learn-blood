# 14 · 启动线程并取回结果

[目录](../README.md#章节目录) · [上一章](../13-lazy/) · [练习起点](starter/) · [参考答案](solution/) · [路线图](../ROADMAP.md)

这一章我们用“把一百万条成绩拆给多个线程计算”为例，讲清楚 Blood 的原生线程：核心只有两个函数——`Thread.spawn` 负责启动子线程，`Thread.join` 等它跑完并把结果带回来。你还会亲眼看到 Blood 在并发上的两个独门保护：线程句柄是**绝对不能忘记消费的线性值**，而当线程万一创建失败时，交出去的数据还能通过错误值完整退回来由主线程兜底。

（需要原生构建环境；Wasm 和 Blood VM 暂不支持 `Thread.spawn`。）

## 先看成品效果

默认 `demo` 模式会先用子线程算一个热身乘法 `21 × 2`，再用工作线程把 `[59, 60, 90]` 按[第 13 章](../13-lazy/)的规则（及格分数加 5 分）求和：

```text
21 × 2 = 42
sum=160 fallback=0
```

其中 `59` 被跳过，`60` 和 `90` 变成 `65` 和 `95` 合计 `160`；`fallback=0` 表示没有任何一块退回给主线程代算。

另外三种内置模式还可以演示“线程创建被拒时的兜底”、“一到八个工作线程结果校验”以及“百万条成绩的多核加速实测”：

```sh
cd 14-threads/solution
blood run
blood run -- denied
blood run --release -- compare
blood run --release -- bench
```

体验完成品记得回到 `14-threads/`，我们从 `starter/` 起步，分 3 步把多线程求和与兜底逻辑亲手写出来。

---

## 准备工作：认识目录结构并确认起点

打开 [14-threads/](.) 目录，看看这一章的完整文件布局：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson14`、入口 `lesson14.main` 和工具链版本 `0.0.23`。
- [starter/scores.blood](starter/scores.blood)：并发计算模块，**已经提前为你保留好了 `@derive(Copy) priv struct Report { total: u64, fallback: u64 }`**，留出了 Step 1（`sum`、`batches`）和 Step 2（`parallel`）的 `TODO`。
- [starter/main.blood](starter/main.blood)：主程序入口，**已经保留好了 `main()` 模式分发器（调度 `demo`、`denied`、`compare`、`bench` 四种模式）**，留出了 Step 3 要实现的 `demo`、`denied` 和 `compare`。
- [starter/benchmark.blood](starter/benchmark.blood)：**已经完整保留好的基准测量模块**（包含 `serial` 基线、预热 5 轮、测 20 轮与轮换测量顺序）。
- [starter/thread_tests.blood](starter/thread_tests.blood)：独立测试文件，包含 7 条按步骤打好 `@tag` 的单元测试。
- [lab.sh](lab.sh) 与 [labs/](labs/)：两个专门演示线性句柄遗漏 `join` 和跨线程 `use_after_move` 的编译错误实验。
- [compare/](compare/)：[Grades.java](compare/Grades.java)、[grades.rs](compare/grades.rs) 与三语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 14-threads/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 7 条分步测试：

- `@tag("step1")`：`sum filters passing scores and adds five`、`uneven chunks preserve the order across a wrap`、`workers can outnumber scores`
- `@tag("step2")`：`a worker returns the adjusted sum including the boundary`、`a rejected spawn returns the original vector`、`the caller handles every denied batch exactly once`、`uneven parallel and serial sums agree`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `scores.blood` 实现 `sum` 和 `batches`——先保证单块计算与分片不重不漏

拆分数据时有个经典老坑：直接写 `n / workers` 会把余数丢掉！试着把 103 条数据分给 4 个线程，余数 `3` 会依次分给前三块，所以前三块各多拿 1 条：

| 块 | 原始下标（含两端） | 长度 | 包含的分数 |
|---|---|---:|---|
| 1 | 0–25 | 26 | 0 到 25 |
| 2 | 26–51 | 26 | 26 到 51 |
| 3 | 52–77 | 26 | 52 到 77 |
| 4 | 78–102 | 25 | 78 到 99，再接 0、1、2 |

而且生成每块时必须写 `(start + j) % 100`；要是手滑写成 `j % 100`，每一块都会从 `0` 重新数起——偏偏 `1,000,000` 除以 `1, 2, 4, 8` 得到的块长全都是 `100` 的整数倍，四组百万级大样本居然全都能蒙混过关！所以小样本的跨周期分片测试非常关键。

### 改哪里

打开 [starter/scores.blood](starter/scores.blood)，找到带 `// TODO(Step 1)` 注释的 `sum` 和 `batches` 函数。

### 写什么

补全 `sum` 和 `batches`：

```rust
// 第 13 章的同一道题。块与块之间没有共享的计数器。
@inline(never)
priv fn sum(scores: Vec<u64>) -> u64 {
    let total: u64 = 0
    for score in scores {
        if score >= 60 { total += score + 5 }
    }
    total
}

// 直接生成各块，拼起来仍是 0, 1, ..., 99, 0, ...。
// 不能整除时，把多出的成绩依次分给前几块。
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

### 为什么这样写

1. **无共享计数器**：`sum` 只借用自己拿到的那一块 `scores: Vec<u64>` 并算出局部和，工作线程之间完全不碰同一个 `total`，从根源上消除了写冲突。
2. **用 `move chunk` 把每块装进外层 `Vec`**：我们在[第 11 章](../11-ownership/)学过，把局部构建好的向量交进外层容器需要显式写 `move chunk`。
3. **工人比数据还多也能处理**：当 `n = 2, workers = 4` 时，`n / workers == 0`、`n % workers == 2`，前两块长度为 `1`，后两块长度为 `0`，不会除以零也不会丢失数据。

### 怎么验证

在 `14-threads/starter` 目录下运行第 1 步的 3 条测试：

```sh
blood test --tag step1
```

预期 3 条测试全部通过：`"sum filters passing scores and adds five"`、`"uneven chunks preserve the order across a wrap"`、`"workers can outnumber scores"`。

---

## Step 2：在 `scores.blood` 实现 `parallel`——并发派发、收集 `join` 与失败取回 `err.arg`

先顺着下面这张图看清所有权是怎么跨线程交接的：

```text
主线程                                  工作线程
拥有 chunk (Vec<u64>)
    │
    ├── spawn(move chunk, …) ────────► 接管 scores
    │                                      │
保存 Thread<u64>                       sum(scores) 只读借用并求和
    │                                      │
    └── join(move handle) ◄──────────── 交回小计 u64
```

如果手里有 A、B 两块数据，`join` 写在哪里直接决定两块算得能不能重叠：

```text
甲    启动 A → 等 A → 启动 B → 等 B   （假并发：串行等待）
乙    启动 A → 启动 B → 等 A → 等 B   （先把所有线程起起来，再逐个 join）
```

### 改哪里

打开 [starter/scores.blood](starter/scores.blood)，在已经保留好的 `Report` 结构体下方找到 `// TODO(Step 2)` 处的 `parallel` 函数。

### 写什么

补全 `parallel`：

```rust
priv fn parallel(move chunks: Vec<Vec<u64>>) -> Report needs { std.sys.Threads } {
    let handles: Vec<std.sys.Thread<u64>> = []
    let total: u64 = 0
    let fallback: u64 = 0
    for chunk in move chunks {
        match std.sys.Thread.spawn(move chunk, { move scores => sum(scores) }) {
            .Ok(handle) => handles.push(move handle),
            .Err(err) => {
                // 创建失败，这一块仍归调用方。其他线程照常运行。
                total += sum(err.arg)
                fallback += 1
            },
        }
    }
    // 先发完所有工作，再逐个取结果。
    for handle in move handles {
        total += std.sys.Thread.join(move handle)
    }
    Report { total, fallback }
}
```

### 为什么这样写

1. **所有权跨线程交接 + `Portable` 约束**：`std.sys.Thread.spawn(move chunk, { move scores => sum(scores) })` 的第一个参数显式把 `chunk` 移交过去，第二个参数是[第 12 章](../12-closures/)学过的闭包——因为数据显式传进来了，闭包完全不需要捕获外层变量。所有跨线程的参数和返回值都必须满足 `std.Portable` 约束。
2. **`Thread<u64>` 是必须消费的线性句柄**：成功启动后得到 `Thread<u64>`，放进 `handles` 里等全部派发完毕再统一用 `for handle in move handles` 逐一 `join(move handle)`。注意：**等待的顺序不代表完成的顺序**（后面的线程完全可能先算完干等着），而 `linear struct` 规矩会强制你在正常离开作用域前必须把每个句柄消费掉。
3. **创建失败时从 `err.arg` 完整取回数据**：假如某几块创建线程失败（`.Err(err)`），`Thread.SpawnError` 不光带有错误原因 `err.error`，还贴心地把刚才移交出去的数据通过 `err.arg` 原封不动退回来！主线程直接调用 `sum(err.arg)` 本地算完并把 `fallback += 1` 就行。
   - **区分两种“失败”**：`spawn` 返回 `.Err` 说明线程根本没起成功，任务一行都没跑过，本地直接重算完全安全；要是线程已经启动、业务代码跑了一半才失败，那应该让工作函数返回[第 10 章](../10-option-result/)的 `Result`，等 `join` 之后再处理，可别把跑了一半的任务随便重跑。

### 怎么验证

运行第 2 步的 4 条测试：

```sh
blood test --tag step2
```

预期 4 条测试全部通过：

- `"a worker returns the adjusted sum including the boundary"`（`provide { std.sys.Threads.Live }` 下 `[59, 60, 100]` 算得 `170`）
- `"a rejected spawn returns the original vector"`（`provide { std.sys.Threads.Denied }` 下验证 `err.error.kind == .Denied` 且退回的 `err.arg` 每个元素顺序分毫不差）
- `"the caller handles every denied batch exactly once"`（3 批全部被拒时 `fallback == 3`、`total == 160`）
- `"uneven parallel and serial sums agree"`（`batches(161, 4)` 算得 `3380 + 65`）

---

## Step 3：在 `main.blood` 实现 `demo`、`denied` 和 `compare`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `demo`、`denied` 和 `compare` 函数（底部的 `main()` 分发器已经帮你写好）。

### 写什么

补全这三个入口模式函数：

```rust
priv fn demo() needs { std.sys.Threads, std.sys.Stdio } fails { std.sys.IoError } {
    let handle = match std.sys.Thread.spawn(21u64, { move x => x * 2 }) {
        .Ok(thread) => thread,
        .Err(err) => fail err.error,
    }
    let answer = std.sys.Thread.join(move handle)
    std.sys.Stdio.write_out("21 × 2 = $answer\n")?

    let scores: Vec<u64> = [59, 60, 90]
    let report = parallel([move scores])
    std.sys.Stdio.write_out("sum=${report.total} fallback=${report.fallback}\n")?
}

priv fn denied() needs { std.sys.Stdio } fails { std.sys.IoError } {
    provide { std.sys.Threads.Denied } {
        let report = parallel(batches(1000000, 4))
        assert report.total == 33800000 && report.fallback == 4
        std.sys.Stdio.write_out("sum=${report.total} fallback=${report.fallback}\n")?
    }
}

priv fn compare() needs { std.sys.Threads, std.sys.Stdio } fails { std.sys.IoError } {
    let counts: Vec<u64> = [1, 2, 4, 8]
    for workers in counts {
        let report = parallel(batches(1000000, workers))
        assert report.fallback == 0 && report.total == 33800000
        std.sys.Stdio.write_out("workers=$workers sum=${report.total}\n")?
    }
}
```

### 为什么这样写

1. **用 `provide` 轻松测试线程创建失败**：`denied` 借用了[第 09 章](../09-injection/)学过的 `provide`——直接给同一份 `parallel` 代码注入 `std.sys.Threads.Denied`，不用真把操作系统线程耗光，就能稳稳演练一百万条分成 4 块全部退回主线程兜底的场景（且 `denied` 自己的签名里甚至不再需要 `needs { std.sys.Threads }`）。
2. **`demo` 里把创建错误转成 `IoError`**：`Thread.spawn(21u64, ...)` 失败时可以把底层原因 `err.error` 直接 `fail` 出去，因为本例中它已经属于 `std.sys.IoError` 通道。

### 怎么验证

在 `14-threads/starter` 目录下依次检查并跑通四种模式：

```sh
blood check
blood run
blood run -- denied
blood run --release -- compare
blood run --release -- bench
```

预期依次输出：

- `blood run`：`21 × 2 = 42` 与 `sum=160 fallback=0`
- `blood run -- denied`：`sum=33800000 fallback=4`
- `blood run --release -- compare`：依次打出 `workers=1`、`2`、`4`、`8` 的 `sum=33800000`
- `blood run --release -- bench`：输出 `N=1000000 sum=33800000 warmup=5 samples=20` 以及 `workers=0,1,2,4,8` 的中位耗时（纳秒）

---

## 比较一到八个线程：百万条成绩的并发实测

来看看 `benchmark.blood` 测量时究竟把哪些成本包了进去（[benchmark.blood](starter/benchmark.blood) 打印的 `workers` 只统计新建的工作线程数：`0` 代表主线程直接算，`1` 代表新拉起 1 条工作线程并等它交回全部结果——这两个档位实际干活的都只有 1 条线程）：

- **计时前**：先把各块各自拥有的向量造好（实际业务里如果起点是一个现成大数组，还得另算切分或复制的成本）。
- **计时内**：把消费输入、拉起线程、计算、等待、汇总以及释放输入全都包进来（主线程基线 `0` 也会消费输入，所有档位共用同一个 `sum`）。
- **计时后**：校验 `report.fallback == 0 && total == 33800000`。每档先预热 5 轮、正式测 20 轮，每轮轮换出场顺序，最后排序取中间两次的平均值（纳秒）。

### 本机实测参考

测试环境：macOS 15.7.4、arm64、Blood 0.0.23。对同一个 Release 可执行文件连跑三次，下表是把 `median_ns` 除以一百万后保留三位小数的值：

| 新建工作线程 | 第一次 ms | 第二次 ms | 第三次 ms |
|---:|---:|---:|---:|
| 0（主线程直接算） | 0.655 | 0.651 | 0.667 |
| 1 | 0.663 | 0.637 | 0.634 |
| 2 | 0.497 | 0.511 | 0.490 |
| 4 | 0.420 | 0.448 | 0.435 |
| 8 | 0.377 | 0.355 | 0.318 |

拿第二次实测来看，`0.651 ÷ 0.355 ≈ 1.83`——8 个工作线程把耗时压低了约 45%。之所以没到 8 倍加速，是因为创建和回收线程本身要花时间、多核心还会抢内存带宽、主线程也得汇总；同时 `0` 和 `1` 档实际都在用一条线程算分，系统调度和 CPU 缓存波动轻易就能盖过差异，不要拿这两行的差值当成精确的“线程启动成本”。此外，[第 13 章](../13-lazy/)复用同一个输入向量，而这里把释放输入也算进了计时区，跨章对比时要留意这个口径差别。

---

## 动手实验：用 `./lab.sh` 看懂 `join` 与 `move` 的编译错误

回到 `14-threads/` 章根目录，运行 [lab.sh](lab.sh) 亲自触发并修好线程相关的两个经典编译错误（脚本会在临时目录校验 `.bad` 是否按预期报错，再检查并运行 `.fixed`，全程不改原文件）：

```sh
cd ..
./lab.sh join
./lab.sh move
# 或一口气跑两个：
./lab.sh
```

1. **实验一 `join`（[labs/join.bad](labs/join.bad) → [labs/join.fixed](labs/join.fixed)）**：
   错误版启动线程拿到 `handle` 后直接结束 `main`，编译器会立刻拒绝：
   ```text
   rejected linear_not_consumed: linear value `handle` must be consumed before scope exit
   ```
   [第 11 章](../11-ownership/)里的普通值离开作用域会自动释放，但 `Thread<T>` 是 `linear struct`（线性结构体）：正常离开作用域前必须**恰好消费一次**（比如交给 `std.sys.Thread.join(move handle)`）。
2. **实验二 `move`（[labs/move.bad](labs/move.bad) → [labs/move.fixed](labs/move.fixed)）**：
   错误版把 `move scores` 交给 `Thread.spawn` 后，又在 `join` 那行写 `scores.len()`，直接触发 `use_after_move`——因为 `join` 只带回闭包的返回值，等再久也不会让旧变量 `scores` 死而复生。修正版在 `move` 之前先把 `let count = scores.len()` 记下来。

---

## 最终验收

回到 `14-threads/starter/` 目录下跑完所有门禁检查：

```sh
cd starter
blood test
blood check
blood lint main.blood
blood lint scores.blood
blood lint benchmark.blood
blood lint thread_tests.blood
blood build
```

7 条测试全部通过、四个 `.blood` 文件 lint 和构建全绿后，回到 `14-threads/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java / Rust 对照

在 `14-threads/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 17+ 和 Rust 2021+），它会把 Blood、Java 和 Rust 三个版本一起编译运行并逐行核对 1、2、4、8 线程的求和数据（这里只对齐结果，不做跨语言跑分）：

```sh
# 用参考答案 solution/ 与 Java、Rust 对照
./compare/run.sh

# 用你自己写好的 starter/ 代码与 Java、Rust 对照
./compare/run.sh starter
```

- **Java · 线程和计算结果是两个对象**：
  ```java
  var task = new FutureTask<>(() -> sum(chunk));
  var thread = new Thread(task);
  thread.start();
  // 全部启动后：
  thread.join();
  total += task.get();
  ```
  Java 里 `Thread.join()` 只管等线程退出（返回 `void`），`FutureTask.get()` 才拿回返回值。而且 Java Lambda 捕获的是数组引用，如果主线程在启动后手滑修改 `chunk[0] = 0`，编译器管不住，运行时就会撞出数据竞争。
- **Rust · 闭包取得向量，句柄可以被丢弃**：
  ```rust
  let handle = thread::Builder::new()
      .spawn(move || sum(&chunk))
      .expect("创建线程失败");
  ```
  Rust 靠 `move ||` 闭包捕获把向量带进线程；`Builder::spawn` 失败只返回 `io::Error`，不直接附带退回向量；且就算把 `JoinHandle` 丢掉不调 `join()` 也能编译通过（线程会变成后台分离状态）。

| 对比维度 | Java 17 示例 | Rust 示例 | Blood 0.0.23 示例 |
|---|---|---|---|
| 启动后主线程还能读原变量吗？ | 能读，全靠程序员自律别乱改 | 向量已移进闭包，主线程不能再碰 | 向量已作为参数移交，主线程不能再碰 |
| 谁来把关跨线程安全？ | 本例靠各自独占数组的约定 | 编译器检查 `Send` 和生命周期等约束 | 编译器检查参数和返回值的 `Portable` 等约束 |
| 等待后拿到什么？ | `join` 返回 `void`，`get` 取返回值 | `join` 返回 `Result` | `join` 直接返回工作函数的返回值 |
| 能把句柄顺手扔掉吗？ | 可以不调 `join` | 可以，线程会分离 | 正常路径上必须消费或转交，漏了编不过 |
| 线程创建失败怎么办？ | 示例让异常往外抛 | 示例直接 `expect` 停下 | 从 `err.arg` 把数据拿回来，主线程自己算 |

### 再看第 08 章的两个下载请求

回头对照一下[第 08 章的并发下载](../08-download/)：那里用的是 `std.tasks.PoolTasks` 和 `http.Client.Reactor`，`execute_all(requests.view_of(), 2)` 限制的是“同时在途的请求数量”——第一个请求在等网络回包时，另一个请求就能顺便推进（解决的是“等 I/O 的时候别干耗着”）。而这一章的 `parallel(batches(1000000, 2))` 是实打实申请两条操作系统线程去跑纯 CPU 计算（解决的是“怎么让纯计算早点干完”）。

---

## 课后挑战

做完主流程后，继续在 `starter/`（或独立练习目录）挑战下面三个练习：

1. **把向量再带回来**：把 `labs/move.fixed` 拷到一个独立临时练习目录（顺便带上 `package.blood`），改让工作闭包把传入的向量原封不动作为返回值交回来；用新变量接住 `join` 的结果，写断言验证第 2 项确实是 `60`。想一想：原来的 `scores` 变量这时候能重新使用吗？
2. **故意写成假并发**：把 `starter/scores.blood` 里 `parallel` 的 `.Ok` 分支改成当场 `join` 并累加，删掉 `handles` 列表和后面的等待循环。先跑 `blood test`，再跑 `blood run --release -- bench` 观察耗时变化——答案一样，能说明发生了并行吗？（测完记得改回先全部 `spawn` 再统一 `join` 的真并发写法。）
3. **把任务缩成 100 倍小**：只改 `starter/benchmark.blood`（不动三语言对照的百万项输入），把基准输入改成 `10,000` 项，同步更新输出标签和预期总和 `338000`。跑 `blood run --release -- bench` 看看这回哪一档最快？再恢复成一百万项，感受一下线程调度开销和计算规模之间的拉锯。

如果想直接翻看本机安装的线程 API 和约束定义，可以在 `starter/` 目录运行下面几条命令：

```sh
blood show std.sys.Thread
blood show std.sys.Thread.spawn
blood show std.sys.Thread.join
blood show std.sys.Thread.SpawnError
blood show std.sys.Threads.Denied
```
