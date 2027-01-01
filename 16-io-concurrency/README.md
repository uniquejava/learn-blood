# 16 · 等待网络时谁占着线程

[目录](../README.md#章节目录) · [上一章](../15-pool/) · [动手练习](#动手练习) · [下一章](../17-channel/)

第 08 章的下载器一次查询两本书。在本机运行，响应往往快到看不出串行和并发的差别。这次我们让程序自己启动一个图书服务，每次收到查询，故意等 40 毫秒再返回书名。查 16 本书，逐本查询光是等待就得花 640 毫秒。如果服务能同时处理 16 次查询，客户端最快只需等一轮。

客户端和服务端运行在同一个进程里，共用任务池。现在把任务池的宽度调到 2，让同一时刻最多有两个任务执行 Blood 代码。查完这 16 本书，得等几轮？

按上一章求和的经验，如果每个查询从开始到结束都要占用一个执行名额，16 次查询至少要排成 8 轮，光等待就得花 320 毫秒。这个推算的关键在于，任务等响应时，还占不占那个名额？

## 先把一次查询写清楚

服务接受 `GET /books/7`，返回 `{"id":7,"title":"Book #7"}`。查询一组编号时，调用方还要按原顺序得到图书，重复的编号也要保留。比如传入 `[7, 2, 7]`，第一项和第三项都应该是第 7 本书。

第 08 章下载文件时，遇到一本书下载失败还可以继续保存其他书。这里要交付一张完整的书单，少了任何一项，调用方都得知道哪里出了问题。

```rust
@derive(std.Json)
pub struct Book { id: u64, title: str }

pub enum FetchError {
    Http(http.ClientError),
    BadStatus(u16),
    BadJson(std.json.Bad),
}
```

第 10 章的端口错误只要区分名称。这里还要知道出错的细节，所以每个变体后面都写了它携带的数据类型。`BadStatus(u16)` 让程序能把实际状态码放进 `.BadStatus(404)`，另两个变体则分别保存客户端和 JSON 解码器给出的错误。比如服务器返回了 404 和一段纯文本，调用方最想知道的是 404。先解码就会把它误报成 JSON 错误。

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

`fetch_one` 里有个稍显绕远的写法。它用 `try` 把 `execute` 的失败收进 `Result`，`decode_book` 紧接着又用 `match` 把失败传出去。原因在于稍后的批量接口直接返回一组 `Result`。先把两种输入统一，三种查询方式就可以共用一套错误处理。

`decode_book` 接管一项结果，遇到 `.Err` 就把原始错误包进 `.Http`。即便成功拿到了响应，这个接口也只接受 200。正文转成文本和解码成 `Book` 是两次独立的转换，各自用 `catch` 把错误归到对应的变体。

在 `fetch_serial` 里，只有第 7 本书已解码并加入向量，才会去请求第 2 本。要让等待时间重叠，就得改变发出请求的时机。

## 一次交给客户端，还是每个任务查一本？

第 08 章用过 `execute_all`。把所有请求交给它，允许客户端同时推进多条连接。`max_in_flight` 限制尚未完成的请求数，结果按提交顺序排列。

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
```

对 `[7, 2, 7]` 来说，假如第 2 本先到，它仍然在结果向量的中间。`for result in move results` 依次取出每项的所有权，再交给 `decode_book`。整个批次返回后才开始这个循环。因此第二项解码失败时，第三次请求可能早已完成。

另一种写法可以原样复用 `fetch_one`。把请求编号的下标当作第 15 章的任务编号，每个任务查一本。

```rust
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

`for_n_bounded` 给闭包传入下标 `i`，同时最多运行 `limit` 个这样的任务。并发上限传 0 时，这里显式采用 HTTP 批量接口的默认值。闭包用 `try` 把每次查询的结果保留下来，让任务返回 `Result<Book, FetchError>`。最后一个循环仍按输入顺序收集图书，遇到错误就把它传给调用方。

这两段代码把不同的工作交给了并发执行。前一段让 HTTP 客户端管理一批请求，解码集中在批次返回后。后一段让每个任务负责一次完整查询，包括解码。两者底层都使用 `http.Client.Reactor`。

Java 的 `HttpClient` 也能写出这两种调用方式。可以先对每个请求调用 `sendAsync`，收齐所有 future 再依次取结果。也可以给每次同步 `send` 分配一个虚拟线程。后一种写法在单次调用里依然要等响应，其他请求却可以在此期间继续执行。

## 服务端能不能同时处理 16 个请求？

如果服务端每次只处理一个请求，无论客户端怎么写，16 次等待都得排成一列。实验把服务端的 `http.WorkerPool` 配置为 16 个并发处理请求的任务，每个请求在生成响应前都会等待一段时间。

```rust
std.tasks.sleep(std.time.millis(delay_ms)) catch {
    std.tasks.Cancelled {} => return .Reply(http.Response.status(503)),
}
.Reply(http.Response.json(200, Book { id, title: "Book #$id" }))
```

`sleep` 模拟等待。正常等完，`.Reply` 把一份 200 响应交回 HTTP 服务。如果等候期间任务被取消，`sleep` 会报告 `Cancelled`，处理函数改为返回 503。实验测量的是正常等完的情形。

这里有两个容易混淆的数。`http.WorkerPool` 的 16 表示服务端可以同时受理 16 个请求。任务池宽度 2 限制的是同时执行代码的任务数。服务端完全可以同时有 16 个请求在等这 40 毫秒过去。

服务绑定本机回环地址，由系统分配端口。每条连接只处理一次请求。客户端的计时从发起一组查询前开始，到返回图书向量为止，包含建立连接、等待和解码。服务启动、停止以及逐本核对结果都在计时之外。

这次在 macOS 15.7.4 arm64 上使用[课程指定的 Blood 版本](../README.md#快速上手)和发布构建。每种宽度运行三次，表中取各项中位数。

| 查询方式 | 任务池宽度 12 | 任务池宽度 2 |
|---|---:|---:|
| 串行 | 668 ms | 670 ms |
| 批量，最多 4 个请求 | 167 ms | 166 ms |
| 批量，最多 16 个请求 | 43 ms | 43 ms |
| 每个任务查一本，最多 16 个任务 | 43 ms | 43 ms |

先看表的第二行。16 个请求，每次至多发 4 个，分四轮，服务端等待约 160 毫秒。把请求上限放宽到 16，耗时就接近一轮。这里真正限制等待能重叠多少的是在途请求数。

最后一行比较意外。任务池宽度降到 2，每个任务仍然调用同步形式的 `fetch_one`，总耗时却只有 43 毫秒。开头算出的 320 毫秒，隐含了一个前提，即任务从开始查询到拿到响应一直占着执行名额。

`std.tasks.Tasks.width()` 报告的是同时执行任务代码的并行度上限。运行时能在许多标准库 I/O 等待期间把执行名额让给其他任务。原来的系统线程可能仍在等待，其他线程可以接着执行代码。于是，同一时刻可以有两个任务在执行，另有许多请求在等待响应。

这组数据说明请求的等待确实重叠了。它没有测量进程一共创建了多少条系统线程。换成阻塞式外部函数调用，也不能凭这个实验推断运行时一定能让出执行名额。

## 动手练习

从仓库根目录进入[练习包](starter/)。回环测试会自行启动本地服务，无须另开第 06 章的服务。[程序入口](starter/main.blood)和[回环测试](starter/io_tests.blood)都只访问本机的明文 HTTP 地址，因此都用 `tls.Disabled` 满足 `http.Client.Reactor` 对 `tls.Tls` 的要求。[依赖锁文件](starter/package.lock)固定了 `http` 和 `tls` 的源码版本。

```sh
cd 16-io-concurrency/starter
blood check
blood test --list
blood test --tag step1
```

起点列出 7 条测试，第一组 3 条都失败。先在 [client.blood](starter/client.blood) 实现查询。`request`、`decode_book` 和 `fetch_one` 需要自行提取，练习文件只给了三个公开函数的签名。

| 位置 | 验证方法 |
|---|---|
| `TODO(Step 1)` | `blood test --tag step1` 的 3 条测试检查串行结果的顺序、404 和损坏的 JSON |
| `TODO(Step 2)` | `blood test --tag step2` 的 4 条测试检查批量查询、重复编号、各类错误和两次真实回环实验 |

在 [main.blood](starter/main.blood) 补上 `TODO(Step 3)`。已有的 `with_server` 会把服务地址传入。`demo` 用 `book_ids(8)` 和上限 8 做一次批量查询，取 `std.perf.now_ns()` 记录起点，用 `elapsed_ms(start)` 算出耗时。`compare` 分别用三种写法查 16 本。用 [benchmark.blood](starter/benchmark.blood) 里的 `verify` 检查每一本的编号和书名。

```sh
blood run
blood run --release -- compare
```

默认运行显示任务池宽度和耗时，中间一行应为 `fetched=8 first=Book #1 last=Book #8`。`compare` 把服务延迟设为 25 毫秒，只核对结果。

```text
serial count=16 first=Book #1 last=Book #16
reactor count=16 first=Book #1 last=Book #16
tasks count=16 first=Book #1 last=Book #16
```

完整检查后，可以分别对照[客户端](solution/client.blood)和[入口](solution/main.blood)。[服务端](starter/server.blood)和计时程序都已提供。

```sh
blood test
blood check
for f in client.blood main.blood server.blood benchmark.blood io_tests.blood; do blood lint "$f"; done
blood build
diff -u client.blood ../solution/client.blood
diff -u main.blood ../solution/main.blood
```

### 复测两种并行度

```sh
BLOOD_THREADS=12 blood run --release -- bench
BLOOD_THREADS=2 blood run --release -- bench
```

各跑三次，先核对表头里的 `requests=16 delay_ms=40` 和 `width`，再比较中位数。可以单独把批量请求的上限改成 8。要是客户端和服务端都没有其他瓶颈，16 次请求需要几轮等待？

从章目录运行 `./compare/run.sh starter`，用 [Java 21 虚拟线程](compare/VirtualFetch.java)、[Go](compare/goroutine_fetch.go) 和 [Rust](compare/std_fetch.rs) 核对输出。脚本比较三行结果，不能用来给不同运行时的调度效率排序。

[上一章 · 任务池与结构化并发](../15-pool/) · [目录](../README.md#章节目录) · [下一章 · Channel 与背压](../17-channel/)
