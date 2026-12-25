# 08 · 并发下载两本书

[课程目录](../README.md) · [源码](main.blood) · [服务端](../06-api/) · [下一章](../09-injection/)

## 先验证失败场景，再开始下载

在本章执行 `blood test`。测试用内存文件系统和 HTTP 替身模拟第一个请求收到 503、第二个请求成功。只应写入 `book-2.json`，不需要真实服务。

接着在终端 A 进入第 6 章运行 `blood run`。在终端 B 的本章目录执行以下命令。

```sh
blood run
cat book-1.json
cat book-2.json
```

预期是 `saved 2/2`，两个文件的标题分别为 Blood 和 Java。成功响应会覆盖同名文件。失败的请求不会清理上次下载的旧文件，判断本次结果要看计数和退出码。在终端 A 按 Ctrl+C 停止服务。

## 先看调度，再看数据归属

`http.Client.Reactor` 可以同时推进多个请求。`execute_all(requests.view_of(), 2)` 借用请求列表，限制最多两个请求在途，等整批完成后按输入顺序返回结果。第二本先到也会写入 `book-2.json`。`Stub` 用于验证结果处理，它不能验证真实并发性能。

每个请求最多等 5 秒，响应上限 64 KiB。`.Ok(response)` 表示拿到了响应，`response.is_ok()` 再判断 HTTP 状态。`response.bytes()` 是借用的字节视图，`to_vec()` 创建独立缓冲区交给文件写入。这里按原始字节保存，未验证 JSON 结构。

连接失败或非 2xx 会跳过该项，未全部成功时入口返回 1。文件写入失败由 `?` 传播，会中断后续写入。代码只为固定的本机地址开启明文访问。

## Java 对照

```java
var first = client.sendAsync(req1, HttpResponse.BodyHandlers.ofByteArray());
var second = client.sendAsync(req2, HttpResponse.BodyHandlers.ofByteArray());
CompletableFuture.allOf(first, second).join();
var body = second.join().body();
```

Java 示例先发两次请求，再等待完成。若有 Future 异常完成，`allOf(...).join()` 会抛异常。这里 Blood 给每个请求返回一个 Result，调用者可以保留其他成功结果。

## 课后练习

1. 把并发上限改成 1，再改回 2。先用 `blood build` 编译，各自用 `time ./lesson08` 重复运行几次。比较两个文件的内容和耗时。本机小响应可能看不出加速，记录观察到的结果即可。
2. 把请求范围扩展到 3，保持第 6 章原始的两本书。同步改成功计数和退出判断。预期 `saved 2/3`、退出码 1，并且没有新写入第 3 份文件。用 Stub 为这个场景补测试。

### 进阶练习 · 用 Channel 交接下载结果

运行 `blood guide concurrency`，阅读 Channels 小节。尝试把写文件的工作交给单独的任务。下载方把书籍编号和拥有数据的 `Vec<u8>` 一起移入 `std.sync.Channel`，写入方按编号生成文件名。先预测为什么只传 `response.bytes()` 这个借用视图会有生命周期问题。

验收时让第 2 本先到，第 1 本失败。确认只写出 `book-2.json`，并且写入方在发送结束后能正常退出，不会一直等待下一条消息。
