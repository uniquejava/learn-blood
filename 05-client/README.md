# 05 · 用 HTTP 读取一本书

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../04-todo/) · [源码](main.blood) · [依赖清单](package.blood) · [下一章](../06-api/)

从这一章起，我们开始引入外部包（可以在 [package.blood](package.blood) 里看到依赖声明）。我们先写一个极简的 HTTP 客户端去读一本书的 JSON；为了让你不用起服务器也能跑通，默认情况下它会用一个本地桩（`Stub`）来假装服务端返回响应。

## 发送 GET 请求

进入本章目录直接运行 `blood run`，程序会调用 `fetch(1)` 并输出 `#1 Blood`。核心逻辑只有短短几行：

```blood
priv fn fetch(id: u64) -> Book needs { http.Client } fails { http.ClientError } {
    let req = http.ClientRequest.get("http://127.0.0.1:18766/books/$id")
        .with_timeout(http.ClientTimeout { total_ms: 5000 })
    http.Client.execute(req)?.filter_status_ok()?.json<Book>()?
}
```

字符串里的 `$id` 会自动替换成传入的书号，整个请求最多等 5000 毫秒。最精彩的是最后一行——从左到右一条链读下去，三个 `?` 各自把住一道关，任何一步出错都会立刻把错误交出去：

| 这一步调用 | 顺畅时拿到什么 | 什么时候会失败 |
|---|---|---|
| `execute(req)?` | 完整的 HTTP 响应 | 网络不通或请求超时 |
| `filter_status_ok()?` | 状态码在 2xx 范围内的响应 | 服务端返回了 404 或 500 |
| `json<Book>()?` | 解码好的 `Book` 结构体 | 状态码虽然是 200，正文却是 `not-json` |

## 给同一段 JSON 换个状态码

写测试时，我们可以用 `http.ClientStubCtrl.on_get` 随时指定某条路径该返回什么状态码和正文。下面这个测试故意发回同一段 JSON，一次配 `200`，一次配 `404`：

```blood
test "same book, different status" {
    let body = r#"{"id":1,"title":"Blood"}"#
    provide { http.Client.Stub(.empty()) } {
        http.ClientStubCtrl.on_get("/books/1", 200, body)
        assert fetch(1)?.title == "Blood"
    }
    provide { http.Client.Stub(.empty()) } {
        http.ClientStubCtrl.on_get("/books/1", 404, body)
        assert (try fetch(1)).is_err()
    }
}
```

第二次请求之所以能被稳稳拦住，全靠 `filter_status_ok()?` 在前面挡着。不信的话可以把那一步删掉试试——你会发现就算状态码是 `404`，后面的 `.json<Book>()` 依然能照常解出一本书，结果 `is_err()` 的断言就挂掉了。这里的 `try` 会把失败接住变成 `Result` 值，方便我们做否定断言。

## 连接本地书架

玩够了模拟响应，也可以来真的：先在另一个终端走进 [06-api](../06-api/) 运行 `blood run` 把书架服务起起来，然后回到本章执行 `blood run -- live`。结果一样会打印 `#1 Blood`，只是这次数据是真从本地服务拉回来的。

看看代码是怎么切换的：

```blood
provide { http.DnsLookup, http.ClientFetch(config) } { fetch(1)? }
```

`fetch` 函数本身只声明了自己需要 `http.Client`，至于到底用测试桩还是真实网络，全由外层的 `provide` 决定——所以切到真实请求时，`fetch` 一行都不用改。这里的 `config` 专门放开了明文 HTTP 和本机私有地址的限制，好让示例能访问 `127.0.0.1`。

## Java 对照

```java
var req = HttpRequest.newBuilder(URI.create(url))
    .timeout(Duration.ofSeconds(5)).GET().build();
var res = client.send(req, HttpResponse.BodyHandlers.ofString());
if (res.statusCode() / 100 != 2) throw new IOException("HTTP " + res.statusCode());
Book book = mapper.readValue(res.body(), Book.class);
```

在 Java 里想在“真实客户端”和“Mock 客户端”之间切换，通常得靠构造器注入 `HttpClient`；而在 Blood 里，直接用 `provide` 在一段代码块内给服务挑好实现就行，用起来更轻量。

## 练习

1. **测一测坏掉的 JSON**：加一条 `Stub` 测试，让 `/books/1` 返回状态码 `200`，但正文是 `"not-json"`，确认 `(try fetch(1)).is_err()` 为真。
2. **支持指定书号**：改造 `main`，让 `blood run -- live 2` 能读取第二个命令行参数并转成 `u64`（如果没传就默认查 `1`）。启动[第 6 章的服务](../06-api/)后运行它，应该能看到 `#2 Java`。
