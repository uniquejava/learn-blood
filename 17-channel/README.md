# 17 · Channel 与背压

[目录](../README.md#章节目录) · [上一章](../16-io-concurrency/) · [动手练习](#动手练习) · [下一章](../18-mutex/)

第 08 章的下载器等所有请求结束后才开始写文件。现在要保存 12 页图书资料，我们希望第一页下载完就能写盘，写盘期间还能继续下载。

为此，两个任务负责下载，另一个任务专门写文件。下载任务每拿到一页，就把它交给写入任务，随即去取下一页。

如果磁盘一时跟不上，已经下载的页面得在内存里等着。限制同时下载的任务数能解决这个问题吗？

即使只有一个下载任务，只要它不断把页面追加到列表里，12 页也可能全都堆在那里。要限制积压，还得约定一件事。等待写入的队列满了，下载任务就停下来，直到队列腾出位置。下游处理不过来时，上游也会跟着减速。这种机制叫**背压**。

## 第三个编号放不进去时

Blood 的 `Channel<T>` 是一个可以在任务之间传递 `T` 的先进先出队列。先不启动下载任务。创建一个只能放两个编号的通道，依次尝试放进 1 到 5。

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

`try_send` 不等空位。前两次返回 `.Ok(())`，表示发送成功，没有额外的返回值。从第三次开始，`.Full { item }` 把没能送进去的编号还给调用方。这里把这些编号保存在 `overflow` 里。此时只有当前函数持有通道，还没有人关闭它，所以收到 `.Closed` 就说明假设不成立。

`Channel.close(ch)` 之后不再接受新的编号，已有的 1 和 2 还在。两次 `recv()` 依次取出它们，第三次才得到 `ChannelClosed`。这时再用 `Channel.release(move ch)` 交还通道句柄。关闭通道和释放句柄有不同的时机，才能在关闭后继续读完队列。

`bounded_probe(2, 5)` 最终返回 `([1, 2], [3, 4, 5])`。这里用 `move` 把两个向量交给返回的元组。若把 `try_send` 换成会等空位的 `send`，第三次发送就再也等不到接收者了，唯一能接收的循环还在它后面。

## 下载和写入要同时运行

把发送和接收拆到不同的任务里，就可以安心地在队列满时等待。我们用两条通道连接三个步骤。

```text
                          ┌─ 下载任务 A ─┐
生成编号 ── jobs<u64> ────┤              ├── ready<Page> ── 写文件
                          └─ 下载任务 B ─┘
```

`jobs` 里只有编号，`ready` 里才有正文。为了单独观察写入速度的影响，这次直接构造 `"book #1"` 这样的文本模拟下载，用内存文件系统模拟磁盘，并在写入前加一段可控的延迟。

```rust
priv struct Page { id: u64, body: str }
```

两个下载任务从同一条 `jobs` 通道取编号。谁先拿到下一项，谁负责这一页。每个任务各持有一个通往 `ready` 的发送端，类型是 `Sink<Page>`，在代码里叫 `tx`。页面把编号和正文放在一起，哪怕第 2 页先到也不会写错文件名。

只看 `ready` 的长度会漏掉已经生成、还没送进通道的页面。为了知道积压了多少页，程序每生成一页就把计数加一，写完才减一。`in_flight` 记录当前页数，`peak` 保留见过的最大值。

```rust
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
```

`move tx` 让下载任务接管发送端，发完最后一页就负责释放它。`tx.send(move page)` 把页面交给通道。通道已满时，发送会等到有空位，当前任务也就不能去领下一个编号。

两个下载任务可能同时加一，写入任务还会减一，所以这里用原子计数器 `Atomic<u64>`。`fetch_add` 在一次原子操作中加一并返回旧值，传给 `record_peak` 时要把新生成的这一页算进去。这里的 `.Relaxed` 表示只要求这次计数更新是原子的，任务之间交接正文另有通道负责。

## 队列只能放两页，为什么会积压五页？

写入任务取走一页时，队列已经腾出一个空位，可那一页还在内存里。直到写入成功，程序才把计数减一。

如果写入失败，已经在等空位的下载任务就永远等不到下一次接收了。`errdefer` 预先登记一项清理操作，只有函数因错误退出时才关闭 `ready`，让这些发送者也能结束等待。

```rust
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
```

`sleep` 用来模拟一次慢写入。若等待被取消，`catch` 将它转成带文件路径的 I/O 错误，和 `write_text` 失败一样触发清理。

假设写入任务刚取走第一页，还在等那段延迟结束。此时就可能出现下面的情形。

| 页面 | 这时在哪里 |
|---|---|
| 1 | 写入任务已经取走，尚未写完 |
| 2、3 | 在容量为 2 的 `ready` 里等候 |
| 4、5 | 两个下载任务各生成了一页，都在等空位 |

到这里已经有 5 页。生成第 6 页之前，至少一个下载任务必须先完成发送。这又要求写入任务取走下一页，而它在那之前会先写完手里的页面。

所以这个程序生成后还没写完的页数最多是 `min(总页数, ready 容量 + 下载任务数 + 1)`。这个上限只适用于有界通道、每个任务一次持有一页的写法。`jobs` 里的编号没有正文，不计入页数。若每页大小不同，还得另算字节数。

记录峰值也有一次并发更新的问题。两个任务都看见旧峰值为 3，一个准备写 4，另一个准备写 5。如果直接赋值，最后写入的 4 可能覆盖 5。

```rust
priv fn record_peak(peak: std.sync.Atomic<u64>, current: u64) {
    let seen = peak.load(.Relaxed)
    while current > seen {
        let (actual, updated) = peak.compare_exchange(seen, current, .Relaxed, .Relaxed)
        if updated { break }
        seen = actual
    }
}
```

`compare_exchange` 只在峰值仍等于 `seen` 时写入 `current`。失败就拿实际值重新比较。这里的 `.Relaxed` 用于独立的统计计数。把页面安全地交给写入任务是通道的职责，不依靠计数器来通知对方正文已经就绪。

## 谁来告诉写入任务，最后一页已经到了？

两个下载任务不能各自在结束时关闭 `ready`。先结束的那个可能刚好把另一个还没发出的页面挡在门外。

Java 的 `ArrayBlockingQueue` 没有关闭操作。配套的 Java 程序让每个下载任务都发送一个带特殊编号的结束标记，写入任务收齐两个标记才退出。Blood 可以利用发送端本身的生命周期。**最后一个发送端释放时，通道自动关闭。**

下面是 `run_pipeline` 中负责启动和等待任务的代码。把开头的例子代进去，`total` 是 12 页，`workers` 是 2 个下载任务，两条通道的容量 `cap` 都是 2。注意 `ready.sink()` 先给主任务一个发送端。子任务还没全部启动时，这一份就能让通道保持开放。

```rust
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
```

先看只有一个生产者的 `jobs`。生产者把所有编号送出，再释放 `jobs_tx`。下载任务取完队列里剩下的编号，就会从 `recv` 得知不会再有新工作。

`ready` 有多个发送者。外层先保留一个 `ready_tx`，每个子任务启动后用 `Sink.share` 取得自己的一份。即使第一个任务很快结束，最后一个任务还没来得及启动，外层这份也能保持通道开放。内层 `scope` 等所有下载任务结束后才释放它。写入任务随后读完队列，返回实际写入数。

写入任务可能失败，所以 `Task.join(move writer)` 返回 `Result`。函数先把两个通道句柄都释放掉，再用 `result?` 传播失败。成功时，用 `written` 和 `max_in_flight.load(.Relaxed)` 构造统计结果。

### 如果第一个文件就写不了

没有人再读 `ready`，下载任务会堵在 `send` 上。主任务又在等着下载任务结束，写入错误便一直传不回来。这就是 `write_pages` 开头那句 `errdefer` 要解决的问题。

```rust
errdefer std.sync.Channel.close(ready)
```

`errdefer` 在函数因错误退出时执行清理。写入失败会关闭 `ready`，等候发送的下载任务因此收到错误，转而关闭 `jobs`。生产者也能从等待中返回。所有任务都结束后，调用方才能拿到最初的 I/O 错误。

## 动手练习

从仓库根目录进入[练习包](starter/)。先补 [pipeline.blood](starter/pipeline.blood)，再补 [main.blood](starter/main.blood)。

```sh
cd 17-channel/starter
blood check
blood test --list
blood test --tag step1
```

起点有 6 条测试。第一组 2 条都会失败。完成 `TODO(Step 1)` 时，除了容量 2、发送 5 次，还要考虑容量 4、只发送 2 次。通道没满就关闭，两个编号也应能按顺序取出。

在 `TODO(Step 2)` 实现 `run_pipeline`。可以自行拆出记录峰值、下载和写入函数。总页数为 0 时，直接返回两项都为 0 的统计结果。其余情况要求 `workers > 0` 且 `cap > 0`。

```sh
blood test --tag step1
blood test --tag step2
```

第二组 4 条[测试](starter/channel_tests.blood)分别检查文件内容、空输入、慢写入和写入失败。最后一条会预先创建名为 `book-1.txt` 的目录，预期返回 `.IsDir`。

`TODO(Step 3)` 的两个入口都先检查容量为 2 的通道能接收多少个编号，再运行 `run_pipeline(12, 2, 2, 10)`。`demo` 打印实测峰值，`compare` 只检查上限并打印稳定的结果。

```sh
blood run
blood run -- compare
blood run -- backpressure
```

一次默认运行的输出如下。峰值受调度影响，验收条件是全部写完且峰值不超过 5。

```text
probe accepted=2 overflow=3
written=12 cap=2 max_in_flight=5 bounded=true
```

`backpressure` 把写入延迟改为 15 毫秒。这次在 Blood 0.0.25 上，容量为 2 和 12 时分别观察到 5 和 12 页。把下载任务数改为 4，容量改为 1，再写一条测试验证上限为 6。

```sh
blood test
blood check
for f in pipeline.blood main.blood channel_tests.blood; do blood lint "$f"; done
blood build
diff -u pipeline.blood ../solution/pipeline.blood
diff -u main.blood ../solution/main.blood
```

### 复现写入失败时的等待

临时去掉 `write_pages` 的 `errdefer`，只运行那条故意写入失败的测试，并限制执行时间。

```sh
blood test -k "write error" --timeout 3
```

本次复测得到 `case timed out after 3000 ms`。恢复清理语句，再运行一次，验证调用方能收到错误。还可以把 `ready` 的容量临时设成 0。Blood 的 0 表示无界队列，这时 `jobs` 的容量仍然有限，生成的页面却可以全部堆在写入端。

回到章目录，运行 [`./lab.sh`](lab.sh) 对照通道和发送端各漏掉一次释放时的 `linear_not_consumed`。运行 [`./compare/run.sh starter`](compare/run.sh) 可以对照 [Java](compare/Pipeline.java)、[Go](compare/pipeline.go) 和 [Rust](compare/pipeline.rs) 如何结束接收循环。脚本比较的是写入数和是否满足上限，峰值不必完全相同。

[上一章 · 等待网络时谁占着线程](../16-io-concurrency/) · [目录](../README.md#章节目录) · [下一章 · 共享状态与互斥](../18-mutex/)
