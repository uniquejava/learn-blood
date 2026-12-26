# 16 · 等待网络时谁占着线程

[目录](../README.md#章节目录) · [上一章](../15-pool/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../17-channel/)

[第 15 章](../15-pool/)里，任务池用 12 条工作线程把 64 块纯 CPU 计算压到了 0.2 毫秒出头。可换成**网络请求**，情况立刻掉了个个儿：发一个 HTTP 请求，CPU 真正干活（拼请求头、解 JSON）加起来还不到 1 毫秒，剩下 99% 的时间全在干等对端回包。

这一章我们在本机进程里拉起一个“每条请求固定慢 40 毫秒”的本地图书服务，一次拉取 **16 本书**，把串行请求、`http.Client.Reactor`（`execute_all`）和 `std.tasks.for_n_bounded` 三种写法放在同一台尺子上实测——你会亲眼看到总耗时从 **664 ms** 一路压到 **43 ms**（约 **15.4 倍**提速），哪怕把任务池并行宽度手动压到 `BLOOD_THREADS=2`，16 个并发请求依然只要 **42–44 ms**！

> 本章复用[第 08 章](../08-download/)相同的 `http` 包与 `package.lock`，如本机已有缓存可直接离线运行。

## 先看成品效果

默认 `demo` 模式会在本地随机空闲端口（`127.0.0.1:0`）起一个延迟 40 ms 的图书服务，用 `fetch_reactor` 并发拉取 8 本书后自动关闭服务：

```text
width=12
fetched=8 first=Book #1 last=Book #8
elapsed=45ms
```

8 条各慢 40 ms 的请求，总共只花了约 **45 ms**！

另外两种模式可以核对 16 本书在串行、`Reactor` 和 `Tasks` 三种写法下的输出一致性，并跑一遍 40 ms 延迟下的完整耗时对比：

```sh
cd 16-io-concurrency/solution
blood run
blood run --release -- compare
blood run --release -- bench
```

体验完成品记得回到 `16-io-concurrency/`，我们从 `starter/` 起步，分 3 步把串行、Reactor 并发和任务池限流并发全部写出来。

---

## 准备工作：认识目录结构并确认起点

打开 [16-io-concurrency/](.) 目录，看看这一章的完整布局：

- [starter/package.blood](starter/package.blood) 与 [starter/package.lock](starter/package.lock)：声明包名 `lesson16`、工具链 `0.0.23` 与 `http` 依赖（锁文件与第 08 章保持一致）。
- [starter/server.blood](starter/server.blood)：**已经完整为你准备好的本地慢速 HTTP 服务**（基于 `http.BoundServer` + `http.WorkerPool` 绑定 `127.0.0.1:0` 动态端口，支持 16 路并发响应 `/books/{id}`，并在客户端结束后自动关闭和回收）。
- [starter/client.blood](starter/client.blood)：客户端模块，**已经保留好了 `Book` 和 `FetchError` 定义**，留出了 Step 1（`fetch_serial`）和 Step 2（`fetch_reactor`、`fetch_tasks`）的 `TODO`。
- [starter/main.blood](starter/main.blood)：主程序入口，**已经保留好了 `main()` 与 `http.Client.Reactor` 注入壳**，留出了 Step 3 的 `demo` 与 `compare`。
- [starter/benchmark.blood](starter/benchmark.blood)：**已经完整保留好的耗时测量模块**（对比 16 个请求在 `serial`、`reactor max=4`、`reactor max=16`、`tasks max=16` 下的毫秒数）。
- [starter/io_tests.blood](starter/io_tests.blood)：独立测试文件，包含 7 条分步单元测试（前半段用 `http.Client.Stub` 零等待离线测试，后半段直连本地真实回环服务）。
- [compare/](compare/)：[VirtualFetch.java](compare/VirtualFetch.java)（Java 21 虚拟线程）、[goroutine_fetch.go](compare/goroutine_fetch.go)（Go goroutine）、[std_fetch.rs](compare/std_fetch.rs)（Rust）与四语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 16-io-concurrency/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 7 条分步测试：

- `@tag("step1")`：`serial returns books in request order`、`serial checks status before decoding`、`serial rejects invalid JSON`
- `@tag("step2")`：`reactor preserves order and duplicates across batches`、`reactor propagates status, JSON and transport errors`、`reactor and tasks fetch eight books over loopback`、`tasks propagate a real 404 and release the server`

> **动手前先跑一次 `blood test --tag step1` 看到 3 条全红是正常的，补全代码变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `client.blood` 实现 `fetch_serial`——先把单请求的校验与解码打牢

和[第 05 章](../05-client/)相比，这一步我们把“发请求 → 查状态码 → 解 JSON”收拢进两个干净的辅助函数 `request` 和 `decode_book`，把传输错误、非 200 状态码和 JSON 损坏清晰映射到同一个 `FetchError` 枚举里：

```rust
pub enum FetchError {
    Http(http.ClientError),
    BadStatus(u16),
    BadJson(std.json.Bad),
}
```

### 改哪里

打开 [starter/client.blood](starter/client.blood)，在 `FetchError` 下方补充辅助函数并实现 `// TODO(Step 1)` 处的 `fetch_serial`。

### 写什么

```rust
priv fn request(base: str, id: u64) -> http.ClientRequest {
    http.ClientRequest.get("$base/books/$id")
        .with_timeout(http.ClientTimeout { total_ms: 5000 })
        .with_max_response_bytes(65536)
}

priv fn decode_book(move result: Result<http.ClientResponse, http.ClientError>) -> Book fails { FetchError } {
    let response = match result {
        .Ok(value) => value,
        .Err(err) => fail .Http(err),
    }
    if response.status != 200 { fail .BadStatus(response.status) }
    let body = response.text() catch { err => fail .Http(err) }
    std.json.decode<Book>(body) catch { err => fail .BadJson(err) }
}

priv fn fetch_one(base: str, id: u64) -> Book needs { http.Client } fails { FetchError } {
    decode_book(try http.Client.execute(request(base, id)))?
}

pub fn fetch_serial(base: str, ids: Vec<u64>) -> Vec<Book> needs { http.Client } fails { FetchError } {
    let books: Vec<Book> = []
    for id in ids { books.push(fetch_one(base, id)?) }
    books
}
```

### 为什么这样写

1. **先判状态码再解 JSON**：遇到 404 或 503 时响应体往往是纯文本 `"missing"` 或 `"busy"`，先检查 `response.status != 200` 就能立刻返回 `.BadStatus(404)`，不会误报成 `.BadJson`。
2. **`decode_book` 直接接收 `Result<http.ClientResponse, http.ClientError>`**：这样无论来自单次的 `try http.Client.execute(...)`，还是来自下一步批量接口 `http.Client.execute_all(...)` 返回的结果数组，都能复用同一套解码与报错逻辑！

### 怎么验证

在 `16-io-concurrency/starter` 目录下运行第 1 步的 3 条测试（全走 `http.Client.Stub`，瞬间完成）：

```sh
blood test --tag step1
```

预期 3 条测试全部通过。

---

## Step 2：在 `client.blood` 实现 `fetch_reactor` 和 `fetch_tasks`——两种 I/O 并发路径

现在来看同一批网络请求在 Blood 里的两种并发驱动方式：

```text
路径 A · fetch_reactor（事件循环多路复用）
  全部 ClientRequest ──► http.Client.execute_all(requests, max_in_flight)
                         单个 HTTP Reactor 事件循环同时推进多条连接，按输入顺序返回全部结果

路径 B · fetch_tasks（任务池扇出）
  ids.len() 个任务 ───► std.tasks.for_n_bounded(n, limit) { i => try fetch_one(...) }
                         由 Tasks 调度多条并发任务，每条任务在等 I/O 时出让执行槽位
```

### 改哪里

打开 [starter/client.blood](starter/client.blood)，找到带 `// TODO(Step 2)` 注释的 `fetch_reactor` 和 `fetch_tasks`。

### 写什么

补全这两个函数：

```rust
pub fn fetch_reactor(base: str, ids: Vec<u64>, max_in_flight: u64) -> Vec<Book>
    needs { http.Client } fails { FetchError } {
    let requests: Vec<http.ClientRequest> = []
    for id in ids { requests.push(request(base, id)) }
    let results = http.Client.execute_all(requests.view_of(), max_in_flight)
    let books: Vec<Book> = []
    for result in move results { books.push(decode_book(move result)?) }
    books
}

pub fn fetch_tasks(base: str, ids: Vec<u64>, max_in_flight: u64) -> Vec<Book>
    needs { std.tasks.Tasks, http.Client } fails { FetchError } {
    let limit = if max_in_flight == 0 { http.CLIENT_DEFAULT_BATCH_MAX_IN_FLIGHT } else { max_in_flight }
    let results = std.tasks.for_n_bounded<Result<Book, FetchError>>(ids.len(), limit) { i =>
        try fetch_one(base, ids[i])
    }
    let books: Vec<Book> = []
    for result in move results {
        match result {
            .Ok(book) => books.push(move book),
            .Err(err) => fail err,
        }
    }
    books
}
```

### 为什么这样写

1. **为什么 `fetch_reactor` 的 `needs` 里甚至不需要 `std.tasks.Tasks`？**
   `http.Client.execute_all` 把并发多路复用封装在了 `http.Client.Reactor` 层内部；调用方只需要交出请求切片和并发上限 `max_in_flight`，就能拿回**与输入严格同序**的结果向量（哪怕第 8 个请求比第 1 个先回包）。
2. **`fetch_tasks` 怎么把错误安全带出任务闭包？**
   `std.tasks.for_n_bounded` 的闭包本身不带 `fails` 通道，所以用 `try fetch_one(...)` 把每次调用转成 `Result<Book, FetchError>` 装进返回值数组，等所有受限任务结束后再统一检查并 `fail err`。同时把 `max_in_flight == 0` 兜底成默认批量并发数 `http.CLIENT_DEFAULT_BATCH_MAX_IN_FLIGHT`，满足 `for_n_bounded` 要求上限大于 0 的前置条件。
3. **两条路径在并发模型上有什么区别？**
   - 当你只是批量发一批同构 HTTP 请求时，`fetch_reactor`（`execute_all`）最轻量，由 HTTP Reactor 事件循环直接复用连接与 I/O 事件；
   - 当每个并发分支除了 HTTP 还要穿插别的业务逻辑（比如先查库、再发请求、再写缓存）时，`fetch_tasks`（`for_n_bounded` / `scope`）更灵活。

### 怎么验证

运行第 2 步的 4 条测试：

```sh
blood test --tag step2
```

预期 4 条测试全部通过——前 2 条用 `http.Client.Stub` 验证顺序保持与错误传播，后 2 条会拉起真正的本地回环慢速服务（5 ms 延迟），验证乱序 ID、完整响应头、404 传播以及服务零泄漏关闭！

---

## Step 3：在 `main.blood` 实现 `demo` 和 `compare`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `demo` 和 `compare` 函数（`main()` 已经用 `with_server` 包好了服务启停与 `http.Client.Reactor` 注入）。

### 写什么

补全 `demo`、`summary` 和 `compare`：

```rust
priv fn demo(base: str) -> str needs { http.Client, std.tasks.Tasks } fails { FetchError } {
    let ids = book_ids(8)
    let start = std.perf.now_ns()
    let books = fetch_reactor(base, ids, 8)?
    let ms = elapsed_ms(start)
    verify(books, 8)
    let output = "width=${std.tasks.Tasks.width()}\n"
    output.push("fetched=${books.len()} first=${books[0].title} last=${books[7].title}\n")
    output.push("elapsed=${ms}ms\n")
    output
}

priv fn summary(label: str, books: Vec<Book>) -> str {
    verify(books, 16)
    "$label count=${books.len()} first=${books[0].title} last=${books[15].title}\n"
}

priv fn compare(base: str) -> str needs { http.Client, std.tasks.Tasks } fails { FetchError } {
    let ids = book_ids(16)
    let output = summary("serial", fetch_serial(base, ids)?)
    output.push(summary("reactor", fetch_reactor(base, ids, 16)?))
    output.push(summary("tasks", fetch_tasks(base, ids, 16)?))
    output
}
```

### 怎么验证

在 `16-io-concurrency/starter` 目录下依次检查并跑通三种模式：

```sh
blood check
blood run
blood run --release -- compare
blood run --release -- bench
```

预期 `blood run --release -- compare` 输出：

```text
serial count=16 first=Book #1 last=Book #16
reactor count=16 first=Book #1 last=Book #16
tasks count=16 first=Book #1 last=Book #16
```

---

## 实测对比：16 条 40 ms 请求，等待 I/O 时到底发生了什么？

来看 `blood run --release -- bench` 在 16 个并发请求、每个服务端固定睡 40 ms 下的真实耗时。

### 本机实测参考

测试环境：macOS arm64、12 逻辑核（`width=12`）、Blood 0.0.23。对同一个 Release 程序连跑三次：

| 方案 | 第一次 ms | 第二次 ms | 第三次 ms | 中位数 ms | 相对串行加速 |
|---|---:|---:|---:|---:|---|
| `serial`（串行 1 路） | 662 | 668 | 664 | **664** | 1.0× |
| `reactor max=4`（限流 4 路） | 166 | 165 | 166 | **166** | **4.0×** |
| `reactor max=16`（并发 16 路） | 43 | 42 | 43 | **43** | **15.4×** |
| `tasks max=16`（任务池 16 路） | 43 | 42 | 45 | **43** | **15.4×** |

再做个更有意思的实验——把环境变量 `BLOOD_THREADS=2` 传给同一个程序，把任务池并行宽度强行压到 **2**：

```sh
BLOOD_THREADS=2 blood run --release -- bench
```

实测结果：

```text
requests=16 delay_ms=40 width=2
serial 664ms
reactor max=4 168ms
reactor max=16 42ms
tasks max=16 44ms
```

**即使 `width=2`，16 条各慢 40 ms 的请求依然在 42–44 ms 内全部回来了！** 如果每条任务都在死死占着仅有的 2 个执行槽位干等网络，那 16 条请求至少得跑 8 轮 = 320 ms。为什么实际只要 1 轮（~43 ms）？

- **`reactor max=16`**：`http.Client.Reactor` 用非阻塞 I/O 事件循环把 16 条 socket 的读写多路复用到一起，等包期间根本不需要为每条请求霸占执行线程。
- **`tasks max=16`**：Blood 任务池在遇到标准库 I/O、通道或锁等待时，会把当前任务的**执行槽位（slot）借给其他就绪任务**。不过这里也要说清楚一个细节：`Tasks.width()` 表示的是“允许同时执行 Blood 代码的并发宽度”，阻塞时运行时可能会借助额外的载体线程承接系统调用，所以 `width=2` 说明“仅 2 个执行槽位就能顺利调度 16 个等待 I/O 的任务”，但不代表整个操作系统进程里真的只有 2 条 OS 线程。

---

## 最终验收

在 `16-io-concurrency/starter/` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood lint client.blood
blood lint server.blood
blood lint benchmark.blood
blood lint io_tests.blood
blood build
```

7 条测试、五个 `.blood` 文件 lint 与构建全绿后，回到 `16-io-concurrency/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java 虚拟线程、Go Goroutine 与 Rust 对照

在 `16-io-concurrency/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 21+、Go 与 Rust 2021+），四门语言会各自起一个本地延迟服务并发拉取 16 本书并核对输出完全一致：

```sh
# 用参考答案 solution/ 对照
./compare/run.sh

# 用你自己写好的 starter/ 对照
./compare/run.sh starter
```

- **Java 21+ · 虚拟线程（Virtual Threads）**：
  [compare/VirtualFetch.java](compare/VirtualFetch.java) 用 `Executors.newVirtualThreadPerTaskExecutor()` 给每个请求派一条虚拟线程，代码写起来还是熟悉的同步 `httpClient.send(...)`，底层在阻塞 I/O 时自动从平台载体线程卸载（unmount），把载体线程让给别人。
- **Go · Goroutine + `net/http`**：
  [compare/goroutine_fetch.go](compare/goroutine_fetch.go) 直接用 `go func()` 搭配 `sync.WaitGroup` 扇出 16 个请求，Go 运行时的网络轮询器（netpoller）会在 socket 等待时自动挂起 goroutine、复用少量 OS 线程。
- **Rust · 标准库线程 vs Tokio 异步运行时**：
  为了不依赖外网 crate，[compare/std_fetch.rs](compare/std_fetch.rs) 用标准库阻塞线程完成了同构对照；而在真实 Rust 网络服务里，通常会引入 Tokio（`async`/`await` + `tokio::spawn` / `buffer_unordered`）把高并发等待折叠到少量工作线程上的事件循环里。

| 对比维度 | Java 21（虚拟线程） | Go（goroutine） | Rust（Tokio 生态） | Blood 0.0.23（`Reactor` + `Tasks`） |
|---|---|---|---|---|
| 写起来像同步还是异步？ | 同步阻塞写法 | 同步阻塞写法 | 需标记 `async`/`await`（函数染色） | 同步直觉写法（无 `async` 染色） |
| 批量 HTTP 并发 | 虚拟线程 + `HttpClient` | goroutine + `WaitGroup` / 信号量 | `futures::stream::buffer_unordered` | `http.Client.execute_all` 或 `for_n_bounded` |
| 离线无网络单测 | 需自行抽象或起 mock server | `httptest.NewServer` | 需 mock trait 或本地 server | 原生 `provide { http.Client.Stub }` 零端口瞬测 |

---

## 课后挑战

做完主流程后，可以继续在 `starter/` 里尝试下面三个练习：

1. **试试单线程宽度 `BLOOD_THREADS=1`**：在 `starter/` 里运行 `BLOOD_THREADS=1 blood run --release -- bench` 和 `BLOOD_THREADS=1 blood test --tag step2`，看看把任务宽度压到 1 之后，`reactor max=16` 和 `tasks max=16` 各自跑出多少毫秒。
2. **加一个 2 路限流档位**：在 `starter/benchmark.blood` 里加一行 `measure("reactor max=2", ...)`，提前心算一下 16 条 40 ms 请求在 2 路并发下大概需要多少毫秒（提示：`16 / 2 × 40 ms`），再跑 `bench` 核对你的预测。
3. **看看局部失败怎么处理**：回忆[第 08 章](../08-download/)和本章的差别——第 08 章遇到单本书 503 时照常保存另一本成功的书，而本章 `fetch_reactor` 遇到任何一本失败就整体 `fail`。想一想什么场景需要“整体原子失败”，什么场景适合“部分成功继续写盘”？

如果想翻看本机 HTTP 客户端批量执行与 Reactor 配置的完整文档，可以在 `starter/` 目录运行：

```sh
blood show --docs http.Client.execute_all
blood show http.ClientReactorConfig
blood show http.BoundServer
```

---

现在我们既能把多核算力榨干，也能把几十路网络等待压成一轮回包时间。可一旦上游并发拉数据的速度远超下游写磁盘的速度，内存里就会开始积压——[第 17 章](../17-channel/)我们就用有界 Channel 搭起带**背压**的三段流水线，让慢消费者优雅地拖住快生产者。
