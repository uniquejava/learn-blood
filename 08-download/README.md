# 08 · 并发下载两本书

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../07-sqlite/) · [源码](main.blood) · [服务端](../06-api/) · [下一章](../09-injection/)

这一章来写一个并发下载器：同时发起两个 HTTP 请求去拉两本书，哪怕其中一本挂了，另一本也要照样落盘保存（单次请求的基础写法可参考[第 5 章](../05-client/)，本地联调的服务端在[第 6 章](../06-api/)）。

## 一次发出两个请求

先到 [06-api](../06-api/) 启动书架服务（`blood run`），然后另开一个终端切到 `08-download` 跑下载器：

```sh
blood run
cat book-1.json
cat book-2.json
```

顺利的话终端会打出 `saved 2/2`，目录下也多了两个 JSON 文件，里面的书名分别是 Blood 和 Java。测试完记得回服务端那边按 `Ctrl+C`。

来看看并发请求是怎么发出去的：

```blood
let requests: Vec<http.ClientRequest> = []
for id in 1..=2 {
    let url = "http://127.0.0.1:18766/books/$id"
    requests.push(http.ClientRequest.get(url)
        .with_timeout(http.ClientTimeout { total_ms: 5000 })
        .with_max_response_bytes(65536))
}
let results = http.Client.execute_all(requests.view_of(), 2)
```

`1..=2` 表示包含两端的闭区间，也就是 `1` 和 `2`。每个请求设了 5 秒超时和 64 KiB 的响应大小上限。`execute_all` 第二个参数 `2` 用来限制同时在途的请求数——如果把它改成 `1`，就会老老实实排着队一个个发。代码里用的是 `http.Client.Reactor`，专门配合并发地往这个固定本机地址发请求。

## 按请求顺序保存文件

有意思的是，哪怕第二本书先下完，`results[0]` 对应的依然是第一本书。`execute_all` 会等整批请求都结束，再严格按请求时的顺序把结果交回来：

```blood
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
```

为什么要套两层 `if` 判断？其实各司其职：第一层 `is .Ok(response)` 挡掉的是“根本没连上或超时”这种网络错误；就算连上了，对方还可能回一个 `503` 之类的错误状态码，这就靠第二层 `response.is_ok()` 来过滤。`to_vec()` 会把借来的字节视图复制成一份独立数据写进文件，下载器本身直接原样落盘，不去检查里面是不是合法 JSON。

## 只下载成功一本

如果第一本返回 200、第二本返回 503，结果会怎样？在测试里用上 `MemFs`，不用碰真实磁盘就能验证到底写出了哪些文件：

```blood
test "only the first download succeeds" {
    provide { std.sys.MemFs, http.Client.Stub(.empty()) } {
        http.ClientStubCtrl.on_get("/books/1", 200, "{}")
        http.ClientStubCtrl.on_get("/books/2", 503, "busy")
        assert download()? == 1
        assert std.sys.Fs.read_text("book-1.json")? == "{}"
        assert !std.sys.Fs.exists("book-2.json")?
    }
}
```

[源码里的测试](main.blood)正好把这两个状态码反过来配，结果也就只写出了 `book-2.json`。`Stub` 很适合测保存逻辑和部分失败分支，不过真要测并发耗时还得靠真实客户端。

实际运行程序时，只要没把两本全下下来（比如只成功了一本），就会打印 `saved 1/2` 并返回退出码 `1`。成功下载的书会覆盖同名旧文件，失败的则不会动磁盘上原有的旧文件；只有写文件本身出 I/O 错时，行尾的 `?` 才会直接中断整趟下载。

## Java 对照

```java
var first = client.sendAsync(req1, HttpResponse.BodyHandlers.ofByteArray());
var second = client.sendAsync(req2, HttpResponse.BodyHandlers.ofByteArray());
CompletableFuture.allOf(first, second).join();
var body = second.join().body();
```

Java 这段用 `sendAsync` 先并发发出两个请求，再统一 `allOf(...).join()` 等全部完成。不过得留神：只要其中一个 Future 异常结束了，`allOf(...).join()` 就会直接抛异常，想分别处理成功和失败就得自己再去拆解各个 Future。Blood 这边 `execute_all` 直接给每个请求返回一个独立的 `Result`，哪条成功就存哪条，写起来很顺手。

## 练习

1. **体验并发上限**：把并发上限从 `2` 改成 `1`，再改回 `2`。先用 `blood build` 编译成可执行文件，再用 `time ./lesson08` 各自跑几次对比一下内容和耗时（本机回环响应太快，未必看得出明显提速，如实记录观察结果就好）。
2. **多请求一本不存在的书**：把循环范围改成 `1..=3`，[第 6 章的服务端](../06-api/)保持只有 2 本书不动，同时更新成功计数和退出码判断。跑完应该输出 `saved 2/3`、退出码为 `1`，并且不会写出第 3 份文件。用 `Stub` 为这个场景补一条测试。

### 进阶练习 · 用 Channel 交接下载结果

运行 `blood guide concurrency`，读一下 Channels 小节，试着把“写文件”的活儿拆给另一个独立任务：下载方把书号和拥有所有权的 `Vec<u8>` 塞进 `std.sync.Channel`，写入方收到后按书号保存。动手前不妨先猜猜：为什么这里不能只传借用视图 `response.bytes()`，而必须传 `Vec<u8>`？

验收时让第 2 本先回来、第 1 本失败，确认只写出 `book-2.json`，而且所有消息发完后写入方能干脆地退出，不会一直傻等下一条。
