# 08 · 并发下载两本书

[目录](../README.md#章节目录) · [上一章](../07-sqlite/) · [动手练习](#动手练习) · [下一章](../09-injection/)

第 06 章的图书目录里有两本书，编号分别为 1 和 2。现在我们想把两本书的资料下载到本地，每本书存一个文件，供其他程序离线读取。

```text
book-1.json    {"id":1,"title":"Blood"}
book-2.json    {"id":2,"title":"Java"}
```

两次请求互不依赖。即使第一本书迟迟没有响应，第二本也可以先下载完。可如果按下载完成的先后顺序给文件编号，读者打开 `book-1.json`，看到的就可能是《Java》。

文件名得跟着请求走。即使第一本书下载失败，第二本也要写进 `book-2.json`。

## 把两次请求放进同一批

先看能不能沿用第 05 章的 `fetch` 函数，分别调用 `fetch(1)?` 和 `fetch(2)?`。它的最后一行是这样写的。

```rust
http.Client.execute(req)?.filter_status_ok()?.json<Book>()?
```

它适合查询一本书。调用方要拿到一个 `Book`，请求失败、状态码不对、正文无法解码，任何一步出错都可以提早返回。要是把这行代码放进循环，第一次请求出错时，函数就返回了，第二次请求甚至还没发出去。

在循环里分别处理错误，能保证第二次请求有机会发出去，但仍要等第一次请求结束。要让两个请求同时进行，可以先按书号构造请求，再把整批请求交给客户端。

```rust
let requests: Vec<http.ClientRequest> = []
for id in 1..=2 {
    let url = "http://127.0.0.1:18766/books/$id"
    requests.push(http.ClientRequest.get(url)
        .with_timeout(http.ClientTimeout { total_ms: 5000 })
        .with_max_response_bytes(65536))
}
```

`1..=2` 包含右端点，与下文遍历下标的 `0..results.len()` 不同。每次请求的总超时设为 5 秒，响应体最多 65,536 字节。对这里的图书资料来说，64 KiB 已经相当宽裕。

```rust
let results = http.Client.execute_all(requests.view_of(), 2)
```

`view_of()` 把向量里的请求借给客户端，省去复制整批请求。第二个参数限制同时在途的请求数。上限设为 2，就允许两个请求的等待时间重叠。调用返回时，我们一次拿到整批结果，排列顺序和请求一致。

这里没有 `?`。把返回值的类型写全，就能看出原因。

```rust
let results: Vec<Result<http.ClientResponse, http.ClientError>> =
    http.Client.execute_all(requests.view_of(), 2)
```

向量的每一项都是一个 `Result`。收到响应时，这一项是 `.Ok(response)`。连接失败等错误会留在对应位置的 `.Err(error)` 里。即使 `results[0]` 是错误，`results[1]` 仍然对应第二个请求。

## 收到响应，还要再判断一次

假设查询第一本书时，服务暂时不可用，返回 HTTP 503。此时 `results[0]` 里装着响应，包括状态码和正文。对 HTTP 客户端来说，这次通信已经完成，结果是 `.Ok(response)`。可下载器要保存的是图书资料，把一段服务不可用的说明存进 `book-1.json` 显然不合适。

```rust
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
```

外层的 `is .Ok(response)` 匹配成功，才能检查内层的 `response.is_ok()`。后者判断状态码是否在 200 到 299 之间。于是请求超时会被第一层跳过，503 会被第二层跳过。

`response.bytes()` 借出正文的字节切片，`to_vec()` 复制成文件接口需要的字节向量。下载器原样保存正文，不要求它能解码成 `Book`。如果服务返回 200 和一份空对象 `{}`，这段代码照样会写文件。

写文件时用了 `?`。它决定了另一种失败的处理方式。

```rust
priv fn download() -> u64 needs { http.Client, std.sys.Fs } fails { std.sys.IoError }
```

如果一本书没能下载，循环还有机会保存另一本，最后返回实际保存数。如果本地写入失败，`download` 立即把 I/O 错误交给调用方，已经写好的文件仍在。这也是为什么 `saved += 1` 要放在写入成功之后。

还有一个容易忽略的前提。这里恰好按 1、2 的顺序构造请求，才能用 `i + 1` 还原编号。若请求改为 7、2，客户端依旧保证结果顺序，文件名却要改用原始编号列表里的 `ids[i]`。

## 只有第二本下载成功

让测试桩给第一本书返回 503，给第二本书返回 200 和 `{}`。第二份正文故意省去了 `id` 和 `title`。如果下载器仍然调用 `.json<Book>()`，这份响应也会被丢掉。

```rust
test "one failed request does not discard the other" {
    provide { std.sys.MemFs, http.Client.Stub(.empty()) } {
        http.ClientStubCtrl.on_get("/books/1", 503, "busy")
        http.ClientStubCtrl.on_get("/books/2", 200, "{}")
        assert download()? == 1
        assert !std.sys.Fs.exists("book-1.json")?
        assert std.sys.Fs.read_text("book-2.json")? == "{}"
    }
}
```

第一条断言检查保存数。后两条断言能排除另一种很隐蔽的错误。假如先滤掉失败项，再给剩下的响应从 1 开始编号，保存数仍然是 1，文件名却错了。

`MemFs` 让每次测试都从空目录开始。真正在磁盘上多跑几次，还得留意旧文件。跳过一次失败的请求不会删除上一次下载的文件，仅凭文件存在无法判断这一次是否成功。

## 从预设响应换到本地服务

测试验证了文件名和内容，却没有建立过网络连接。要让两个请求在等待网络时互不耽搁，这次选用 `http.Client.Reactor`。它可以同时跟踪多个连接，哪个连接有了数据，就先处理哪个。

```rust
pub fn main() -> u8 fails { std.sys.IoError } {
    provide { std.sys.Host, std.tasks.PoolTasks, http.DnsLookup } {
        let config = http.ClientReactorConfig { allow_http: true, allow_private_ips: true }
        provide { tls.Disabled, http.Client.Reactor(config) } {
            let saved = download()?
            std.sys.Stdio.write_out("saved $saved/2\n")?
            if saved == 2 { 0 } else { 1 }
        }
    }
}
```

和第 05 章相比，外层的 `provide` 里多了 `std.tasks.PoolTasks`。`Reactor` 依赖任务调度服务，`PoolTasks` 让这些任务共用一组工作线程。请求数上限仍由 `execute_all` 的第二个参数决定，设成 2 并不要求另开两个线程。

`Host` 和 `DnsLookup` 仍然负责系统服务和域名查询。地址是 `http://127.0.0.1:18766`，所以配置里允许明文 HTTP 和本地地址。`Reactor` 还要求提供 `tls.Tls`。这里用 `tls.Disabled`，如果请求需要建立 TLS 连接，它就会报错。

`download` 只声明需要 `http.Client` 和文件系统，所以换用真实客户端时，给文件命名和检查状态的代码都可以原样保留。第 09 章将用自己的接口来实现这种替换。

两本都写入时，程序打印 `saved 2/2`，返回 0。只写出第二本时，打印 `saved 1/2`，返回 1。调用脚本据此知道还需要重试，已经下载好的内容也能继续使用。

## 动手练习

从仓库根目录进入[练习包](starter/)，只改 [main.blood](starter/main.blood)。首次运行需要有 [`http`、`tls` 等依赖](starter/package.lock)的缓存或能联网获取它们。

```sh
cd 08-download/starter
blood check
blood test --list
blood test --tag step1
```

初始实现返回 0，`step1` 的两条测试都会失败。它们用预设响应和内存文件系统，无须启动服务。

1. 在 `TODO(Step 1)` 实现 `download`。核对两本都成功和只有第二本成功时的文件名、正文和保存数。再次运行 `blood test --tag step1`，两条都应通过。
2. 在 `TODO(Step 2)` 补全 `main`。两条测试都直接调用 `download`，所以入口还要用真实服务验证。

```sh
blood test
blood check
blood lint main.blood
blood build
```

从仓库根目录另起第 06 章的服务，保持它运行。

```sh
(cd 06-api/solution && blood run)
```

在 `08-download/starter` 运行下载器。它会覆盖同名文件。

```sh
./lesson08
echo $?
cat book-1.json && echo
cat book-2.json && echo
```

前两行输出应为 `saved 2/2` 和 `0`，两个文件的内容应和章首一致。[参考实现](solution/main.blood)只保留了部分失败的测试，没有分步标签。运行 `diff -u main.blood ../solution/main.blood` 时，主要对照两个函数。

### 如果目录里没有第三本书

把请求范围改为 `1..=3`，并把显示的总数和判断全部成功的条件一起改成 3。保留并发上限 2，仍然请求同一个服务。重新构建后运行，第三个请求会收到 404。前两个文件都应写好，程序打印 `saved 2/3`，退出码为 1。

### 两个并发请求一定更快吗？

分别用上限 1 和 2 构建下载器，用 `time ./lesson08` 计时。在本机下载两份很短的 JSON，进程启动和文件写入就可能掩盖请求耗时的差别。[第 16 章](../16-io-concurrency/)会在服务端加入可控的延迟，单独观察请求的等待时间。

如果希望一本书下载完就开始写盘，`execute_all` 返回整批结果的时机就太晚了。[第 17 章](../17-channel/)让下载任务把数据逐份交给写入任务。两者之间的通道能暂存多少份数据，决定了写盘慢下来时下载还能继续多久。

[上一章 · 用 SQLite 保存书名](../07-sqlite/) · [目录](../README.md#章节目录) · [下一章 · 给同一本书换运费](../09-injection/)
