# 17 · Channel 与背压

[目录](../README.md#章节目录) · [上一章](../16-io-concurrency/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../18-mutex/)

在[第 16 章](../16-io-concurrency/)里，我们学会了并发拉取一批页面。可放进真实业务里很快会撞上第二个瓶颈：**上游拉得太快，下游写盘太慢**。如果把每次拉回来的页面无节制地堆进内存队列，迟早会把内存撑爆；而如果把整条流程改成一页一页串行写，又浪费了并发。

这一章我们用 `std.sync.Channel<T>` 把下载流程拆成经典的三段式流水线——**生产者 → 下载工人 → 慢速写盘**，并用**有界通道（bounded channel）**把“慢消费者自动拖住快生产者”的**背压（Backpressure）**亲手跑出来、量出来；顺便解决一个生产环境极易踩中的坑：**写盘半路报错时，怎么避免把堵在 `send` 上的上游任务活活锁死**。

## 先看成品效果

默认 `demo` 模式先演示一个容量为 2 的有界通道连续非阻塞写入 5 条消息时的溢出退回，再跑一遍 12 本书、2 个下载工人、通道容量 `cap = 2`、写盘每本延迟 10 ms 的三段流水线：

```text
probe accepted=2 overflow=3
written=12 cap=2 max_in_flight=5 bounded=true
```

再试试专门用来对比背压的 `backpressure` 模式——把通道容量从 `2` 放大到 `12`，在途页面峰值立刻翻倍冲顶：

```sh
cd 17-channel/solution
blood run
blood run -- compare
blood run -- backpressure
```

`blood run -- backpressure` 的实测输出：

```text
cap=2 written=12 max_in_flight=5
cap=12 written=12 max_in_flight=12
```

为什么 `cap = 2` 时 `max_in_flight` 会稳稳卡在 **5**，而不是 12？顺着流水线数一数就一目了然：

```text
生产者 ──[ jobs (cap=2) ]──► 2 个下载工人 ──[ ready (cap=2) ]──► 1 个慢速写盘
                               (最多 2 份卡在 send)    (缓冲最多 2 份)     (正在写 1 份)
```

同一瞬间，全系统在途的页面上限严格等于 **缓冲容量 `2` + 堵在发送处的工人数 `2` + 正在写盘的 `1` = `5`**。只要下游写盘慢下来，`ready` 一满，下载工人就在 `tx.send(...)` 处自然停住，进而 `jobs` 也满、生产者也跟着放慢脚步——这就是背压。

体验完成品记得回到 `17-channel/`，我们从 `starter/` 起步，分 3 步把探测器和三段背压流水线亲手搭出来。

---

## 准备工作：认识目录结构并确认起点

打开 [17-channel/](.) 目录，看看这一章的完整布局：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson17`、入口 `lesson17.main` 和工具链版本 `0.0.23`（无外部依赖，离线可运行）。
- [starter/pipeline.blood](starter/pipeline.blood)：流水线核心模块，**已经为你保留好了 `Page` 和 `@derive(Copy) priv struct PipelineStats { written: u64, max_in_flight: u64 }`**，留出了 Step 1（`bounded_probe`）和 Step 2（`run_pipeline`）的 `TODO`。
- [starter/main.blood](starter/main.blood)：主程序入口，**已经保留好了 `backpressure` 对比函数和 `main()` 模式分发器（带 `provide { std.sys.MemFs, std.tasks.PoolTasks }`）**，留出了 Step 3 的 `demo` 与 `compare`。
- [starter/channel_tests.blood](starter/channel_tests.blood)：独立测试文件，包含 6 条分步单元测试（涵盖非阻塞满队退回、FIFO 顺序、完整写盘、空输入、背压上限和写盘报错不死锁）。
- [lab.sh](lab.sh) 与 [labs/](labs/)：演示忘记释放线性 `Channel` 与线性 `Sink` 的两个编译错误实验。
- [compare/](compare/)：[Pipeline.java](compare/Pipeline.java)、[pipeline.go](compare/pipeline.go)、[pipeline.rs](compare/pipeline.rs) 与四语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 17-channel/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 6 条分步测试：

- `@tag("step1")`：`a full channel returns each rejected ID`、`closing a partially filled channel preserves FIFO order`
- `@tag("step2")`：`the writer saves every book with its own body`、`an empty pipeline creates no files`、`a slow writer bounds queued, sending and writing pages`、`a write error reaches the caller even with bounded queues`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `pipeline.blood` 实现 `bounded_probe`——非阻塞发送、满队退回与清空消费

先在单线程里把 `std.sync.Channel<T>` 的基本生命周期摸透：

1. `Channel.new<u64>(cap)` 建一条容量为 `cap` 的有界通道（传 `0` 才是无界通道）。
2. `ch.try_send(id)` 不会阻塞：如果通道已满，它会返回 `.Err(.Full { item })`——注意被拒的 `item` 会原封不动退回给你，就像第 14 章的 `err.arg` 一样不会丢数据！
3. `Channel.close(ch)` 关闭通道但保留句柄，之后 `ch.recv()` 会按先进先出（FIFO）把缓冲区里剩下的元素全部吐完，最后才抛出 `ChannelClosed`。
4. 通道是 `linear struct`，离开作用域前必须用 `Channel.release(move ch)` 显式释放。

### 改哪里

打开 [starter/pipeline.blood](starter/pipeline.blood)，找到带 `// TODO(Step 1)` 注释的 `bounded_probe` 函数。

### 写什么

补全 `bounded_probe`：

```rust
priv fn bounded_probe(cap: u64, count: u64) -> (Vec<u64>, Vec<u64>) {
    assert cap > 0
    let ch = std.sync.Channel.new<u64>(cap)
    let accepted: Vec<u64> = []
    let overflow: Vec<u64> = []
    for id in 1..=count {
        match ch.try_send(id) {
            .Ok(()) => (),
            .Err(.Full { item }) => overflow.push(item),
            .Err(.Closed { .. }) => assert false,
        }
    }
    std.sync.Channel.close(ch)
    loop {
        let id = ch.recv() catch { std.sync.ChannelClosed {} => break }
        accepted.push(id)
    }
    std.sync.Channel.release(move ch)
    (move accepted, move overflow)
}
```

### 为什么这样写

1. **区分 `close` 和 `release`**：`Channel.close(ch)` 只是把入口封上、通知接收端“不会再有新消息了”，缓冲区里已经躺着的数据仍然可以被 `recv()` 读出来；等读干净之后，再用 `Channel.release(move ch)` 交还线性句柄。
2. **返回元组 `(move accepted, move overflow)`**：两个局部向量都要显式 `move` 出去（呼应[第 11 章](../11-ownership/)的所有权规则）。

### 怎么验证

在 `17-channel/starter` 目录下运行第 1 步的 2 条测试：

```sh
blood test --tag step1
```

预期 2 条测试全部通过：`bounded_probe(2, 5)` 返回 `([1, 2], [3, 4, 5])`，`bounded_probe(4, 2)` 按 FIFO 返回 `([1, 2], [])`。

---

## Step 2：在 `pipeline.blood` 实现 `run_pipeline`——三段流水线、`Sink` 自动收口与异常防死锁

这一步是整章的重头戏：把**生产者**、**多个下载工人**和**慢速写盘**用两条有界通道 `jobs` 与 `ready` 串起来，同时用 `std.sync.Atomic<u64>` 记录全过程同时在途页面的峰值 `max_in_flight`。

### 改哪里

打开 [starter/pipeline.blood](starter/pipeline.blood)，找到带 `// TODO(Step 2)` 注释的 `run_pipeline` 函数（可以在它上方补充 `record_peak`、`download` 和 `write_pages` 三个辅助函数，让结构更清爽）。

### 写什么

先写出峰值更新、下载工人和慢速写盘三个辅助函数，再在 `run_pipeline` 里把它们组装起来：

```rust
priv fn record_peak(peak: std.sync.Atomic<u64>, current: u64) {
    let seen = peak.load(.Relaxed)
    while current > seen {
        let (actual, updated) = peak.compare_exchange(seen, current, .Relaxed, .Relaxed)
        if updated { break }
        seen = actual
    }
}

priv fn download(jobs: std.sync.Channel<u64>, move tx: std.sync.Sink<Page>,
    in_flight: std.sync.Atomic<u64>, peak: std.sync.Atomic<u64>) {
    loop {
        let id = jobs.recv() catch { std.sync.ChannelClosed {} => break }
        let page = Page { id, body: "book #$id" }
        record_peak(peak, in_flight.fetch_add(1, .Relaxed) + 1)
        if tx.send(move page).is_err() {
            std.sync.Channel.close(jobs)
            break
        }
    }
    std.sync.Sink.release(move tx)
}

priv fn write_pages(ready: std.sync.Channel<Page>, in_flight: std.sync.Atomic<u64>, delay_ms: u64) -> u64
    needs { std.tasks.Tasks, std.sys.Fs } fails { std.sys.IoError } {
    // Wake blocked senders if the writer exits early.
    errdefer std.sync.Channel.close(ready)
    let written: u64 = 0
    loop {
        let page = ready.recv() catch { std.sync.ChannelClosed {} => break }
        let path = "book-${page.id}.txt"
        if delay_ms > 0 {
            std.tasks.sleep(std.time.millis(delay_ms.to_i64())) catch {
                std.tasks.Cancelled {} => fail std.sys.IoError { kind: .Other { code: std.os.ECANCELED }, path },
            }
        }
        std.sys.write_text(path, page.body)?
        let _ = in_flight.fetch_sub(1, .Relaxed)
        written += 1
    }
    written
}

priv fn run_pipeline(total: u64, workers: u64, cap: u64, writer_delay_ms: u64) -> PipelineStats
    needs { std.tasks.Tasks, std.sys.Fs } fails { std.sys.IoError } {
    if total == 0 { return PipelineStats { written: 0, max_in_flight: 0 } }
    assert workers > 0 && cap > 0
    let jobs = std.sync.Channel.new<u64>(cap)
    let ready = std.sync.Channel.new<Page>(cap)
    let in_flight = std.sync.Atomic.new<u64>(0)
    let max_in_flight = std.sync.Atomic.new<u64>(0)
    let result = scope {
        let producer = fork {
            let jobs_tx = jobs.sink()
            for id in 1..=total {
                if jobs_tx.send(id).is_err() { break }
            }
            std.sync.Sink.release(move jobs_tx)
        }
        let writer = fork { write_pages(ready, in_flight, writer_delay_ms)? }
        // Keep one sink alive until every worker has taken and released its share.
        let ready_tx = ready.sink()
        scope {
            let handles: Vec<std.tasks.Task<(), std.tasks.NoError>> = []
            for _ in 0..workers {
                let worker = fork {
                    let tx = std.sync.Sink.share(ready_tx)
                    download(jobs, move tx, in_flight, max_in_flight)
                }
                handles.push(move worker)
            }
            for handle in move handles { std.tasks.Task.join_ok(move handle) }
        }
        std.sync.Sink.release(move ready_tx)
        std.tasks.Task.join_ok(move producer)
        std.tasks.Task.join(move writer)
    }
    std.sync.Channel.release(move jobs)
    std.sync.Channel.release(move ready)
    let written = result?
    PipelineStats { written, max_in_flight: max_in_flight.load(.Relaxed) }
}
```

### 为什么这样写

这段代码藏着并发流水线最核心的四条工程铁律，每一条都值得细品：

1. **用 `Sink` 引用计数自动收口，不用手塞“毒丸”消息**：
   从通道调用 `ready.sink()` 会拿到一个线性发送端 `Sink<Page>`。注意在 Blood 0.0.23 里不能把外层的线性变量直接 `move` 进 `fork`，所以我们在 `fork` 里面调用 `let tx = std.sync.Sink.share(ready_tx)` 领一份独立引用，外层用一个嵌套 `scope` 等所有工人跑完并各自 `Sink.release(move tx)` 之后，再释放外层的 `ready_tx`。当**最后一个 `Sink` 被释放时，`ready` 会自动关闭并唤醒写盘任务**！
2. **用 `errdefer` 防止下游报错把上游卡死**：
   想象一下：如果写盘在写第 1 本书 `book-1.txt` 时突然失败（比如路径恰好被同名目录占用了），写盘任务直接退出；如果此时不把 `ready` 关掉，上游下载工人就会永远阻塞在满队的 `tx.send(move page)` 上，生产者又卡在满队的 `jobs_tx.send(id)` 上，整个 `scope` 死锁挂住！
   `write_pages` 开头的一行 `errdefer std.sync.Channel.close(ready)` 完美拆雷：只要写盘因错误退出，立刻关闭 `ready` → 工人 `tx.send` 收到 `.Err` 后反手关闭 `jobs` 并退出 → 生产者 `jobs_tx.send` 收到 `.Err` 跟着退出 → 整条流水线毫发无损地收尾，把 `.IsDir` 错误干干净净传给调用方！
3. **Blood 的 `Channel` 原生就是 MPMC**：
   多个下载工人可以直接并发调用同一个 `jobs.recv()` 抢任务，不需要像 Rust 的 `std::sync::mpsc` 那样再套一层 `Mutex`。
4. **用 CAS 循环记录并发峰值**：
   `record_peak` 通过 `Atomic.compare_exchange` 无锁更新历史最大值 `max_in_flight`，这样无论几个工人同时递增 `in_flight`，都不会丢掉真正的峰值。

### 怎么验证

运行第 2 步的 4 条测试：

```sh
blood test --tag step2
```

预期 4 条测试全部通过：

- `"the writer saves every book with its own body"`（在 `MemFs` 里核对 `book-1.txt` 到 `book-12.txt` 内容无误）
- `"an empty pipeline creates no files"`（`total = 0` 不建任何文件）
- `"a slow writer bounds queued, sending and writing pages"`（`cap = 2`、写盘延迟 10 ms 时，`max_in_flight <= 5`）
- `"a write error reaches the caller even with bounded queues"`（故意先建目录 `book-1.txt`，确认流水线绝不死锁且准确返回 `.IsDir` 错误）

---

## Step 3：在 `main.blood` 实现 `demo` 和 `compare`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `demo` 和 `compare` 函数（`backpressure` 和 `main()` 已经为你写好）。

### 写什么

补全 `show_probe`、`demo` 和 `compare`：

```rust
priv fn show_probe() needs { std.sys.Stdio } fails { std.sys.IoError } {
    let (accepted, overflow) = bounded_probe(2, 5)
    std.sys.Stdio.write_out("probe accepted=${accepted.len()} overflow=${overflow.len()}\n")?
}

priv fn demo() needs { std.tasks.Tasks, std.sys.Fs, std.sys.Stdio } fails { std.sys.IoError } {
    show_probe()?
    let stats = run_pipeline(12, 2, 2, 10)?
    let bounded = stats.max_in_flight <= 5
    std.sys.Stdio.write_out("written=${stats.written} cap=2 max_in_flight=${stats.max_in_flight} bounded=$bounded\n")?
}

priv fn compare() needs { std.tasks.Tasks, std.sys.Fs, std.sys.Stdio } fails { std.sys.IoError } {
    show_probe()?
    let stats = run_pipeline(12, 2, 2, 10)?
    assert stats.written == 12 && stats.max_in_flight <= 5
    std.sys.Stdio.write_out("pipeline total=12 workers=2 cap=2 written=${stats.written} bounded=true\n")?
}
```

### 为什么这样写

`compare` 里用 `assert stats.max_in_flight <= 5` 守住背压不变量，但输出只打印确定性的 `bounded=true`——因为具体某次调度碰巧跑到峰值 `4` 还是 `5` 取决于线程排班，把确定性断言与可比对输出分开，跨语言脚本就不会因为偶然差 1 而误报失败。

### 怎么验证

在 `17-channel/starter` 目录下依次检查并运行三种模式：

```sh
blood check
blood run
blood run -- compare
blood run -- backpressure
```

预期 `blood run -- backpressure` 显示小容量与大容量截然不同的在途峰值：

```text
cap=2 written=12 max_in_flight=5
cap=12 written=12 max_in_flight=12
```

---

## 动手实验：用 `./lab.sh` 看懂线性 `Channel` 与 `Sink` 的编译保护

回到 `17-channel/` 章根目录，运行 [lab.sh](lab.sh) 观察两个线性资源保护实验：

```sh
cd ..
./lab.sh channel
./lab.sh sink
# 或一次跑完两个：
./lab.sh
```

1. **实验一 `channel`（[labs/channel.bad](labs/channel.bad) → [labs/channel.fixed](labs/channel.fixed)）**：
   只调了 `Channel.close(ch)` 却忘了 `Channel.release(move ch)`，编译器直接拦住：
   ```text
   [access] rejected linear_not_consumed: linear value `ch` must be consumed before scope exit
   ```
   `close` 管的是逻辑关闭（唤醒阻塞方），`release` 才真正交还底层句柄。
2. **实验二 `sink`（[labs/sink.bad](labs/sink.bad) → [labs/sink.fixed](labs/sink.fixed)）**：
   建了 `let tx = ch.sink()` 却只释放了 `ch`、忘了 `Sink.release(move tx)`，同样触发 `linear_not_consumed`。只要少放回一个 `Sink`，接收端就可能永远等不到通道关闭——Blood 直接在编译期替你堵死了这类挂死 Bug。

---

## 最终验收

回到 `17-channel/starter/` 目录，跑完所有门禁检查：

```sh
cd starter
blood test
blood check
blood lint main.blood
blood lint pipeline.blood
blood lint channel_tests.blood
blood build
```

6 条测试、lint 与构建全绿后，回到 `17-channel/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java、Go 与 Rust 对照

在 `17-channel/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 17+、Go 和 Rust 2021+），四门语言会同时跑完探测器与三段背压流水线并逐行核对输出：

```sh
# 用参考答案 solution/ 对照
./compare/run.sh

# 用你自己写好的 starter/ 对照
./compare/run.sh starter
```

把四门语言实现同一条三段流水线的细节摊开来对比，优劣立见：

- **Java · `ArrayBlockingQueue` 没有“关闭”概念**：
  [compare/Pipeline.java](compare/Pipeline.java) 用容量为 2 的 `ArrayBlockingQueue` 做背压，但队列本身不能 `close()`，只能往队尾塞和工人数一样多的哨兵值（“毒丸” `0` / `new Page(0, "")`）来通知下游收工。
- **Go · 有缓冲 `chan` + `sync.WaitGroup` 手动 `close`**：
  [compare/pipeline.go](compare/pipeline.go) 的 `make(chan Page, 2)` 非常趁手，但 Go 通道的关闭时机必须靠自己守规矩——另起一个 goroutine 等 `workers.Wait()` 后再 `close(ready)`；要是不小心由两个生产者重复 `close` 或往已关通道发送，运行时会直接 `panic`。
- **Rust · `mpsc::sync_channel` 单消费者限制**：
  [compare/pipeline.rs](compare/pipeline.rs) 的 `sync_channel(2)` 靠所有 `Sender` 被 `drop` 自动关闭通道（思路和 Blood 的 `Sink.release` 很像），不过标准库 `mpsc` 是**多生产者单消费者**，所以两个下载工人抢 `jobs` 时，不得不额外把接收端包进一层 `Mutex<Receiver<usize>>`！

| 对比维度 | Java（`ArrayBlockingQueue`） | Go（`chan`） | Rust（`mpsc::sync_channel`） | Blood 0.0.23（`Channel` + `Sink`） |
|---|---|---|---|---|
| 模型 | MPMC | MPMC | MPSC（多消费者需套 `Mutex`） | 原生 MPMC |
| 满队非阻塞发送 | `offer(x)` 返回 `false` | `select { case ch <- x: default: }` | `try_send(x)` 返回 `Err(Full(x))` | `try_send(x)` 返回 `.Err(.Full { item })` |
| 怎么通知下游结束？ | 约定毒丸哨兵值 | 手动调 `close(ch)`（重复关会 panic） | 最后一个 `Sender` 自动 `drop` | 最后一个 `Sink` 显式 `release` 自动关 |
| 忘放回发送端会怎样？ | 无保护，消费者可能永久卡死 | 忘 `close` 则 `range` 永久死锁 | RAII 离开作用域自动 `drop` | 线性类型未消费直接**编译报错** |

---

## 课后挑战

做完主流程后，可以继续在 `starter/` 里尝试下面三个练习：

1. **故意删掉 `errdefer` 看看会发生什么**：临时注释掉 `starter/pipeline.blood` 里 `write_pages` 的 `errdefer std.sync.Channel.close(ready)`，再给测试加一个超时运行 `blood test -k "write error" --timeout 3`。亲眼验证少了这一行之后，写盘报错是如何把上游卡死到超时的！（试完记得恢复 `errdefer`。）
2. **改成 4 个工人 + `cap = 1`**：算一算这时理论上的 `max_in_flight` 天花板应该是多少（提示：`cap + workers + 1`），再用一条新测试验证你的心算结果。
3. **测一测无界通道**：把 `Channel.new<Page>(cap)` 的容量临时改成 `0`（无界），跑一遍 `blood run -- backpressure`，感受一下“没有背压时，上游会瞬间把 12 页全部塞进缓冲”的现象。

如果想查阅本机 `Channel`、`Sink` 与 `Atomic` 的完整方法签名，可以在 `starter/` 目录运行：

```sh
blood show std.sync.Channel
blood show std.sync.Sink
blood show std.sync.Atomic
```

---

流水线靠通道把消息一份份交接出去，任何两段都不碰同一块可变内存。但总有些业务天生绕不开**共享可变状态**——比如账户余额或商品库存，两个并发请求同时来扣同一笔钱怎么办？[第 18 章](../18-mutex/)我们把 `Shared<Mutex<T>>` 和 Channel 独占账本放上擂台正面交锋。
