# 08 · 并发下载两本书

[目录](../README.md#已有章节) · [上一章](../07-sqlite/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../09-injection/)

这一章我们写一个并发下载器：同时发起两个 HTTP 请求去拉两本书，哪怕其中一本挂了，另一本也要照样落盘保存（单次请求的基础写法我们在[第 05 章](../05-client/)学过，本地联调的服务端在[第 06 章](../06-api/)）。

## 先看成品效果

先把[第 06 章的参考答案服务](../06-api/solution/)启动起来，再运行下载器，终端会打印下载统计并生成 `book-1.json` 和 `book-2.json`：

```sh
saved 2/2
```

打开两个文件，里面分别是从服务端拉回来的两本书 JSON：

```json
{"id":1,"title":"Blood"}
{"id":2,"title":"Java"}
```

想提前体验成品效果？可以先开两个终端运行 `solution/`：

```sh
# 终端 A：启动 06-api 服务端
cd 06-api/solution
blood run
```

```sh
# 终端 B：运行 08-download 成品
cd 08-download/solution
blood run
cat book-1.json book-2.json
```

试完记得回到 `08-download/`，进入 `starter/` 亲手实现并发下载与部分失败隔离。

---

## 准备工作：进入 `starter/` 确认起点

打开 [starter/](starter/) 目录，里面有三个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明外部依赖 `http`（`source: .Blood`）以及网络/调度能力授权 `grants`。
- [starter/package.lock](starter/package.lock)：依赖锁文件，固定 `http` 包版本。
- [starter/main.blood](starter/main.blood)：源码骨架，留好了 `download` 和 `main` 的 `TODO(Step N)` 占位与两条测试。

> **关于联网拉取依赖的说明**：本章依赖外部包 `http`。首次运行 `blood check` / `blood test` / `blood run` 时需要联网从 GitHub 拉取并缓存依赖；缓存到本地后就可以离线运行了。

先进入 `starter/` 检查起步状态：

```sh
cd 08-download/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 2 条 `@tag("step1")` 测试：

- `downloads both books when both succeed`
- `one failed request does not discard the other`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关**！卡壳时随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `download`——并发批量请求并只保存成功的响应

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `download` 函数。

### 写什么

把 `download` 补全如下：

```rust
priv fn download() -> u64 needs { http.Client, std.sys.Fs } fails { std.sys.IoError } {
    let requests: Vec<http.ClientRequest> = []
    for id in 1..=2 {
        let url = "http://127.0.0.1:18766/books/$id"
        requests.push(http.ClientRequest.get(url)
            .with_timeout(http.ClientTimeout { total_ms: 5000 })
            .with_max_response_bytes(65536))
    }
    // 返回顺序与请求顺序相同，即使第二个请求先完成。
    let results = http.Client.execute_all(requests.view_of(), 2)
    let saved: u64 = 0
    for i in 0..results.len() {
        if results[i] is .Ok(response) {
            if response.is_ok() {
                let path = "book-${i + 1}.json"
                std.sys.Fs.write(path, response.bytes().to_vec())?
                saved += 1
            }
        }
    }
    saved
}
```

### 为什么这样写

1. **闭区间 `1..=2` 与请求防御上限**：`1..=2` 会依次取 `1` 和 `2`（与不含右端点的 `0..results.len()` 不同）。每个请求除了 5000 毫秒超时，还加上了 `.with_max_response_bytes(65536)`，把单份响应体积限制在 64 KiB 以内，防止服务端返回超大体积把内存撑爆。
2. **`execute_all` 并发执行并保证顺序对齐**：`http.Client.execute_all(requests.view_of(), 2)` 的第二个参数 `2` 是最大并发数（改成 `1` 就会变成串行排队）。即使第二个请求在网络上先返回，返回的 `results` 数组依然严格按照 `requests` 的下标排列，`results[0]` 永远对应第 1 本书、`results[1]` 永远对应第 2 本书。
3. **两层 `if` 各自挡住不同层面的失败**：
   - 外层 `if results[i] is .Ok(response)`：挡掉网络不通、连接被拒绝或超时等传输层错误（这些在 `results[i]` 里是 `.Err(...)`）；
   - 内层 `if response.is_ok()`：挡掉虽然连上了服务器、但对方返回 `404` 或 `503` 等非 2xx 状态码的情况。
   只有两关都过，才会把正文落盘并把 `saved` 加 1；失败的那一本既不写入空文件，也不会覆盖磁盘上原本已经存在的旧文件。
4. **为什么写 `response.bytes().to_vec()`**：`response.bytes()` 返回的是借用的字节切片视图，调用 `.to_vec()` 会复制一份拥有独立所有权的 `Vec<u8>` 交给 `std.sys.Fs.write` 写入磁盘（下载器按原样落盘，不去解析 JSON 合法性）。只有在写本地文件本身出 I/O 错时，行尾的 `?` 才会中断整个下载过程。
5. **用 `MemFs` + `Stub` 在内存里测部分失败**：`step1` 测试通过 `provide { std.sys.MemFs, http.Client.Stub(.empty()) }`（结合了[第 03 章](../03-config/)的内存文件系统和[第 05 章](../05-client/)的 HTTP 测试桩）模拟第 1 本 `503`、第 2 本 `200` 的场景，验证只写出了 `book-2.json` 而没有写出 `book-1.json`。

### 怎么验证

运行第 1 步测试：

```sh
blood test --tag step1
```

预期 2 条测试全部通过（`passed=2 failed=0`）。

> **常见小坑**
> - 注意 `for id in 1..=2` 中间是 `..=`（包含 `2`），如果误写成 `1..2` 就只会发 1 个请求。
> - 落盘路径 `"book-${i + 1}.json"` 别忘了 `+ 1`，因为 `results` 的下标 `i` 从 `0` 开始。

---

## Step 2：实现 `main`——装配 `PoolTasks` 与 `Client.Reactor`

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `main` 函数。

### 写什么

把 `main` 补全如下：

```rust
pub fn main() -> u8 fails { std.sys.IoError } {
    provide { std.sys.Host, std.tasks.PoolTasks, http.DnsLookup } {
        let config = http.ClientReactorConfig { allow_http: true, allow_private_ips: true }
        provide { http.Client.Reactor(config) } {
            let saved = download()?
            std.sys.Stdio.write_out("saved $saved/2\n")?
            if saved == 2 { 0 } else { 1 }
        }
    }
}
```

### 为什么这样写

1. **为什么要用 `PoolTasks` 和 `http.Client.Reactor`**：我们在[第 05 章](../05-client/)发单次请求时用的是 `ClientFetch`；而并发批量请求 `execute_all` 需要由异步任务池 `std.tasks.PoolTasks` 配合事件驱动客户端 `http.Client.Reactor(config)` 来调度并发在途连接。和第 05 章一样，`config` 打开了 `allow_http: true` 与 `allow_private_ips: true`，以允许访问本机 `http://127.0.0.1:18766`。
2. **用 `-> u8` 返回准确的进程退出码**：和[第 04 章](../04-todo/)一样，`main` 返回的 `u8` 就是命令行的退出码——只有 `saved == 2` 两本全部落盘才返回 `0`，只下到一本或一本都没下到都返回 `1`，方便外层脚本判断整体是否成功。

### 怎么验证

先检查编译：

```sh
blood check
```

接着在终端 A 启动[第 06 章的参考答案服务](../06-api/solution/)，再到终端 B 运行本章下载器并查看输出文件：

```sh
# 终端 A
cd 06-api/solution
blood run
```

```sh
# 终端 B
cd 08-download/starter
blood run
cat book-1.json book-2.json
```

预期终端 B 输出：

```text
saved 2/2
{"id":1,"title":"Blood"}{"id":2,"title":"Java"}
```

试完后记得回终端 A 按 `Ctrl+C` 停止服务端。你也可以故意停掉服务端后再跑一次 `blood run` 试试：程序会输出 `saved 0/2`，且 `echo $?` 为 `1`。

---

## 最终验收

在 `08-download/starter` 目录下跑完四项门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood build
```

全部通过后，对比一下你的代码和参考答案：

```sh
diff -u main.blood ../solution/main.blood
```

---

## Java / Rust 对照

把“同时发起两个请求并分别处理各自的成功与失败”放在三种语言里对照看看：

```java
// Java (CompletableFuture)
var first = client.sendAsync(req1, HttpResponse.BodyHandlers.ofByteArray());
var second = client.sendAsync(req2, HttpResponse.BodyHandlers.ofByteArray());
CompletableFuture.allOf(first, second).join();
```

```rust
// Rust (futures::future::join_all / reqwest)
let results = join_all(requests.into_iter().map(|r| client.execute(r))).await;
for (i, res) in results.into_iter().enumerate() {
    if let Ok(resp) = res {
        if resp.status().is_success() { /* write file */ }
    }
}
```

- **部分失败处理**：Java 的 `CompletableFuture.allOf(...).join()` 只要其中任何一个 Future 异常结束就会直接抛出异常，想容忍单条失败得自己分别 `.handle(...)` 包装；Rust 的 `join_all` 和 Blood 的 `execute_all` 都为每个请求保留了独立的 `Result`，且严格按请求提交顺序返回，写“能救几本救几本”的批量下载逻辑非常直接。

---

## 课后挑战

试着在 `starter/main.blood` 上完成下面几个扩展练习：

1. **体验并发上限**：把 `execute_all(..., 2)` 的并发上限改成 `1`，再改回 `2`。先用 `blood build` 编译成可执行文件，启动 `06-api` 服务后用 `time ./lesson08` 各自跑几次对比一下内容和耗时（本机回环响应太快，未必看得出明显提速，如实记录观察结果即可）。
2. **多请求一本不存在的书**：把循环范围改成 `1..=3`，[第 06 章的服务端](../06-api/)保持只有 2 本书不动，同时更新成功计数输出（`saved $saved/3`）和退出码判断（`if saved == 3 { 0 } else { 1 }`）。
   - **自测**：启动服务端后运行应输出 `saved 2/3`、退出码为 `1`，且不会写出 `book-3.json`；再在 `main.blood` 里用 `Stub` 为这个 3 本缺 1 本的场景补一条测试并跑通 `blood test`。

### 进阶练习 · 用 Channel 交接下载结果

运行 `blood guide concurrency` 读一下 Channels 小节，试着把“写文件”的工作拆给另一个独立任务：下载方把书号和拥有所有权的 `Vec<u8>` 塞进 `std.sync.Channel`，写入方收到后按书号保存。动手前不妨先思考一下：为什么这里不能只传借用视图 `response.bytes()`，而必须传 `Vec<u8>`？

- **自测**：用 `Stub` 模拟第 2 本返回 `200`、第 1 本返回 `503`，确认最终只写出 `book-2.json`，而且所有消息发完关闭通道后，写入方能干脆退出，不会一直阻塞等待下一条。
