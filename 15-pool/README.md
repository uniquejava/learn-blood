# 15 · 任务池与结构化并发

[目录](../README.md#章节目录) · [上一章](../14-threads/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../16-io-concurrency/)

[第 14 章](../14-threads/)用 `Thread.spawn` 给每块成绩新建一条线程。如果把 100 万条成绩分成 **64 块**，还值得新建 64 条线程吗？

这一章用同一批数据比较串行循环、64 条原生线程和任务池 `std.tasks.PoolTasks`。你会用 `scope` / `fork` 管理子任务，用 `par_map` 收集结果，再用 `for_n_bounded` 限制并发数。

## 先看成品效果

默认 `demo` 模式会把 1,000 条成绩切成 64 块，先打印当前任务池的并行宽度 `width`（通常等于本机逻辑核心数，下面是 12 核机器的输出），再依次用三种任务池写法算出同一笔总分 `33800`：

```text
width=12
scope sum=33800
par_map sum=33800
bounded max=4 sum=33800
```

另外两种模式可以核对百万条成绩 64 分片的全部结果，并实测“串行循环 vs 64 条原生线程 vs 任务池”的耗时差距：

```sh
cd 15-pool/solution
blood run
blood run --release -- compare
blood run --release -- bench
```

体验完成品记得回到 `15-pool/`，我们从 `starter/` 起步，分 3 步把任务池的三种核心用法亲手写出来。

---

## 准备工作：认识目录结构并确认起点

打开 [15-pool/](.) 目录，看看这一章的完整布局：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson15`、入口 `lesson15.main` 和工具链版本 `0.0.24`（无外部依赖，离线可运行）。
- [starter/scores.blood](starter/scores.blood)：计算模块，**已经为你保留好了第 14 章写过的 `sum`、`batches`、`sum_serial` 和 `sum_threads`（64 条原生线程对照基线）**，让你把注意力集中在 Step 1（`sum_scope`）和 Step 2（`sum_par_map`、`sum_bounded`）的 `TODO` 上。
- [starter/main.blood](starter/main.blood)：主程序入口，**已经保留好了 `main()` 模式分发器和 `provide { std.tasks.PoolTasks }` 注入壳**，留出了 Step 3 的 `demo` 与 `compare`。
- [starter/benchmark.blood](starter/benchmark.blood)：**已经完整保留好的基准测量模块**（预热 5 轮、采样 20 轮、轮换顺序对比 4 种方案）。
- [starter/pool_tests.blood](starter/pool_tests.blood)：独立测试文件，包含 8 条按步骤打好 `@tag` 的单元测试。
- [lab.sh](lab.sh) 与 [labs/](labs/)：演示在 `scope` 里忘记消费线性任务句柄 `Task` 时的编译错误实验。
- [compare/](compare/)：[Pool.java](compare/Pool.java)、[pool.rs](compare/pool.rs) 与三语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 15-pool/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 8 条分步测试：

- `@tag("step1")`：`scope accepts an empty input`、`scope sums uneven chunks across a wrap`、`scope joins all 64 tasks on the pool`、`scope joins all 64 tasks with deterministic scheduling`
- `@tag("step2")`：`par_map matches the serial sum on uneven chunks`、`par_map matches the serial sum on 64 chunks`、`bounded workers process every chunk at limits 1, 4 and 64`、`bounded workers accept an empty input`

> **动手前先跑一次 `blood test --tag step1` 看到红灯（1 通过、3 失败，因为空输入刚好碰巧返回 0）是正常的，补全代码后 4 条全绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `scores.blood` 用 `scope` + `fork` 实现结构化并发

先回头对比一下[第 14 章](../14-threads/)的 `Thread.spawn` 和这一章的 `scope` + `fork`：

```text
第 14 章 Thread.spawn：
  必须 move chunk 交出所有权 ──► 新建一条 OS 线程 ──► 脱离作用域也能存活（需手动 join）

第 15 章 scope { fork { ... } }：
  只读借用 chunks[i] ─────────► 投递给任务池复用线程 ──► 离开 scope 前所有子任务必已结束
```

这就是**结构化并发（Structured Concurrency）**的精髓：子任务的生命周期被牢牢关在 `scope { ... }` 花括号里，绝不可能比借用的外层数据 `chunks` 活得更久。正因为有这层静态保证，每个 `fork { sum(chunks[i]) }` 都可以安全地只读借用 `chunks[i]`，既不用 `move` 拆散向量，也不用 `.clone()` 复制数据！

### 改哪里

打开 [starter/scores.blood](starter/scores.blood)，找到带 `// TODO(Step 1)` 注释的 `sum_scope` 函数。

### 写什么

补全 `sum_scope`：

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

### 为什么这样写

1. **用 `needs { std.tasks.Tasks }` 把调度器抽成服务**：和[第 09 章](../09-injection/)的依赖注入一脉相承——`sum_scope` 只声明自己需要 `Tasks` 能力，并不写死底层实现。生产时由 `main` 注入 `std.tasks.PoolTasks` 跑在多核线程池上；测试时甚至可以注入 `std.tasks.Tasks.Deterministic` 做确定性调度校验，一行业务代码都不用改。
2. **先全部 `fork` 入列，再统一 `Task.join_ok`**：和第 14 章一样，如果边 `fork` 边 `join_ok` 就会退化成串行等待；把 `Task<u64, std.tasks.NoError>` 先装进 `tasks` 列表，就能让 64 块任务同时进入任务池队列被工作线程抢着执行。
3. **`join_ok` vs `join`**：因为 `sum(chunks[i])` 没有 `fails` 错误通道，任务类型是 `Task<u64, std.tasks.NoError>`，用 `Task.join_ok(move t)` 可以直接拿到 `u64`；如果任务本身可能失败，则改用 `Task.join(move t)` 拿到 `Result<T, E>`。

### 怎么验证

在 `15-pool/starter` 目录下运行第 1 步的 4 条测试：

```sh
blood test --tag step1
```

预期 4 条测试全部变绿——其中最后一条 `scope joins all 64 tasks with deterministic scheduling` 正是在 `provide { std.tasks.Tasks.Deterministic }` 下跑通的。

---

## Step 2：在 `scores.blood` 用 `par_map` 和 `for_n_bounded` 写出高层并行与并发上限

很多时候我们并不需要手写 `tasks` 列表和 `for t in move tasks` 循环：如果只是“对切片里每一项做同样的纯计算并按原顺序收结果”，标准库提供了更简洁的 `std.tasks.par_map`；而当你需要**显式限制同时在途的任务数**（比如最多只占 4 个并发槽位，给其他业务留余地）时，还有 `std.tasks.for_n_bounded`。

### 改哪里

打开 [starter/scores.blood](starter/scores.blood)，找到带 `// TODO(Step 2)` 注释的 `sum_par_map` 和 `sum_bounded` 函数。

### 写什么

补全这两个函数：

```rust
priv fn sum_par_map(chunks: Vec<Vec<u64>>) -> u64 needs { std.tasks.Tasks } {
    let partials = std.tasks.par_map(chunks.view_of(), { chunk => sum(chunk) })
    let total: u64 = 0
    for partial in partials { total += partial }
    total
}

priv fn sum_bounded(chunks: Vec<Vec<u64>>, max_concurrency: u64) -> u64 needs { std.tasks.Tasks } {
    let partials = std.tasks.for_n_bounded(chunks.len(), max_concurrency, { i => sum(chunks[i]) })
    let total: u64 = 0
    for partial in partials { total += partial }
    total
}
```

### 为什么这样写

1. **`par_map` 自动按原序汇总**：`chunks.view_of()` 借出只读切片，`par_map` 会把切片元素交给任务池并行计算，并返回与输入等长、顺序严格一致的 `Vec<u64>`。
2. **`for_n_bounded` 支持运行期动态限流**：除了编译期字面量 `scope(max_concurrency = 4)` 之外，当并发上限来自配置或函数参数（`max_concurrency: u64`）时，用 `for_n_bounded(count, max_concurrency, { i => ... })` 最顺手——空输入（`chunks.len() == 0`）也会直接安全返回空向量 `[]`。
3. **把“任务数量”和“并发度”拆开**：哪怕输入被切成了 64 块甚至 640 块，`max_concurrency = 4` 也能保证同一时刻最多只有 4 块在跑，任务数彻底不再等于线程数。

### 怎么验证

运行第 2 步的 4 条测试：

```sh
blood test --tag step2
```

预期 4 条测试全部通过，覆盖不均匀分片、64 块百万数据、并发上限 `1 / 4 / 64` 以及空输入。

---

## Step 3：在 `main.blood` 实现 `demo` 和 `compare`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `demo` 和 `compare` 函数（底部的 `main()` 已经帮你包好了 `provide { std.tasks.PoolTasks }`）。

### 写什么

补全 `demo` 和 `compare`：

```rust
priv fn demo() needs { std.tasks.Tasks, std.sys.Stdio } fails { std.sys.IoError } {
    let chunks = batches(1000, 64)
    std.sys.Stdio.write_out("width=${std.tasks.Tasks.width()}\n")?
    std.sys.Stdio.write_out("scope sum=${sum_scope(chunks)}\n")?
    std.sys.Stdio.write_out("par_map sum=${sum_par_map(chunks)}\n")?
    std.sys.Stdio.write_out("bounded max=4 sum=${sum_bounded(chunks, 4)}\n")?
}

priv fn compare() needs { std.tasks.Tasks, std.sys.Stdio } fails { std.sys.IoError } {
    let chunks = batches(1000000, 64)
    let scoped = sum_scope(chunks)
    let mapped = sum_par_map(chunks)
    let bounded = sum_bounded(chunks, 4)
    assert scoped == 33800000 && mapped == 33800000 && bounded == 33800000
    std.sys.Stdio.write_out("scope chunks=64 sum=$scoped\n")?
    std.sys.Stdio.write_out("par_map chunks=64 sum=$mapped\n")?
    std.sys.Stdio.write_out("bounded max=4 chunks=64 sum=$bounded\n")?
}
```

### 为什么这样写

1. **读出任务池宽度**。用 `std.tasks.Tasks.width()` 查看当前允许运行的任务数，再和输入的 64 个分块比较。
2. **复用同一份 `chunks` 连续算三遍**：因为 `sum_scope`、`sum_par_map` 和 `sum_bounded` 全都只借用 `chunks`，不用像第 14 章 `parallel(move chunks)` 那样每算一次就重新生成或复制一份百万条数据！

### 怎么验证

在 `15-pool/starter` 目录下依次检查并运行三种模式：

```sh
blood check
blood run
blood run --release -- compare
blood run --release -- bench
```

预期 `blood run --release -- compare` 输出：

```text
scope chunks=64 sum=33800000
par_map chunks=64 sum=33800000
bounded max=4 chunks=64 sum=33800000
```

---

## 64 块任务的调度成本

在 `starter/` 里运行 `blood run --release -- bench`。[benchmark.blood](starter/benchmark.blood) 在计时前造好 64 块共 100 万条数据。四种方案都把消费和释放输入计入耗时，每轮轮换出场顺序，先预热 5 轮。

### 本机实测参考

Blood 0.0.24，macOS 15.7.4 arm64，`width=12`。同一份 Release 程序运行三次，每次测量 20 轮，表中取三次 `median_ns` 的中位数。

| 方案 | 耗时（ms） | 相对串行的加速比 |
|---|---:|---:|
| `serial` | 0.616 | 1.00× |
| `threads64` | 0.854 | 0.72× |
| `pool_scope` | 0.196 | 3.14× |
| `pool_par_map` | 0.209 | 2.95× |

加速比按原始纳秒数计算，低于 1 表示比串行慢。每块只有 15,625 个数字，新建 64 条原生线程的开销可能抵消并行计算节省的时间。任务池可以复用工作线程。

比较两种任务池写法时，也看看代码要做什么。需要自己安排子任务和汇总时用 `scope` / `fork`，按输入顺序收集每块的结果时可以用 `par_map`。

---

## 动手实验：用 `./lab.sh` 看懂线性 `Task` 遗漏 `join` 的编译错误

回到 `15-pool/` 章根目录，运行 [lab.sh](lab.sh)：

```sh
cd ..
./lab.sh
```

[labs/task_join.bad](labs/task_join.bad) 在 `scope` 里启动了 `let t = fork { 21u64 * 2 }`，却忘了调 `Task.join_ok(move t)`，编译器立刻拒绝：

```text
[access] rejected linear_not_consumed: linear value `t` must be consumed before scope exit
```

和第 14 章的 `Thread<T>` 一样，`std.tasks.Task<T, E>` 也是 `linear struct`：每一个 `fork` 出来的任务句柄都必须显式交账——要么 `Task.join_ok` / `Task.join` 取走结果，要么 `Task.cancel` 明确取消。你不可能在重构代码时一不小心把某个子任务的返回值或错误悄悄丢在角落里。

---

## 最终验收

回到 `15-pool/starter/` 目录，跑完所有门禁检查：

```sh
cd starter
blood test
blood check
blood lint main.blood
blood lint scores.blood
blood lint benchmark.blood
blood lint pool_tests.blood
blood build
```

8 条测试与全部 lint、构建通过后，回到 `15-pool/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java / Rust 对照

在 `15-pool/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 17+ 与 Rust 2021+），核对三门语言对 64 块百万数据的计算结果完全一致：

```sh
# 用参考答案 solution/ 对照
./compare/run.sh

# 用你自己写好的 starter/ 对照
./compare/run.sh starter
```

- **Java · `ForkJoinPool` 与固定线程池**：
  [compare/Pool.java](compare/Pool.java) 用 `new ForkJoinPool()` 的 `submit` / `invokeAll` 对照 `scope` / `par_map`，再用 `Executors.newFixedThreadPool(4)` 对照 `bounded max=4`。注意 Java 线程池创建后必须在 `finally` 里手动 `shutdown()`，否则非守护工作线程会让 JVM 进程一直挂着不退出。
- **Rust · `std::thread::scope`（与生态里的 Rayon）**：
  为了不依赖外网 crate，[compare/pool.rs](compare/pool.rs) 用标准库 `std::thread::scope` 配合 `AtomicUsize` 手写了一个轻量工作池，演示“少量线程抢着消化 64 块任务且零拷贝借用 `&[&[u64]]`”。在实际 Rust 项目里，类似的并行遍历通常会直接引入 Rayon 写 `chunks.par_iter().map(|c| sum(c)).sum()`。

| 对比维度 | Java（`ForkJoinPool`） | Rust（`std::thread::scope` / Rayon） | Blood 0.0.24（`PoolTasks`） |
|---|---|---|---|
| 生命周期边界 | 需手动 `shutdown()` | `thread::scope` / Rayon 退出即收口 | `scope { ... }` 退出即收口，无需手动停池 |
| 任务句柄能忘掉不取吗？ | `Future` 可以丢弃不 `get()` | `ScopedJoinHandle` 丢弃也会在 scope 尾自动 join | `Task` 是线性值，未 `join`/`cancel` 直接编不过 |
| 替换调度器做确定性测试 | 需额外封装 `Executor` 接口 | 需自行抽象线程池 | 原生 `needs { std.tasks.Tasks }` + `provide` 一行切换 |

---

## 课后挑战

做完主流程后，可以在 `starter/` 里试试下面三个小实验：

1. **把块数加到 512 块**：临时把 `starter/benchmark.blood` 里的 `64` 改成 `512`，跑一遍 `blood run --release -- bench`（小心别改 `compare`）。看看 512 条原生线程和任务池的差距拉大到了多少倍？测完记得改回 `64`。
2. **试试 `par_map_dynamic`**：查一查 `blood show --docs std.tasks.par_map_dynamic`，想一想如果这 64 块成绩长短极不均匀（比如第 1 块占一半数据、其余块都很短），静态分片和工作窃取（work-stealing）各自会怎么表现？
3. **用 `scope(max_concurrency = 4)` 写一版编译期限流**：在 `starter/pool_tests.blood` 里新增一条测试，用 `scope(max_concurrency = 4) { ... }` + `fork` 算出 `batches(1000, 64)` 的总和 `33800`，体会编译期常量限流和运行期 `for_n_bounded` 的区别。

如果想直接翻看本机任务池 API 的完整签名，可以在 `starter/` 目录运行：

```sh
blood show std.tasks.PoolTasks
blood show std.tasks.Task
blood show std.tasks.par_map
blood show std.tasks.for_n_bounded
```

---

如果任务的大部分时间都在等网络回包，任务池的并行宽度会限制同时发出的请求数吗？[第 16 章](../16-io-concurrency/)用本地 HTTP 服务来验证。
