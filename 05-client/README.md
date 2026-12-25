# 05 · 从 HTTP 响应读一本书

[课程目录](../README.md) · [源码](main.blood) · [依赖清单](package.blood) · [下一章](../06-api/)

## 先用固定响应，再发真实请求

```sh
blood run
blood test
```

默认模式用 `http.Client.Stub` 为 `/books/1` 准备一段 JSON，输出 `#1 Blood`。装好依赖后，示例和测试都能离线运行。想试真实请求，先在另一个终端启动第 6 章，再在本章执行 `blood run -- live`，结果应相同。

## 读懂 fetch 的一行调用链

```blood
http.Client.execute(req)?.filter_status_ok()?.json<Book>()?
```

1. `execute` 可能因为服务没启动或超时而失败。请求设置了 5000 毫秒总超时。
2. `filter_status_ok` 检查 200 到 299。即使网络连接成功，404 仍表示没有这本书。
3. `json<Book>` 按 `id` 和 `title` 解码。200 也可能伴随损坏的 JSON。

`fetch` 只声明 `needs { http.Client }`。由 `main` 决定提供测试替身还是真实客户端。真实分支允许明文 HTTP 和私有地址，目标固定为本机教学服务。请勿把这个配置直接用于任意外部 URL。

## Java 对照

```java
var req = HttpRequest.newBuilder(URI.create(url))
    .timeout(Duration.ofSeconds(5)).GET().build();
var res = client.send(req, HttpResponse.BodyHandlers.ofString());
if (res.statusCode() / 100 != 2) throw new IOException("HTTP " + res.statusCode());
Book book = mapper.readValue(res.body(), Book.class);
```

Java 可以用构造器注入 `HttpClient`。Blood 的 `provide` 在一段代码内为服务选定实现。先看第二条测试，它特意给 404 配上合法的书籍 JSON，这样可以单独验证状态码检查。

## 课后练习

1. 增加一条状态为 200、正文为 `not-json` 的 Stub 测试。`(try fetch(1)).is_err()` 应为真。
2. 支持 `blood run -- live 2`。读取第二个参数并转为 `u64`，省略时默认 1。启动第 6 章后应得到 `#2 Java`。
