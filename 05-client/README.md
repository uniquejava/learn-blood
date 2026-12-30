# 05 · 用 HTTP 读取一本书

[目录](../README.md#章节目录) · [上一章 · 命令行待办清单](../04-todo/) · [动手练习](#动手练习) · [下一章 · 提供图书 API](../06-api/)

我们来写一个按编号查询图书的 HTTP 客户端。查询 1 号书时，客户端发出 `GET /books/1`，从响应正文 `{"id":1,"title":"Blood"}` 中取出编号和书名，打印在同一行。

```text
#1 Blood
```

现在图书服务还没写好。我们先在内存里登记一条规则，收到 `GET /books/1` 就返回 200 和上面的 JSON。这种按预设规则回答请求的实现叫作测试桩。等[第 06 章的图书服务](../06-api/)启动后，传入 `live`，同一个客户端就会向实际的服务发请求。

## 收到响应，接着做什么？

第 03 章把一份 JSON 配置读成结构体。图书服务的响应正文也是 JSON，可以用同样的办法解码成 `Book`。

```rust
@derive(std.Json)
priv struct Book { id: u64, title: str }
```

正常查询返回 `200 OK`。如果请求了不存在的 9 号书，服务端会返回 `404`。假设这次响应的正文恰好是 `{"id":9,"title":"Missing"}`。`id` 和 `title` 都符合 `Book` 的字段类型，单看正文就能解出一本书，终端会误打出 `#9 Missing`。

用 Java 的 `HttpClient.send` 也会遇到这件事，拿到响应后要先检查 `statusCode()`，再把正文交给 Jackson。Blood 的 `http` 包把发请求、检查状态和解码正文分成了三次调用。这里约定图书服务在本机的 18766 端口提供查询。

```rust
priv fn fetch(id: u64) -> Book needs { http.Client } fails { http.ClientError } {
    let req = http.ClientRequest.get("http://127.0.0.1:18766/books/$id")
        .with_timeout(http.ClientTimeout { total_ms: 5000 })
    http.Client.execute(req)?.filter_status_ok()?.json<Book>()?
}
```

`fetch(1)` 先把书号填进 URL，构造一份 GET 请求，设定 5 秒的总超时。下一行把请求交给 `needs { http.Client }` 声明的客户端服务执行。三个 `?` 依次检查三种结果，任何一步失败都会把 `http.ClientError` 交给调用方。

| 调用 | 成功后得到什么 | 何时结束 `fetch` |
|---|---|---|
| `http.Client.execute(req)?` | HTTP 响应 | 请求无法完成，例如连接被拒绝或超时 |
| `.filter_status_ok()?` | 状态为 200 至 299 的原响应 | 收到 `404` 等其他状态 |
| `.json<Book>()?` | 解码后的 `Book` | 正文无法按 `Book` 解码 |

对刚才的 `404`，第一个调用成功拿到响应，第二个调用返回错误，第三个不会执行。`.json<Book>()` 只负责解码。把状态校验留在它前面，即使服务端返回的错误正文碰巧符合书的结构，客户端也能拒绝这次查询。

## 给客户端一份指定的响应

为了重现这个反例，可以用 `provide` 为 `fetch` 选用 `http.Client.Stub`。这个实现从注册过的响应中取数据。括号里的 `.empty()` 从空响应表开始，`on_get` 为指定的 GET 路径登记状态码和正文。

```rust
test "rejects a non-success status even with valid JSON" {
    provide { http.Client.Stub(.empty()) } {
        http.ClientStubCtrl.on_get("/books/9", 404, r#"{"id":9,"title":"Missing"}"#)
        assert (try fetch(9)).is_err()
    }
}
```

这里用 `try` 把失败留给 `.is_err()` 检查。临时删掉 `.filter_status_ok()?`，查询存在图书的测试仍会通过，只有这一条会失败。对照第 06 章的真实服务，它用 `{"title":"Not Found","status":404}` 作为错误正文。直接拿那份正文做同样的断言，缺少 `id` 也能让解码失败，便看不出有没有检查状态码。测试桩让我们给同一个状态码挑一份更能区分两种实现的正文。

## 把测试桩换成实际连接

测试桩和真实客户端都能执行同一个请求。让 `main` 根据命令行参数选择 `http.Client` 的实现，`fetch(1)` 就可以原样保留。

```rust
pub fn main() fails { http.ClientError, std.sys.IoError } {
    provide { std.sys.Host } {
        let book = if std.sys.Env.arg(0) == .Some("live") {
            let config = http.ClientFetchConfig { allow_http: true, allow_private_ips: true }
            provide { http.DnsLookup, tls.Disabled, http.ClientFetch(config) } { fetch(1)? }
        } else {
            provide { http.Client.Stub(.empty()) } {
                http.ClientStubCtrl.on_get("/books/1", 200, r#"{"id":1,"title":"Blood"}"#)
                fetch(1)?
            }
        }
        std.sys.Stdio.write_out("#${book.id} ${book.title}\n")?
    }
}
```

`Env.arg(0)` 取得程序的第一个参数。只有值为 `.Some("live")` 时，`main` 才提供真实客户端 `http.ClientFetch(config)`。这里用 IP 地址访问本机的明文 HTTP 服务，为什么还要提供域名解析和 TLS？

`ClientFetch` 能请求不同的网址，它在 `needs` 里声明了域名解析和 TLS 两项服务。即使这次请求用不到，组装客户端时也要给出实现。`http.DnsLookup` 负责解析域名。`tls.Disabled` 会拒绝建立 TLS 连接，所以把网址改成 `https://` 会得到错误。测试桩只查表，不需要这两项服务。

前几章的 `main` 都用 `needs` 向调用环境索取服务。这次 `main` 自己在最外层用 `provide { std.sys.Host }` 接入操作系统，由它提供读参数、写终端和建立连接所需的服务，所以签名里只剩下 `fails`。

`ClientFetch` 默认拒绝明文 HTTP 和非公开地址。本例访问的是固定的环回地址 `http://127.0.0.1:18766`，所以这里显式打开两项设置。默认走测试桩时，客户端只在响应表里查 `/books/1`。两种模式成功时都能得到开头的 `#1 Blood`。桩测试覆盖的是请求路径、状态检查和正文解码。想确认本机真的有服务监听、路由也能工作，要用 `live` 跑一遍。

## 动手练习

从仓库根目录进入 [05-client/starter](starter/)。本章首次引入外部包。[package.blood](starter/package.blood) 用 `source: .Blood` 指明依赖来自 Blood 发布的源码。代码直接用到了 `http` 和 `tls`，所以两者都列在 `deps` 里，各自的 `caps` 写明允许使用的宿主能力。像 `http` 间接引入的 `schedule`，则由 `grants` 中的 `Grant` 指明来源、依赖路径和授权范围。

[package.lock](starter/package.lock) 锁定了依赖内容。本机尚无缓存时需要联网获取依赖。缓存齐全后可以离线运行默认的桩模式和测试。

```sh
cd 05-client/starter
blood pkg fetch
blood check
blood test --list
blood test --tag step1
```

静态检查应通过。两条 `step1` 测试都会失败，因为 `fetch` 还只返回占位的图书。两个待完成的函数都在 [main.blood](starter/main.blood)。

1. 在 `TODO(Step 1)` 实现 `fetch`。用书号构造 GET 请求并设置总超时。状态检查放在解码之前。运行 `blood test --tag step1`，预期两条通过。
2. 在 `TODO(Step 2)` 实现 `main`，默认给 1 号书注册桩响应。传入 `live` 才启用真实连接。运行 `blood check` 和 `blood run`，确认终端打印 `#1 Blood`。这一步没有单独的测试标签。

要验证 `live`，在另一个终端进入 [06-api/solution](../06-api/solution/)，用 `blood run` 启动服务。服务运行期间，从 `05-client/starter` 执行下面的命令。客户端应同样打印 `#1 Blood`。

```sh
blood run -- live
```

在练习包里完成整体验收。

```sh
blood test
blood check
blood lint main.blood
blood build
```

预期 2 条测试通过，静态检查、lint 和构建均成功。用 `diff -u main.blood ../solution/main.blood` 对照[参考实现](solution/main.blood)时，可以保留练习包的测试标签。

### 再验证两种输入

- 让桩给 `/books/1` 返回状态 `200`、正文 `"not-json"`，断言 `(try fetch(1)).is_err()`。这次状态检查应通过，失败发生在 JSON 解码。
- 从 `Env.arg(1)` 读可选的书号，缺少参数或无法转成整数时仍查 1 号书。给测试桩补上 `/books/2` 的正常响应，让桩模式也支持查询 2 号书。接上第 06 章服务后，`blood run -- live 2` 应显示 `#2 Java`，默认运行仍显示 `#1 Blood`。

[上一章 · 命令行待办清单](../04-todo/) · [目录](../README.md#章节目录) · [下一章 · 提供图书 API](../06-api/)
