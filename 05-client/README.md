# 05 · 用 HTTP 读取一本书

[目录](../README.md#章节目录) · [上一章](../04-todo/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../06-api/)

从这一章开始，我们正式在包清单里引入外部依赖包。这一章的任务是写一个极简的 HTTP 客户端，去拉取一本书的 JSON 并解码成结构体；为了让你不启动服务端也能顺利开发和测试，默认运行会使用本地测试桩（`Stub`），加上 `live` 参数后则能直连[第 06 章](../06-api/)的真实服务。

## 先看成品效果

不带参数运行 `blood run` 时，程序通过内置的 `http.Client.Stub` 模拟返回书号为 `1` 的图书；加上 `-- live` 参数并配合运行中的第 06 章书架服务，则会发起真实 HTTP 请求：

```sh
blood run
# 输出：#1 Blood

blood run -- live
# 连上本地 06-api 服务后，同样输出：#1 Blood
```

想提前看成品运行效果，可以进到 `solution/` 跑一遍：

```sh
cd 05-client/solution
blood run
```

看完效果后回到 `05-client/`，我们从 `starter/` 起步，分 2 步完成客户端。

---

## 准备工作：进入 `starter/` 确认起点

打开 [starter/](starter/) 目录，里面有三个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明了外部依赖 `http`（`source: .Blood`）以及运行所需的系统能力授权 `grants`。
- [starter/package.lock](starter/package.lock)：依赖锁文件，固定外部包的精确版本，保证每次构建环境一致。
- [starter/main.blood](starter/main.blood)：源码骨架，**已经提前保留好了结构体定义**：
  ```rust
  @derive(std.Json)
  priv struct Book { id: u64, title: str }
  ```
  > 我们在[第 03 章](../03-config/)学过 `@derive(std.Json)`：加上它以后，编译器会自动为 `Book` 生成 JSON 编解码逻辑，这样 HTTP 响应就能直接 `.json<Book>()` 解码。

> **关于联网拉取依赖的说明**：第 05 至 08 章用到了外部包（本章是 `http`）。首次执行 `blood check` / `blood test` / `blood run` 时需要联网从 GitHub 拉取并缓存依赖；缓存到本地之后，就可以离线运行了。

先进入 `starter/` 验证起步状态：

```sh
cd 05-client/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 2 条 `@tag("step1")` 测试：

- `decodes the response`
- `rejects a non-success status even with valid JSON`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关**！卡壳时随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `fetch`——发请求、验状态码、解 JSON

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `fetch` 函数。

### 写什么

把 `fetch` 补全成下面这样：

```rust
priv fn fetch(id: u64) -> Book needs { http.Client } fails { http.ClientError } {
    let req = http.ClientRequest.get("http://127.0.0.1:18766/books/$id")
        .with_timeout(http.ClientTimeout { total_ms: 5000 })
    http.Client.execute(req)?.filter_status_ok()?.json<Book>()?
}
```

### 为什么这样写

1. **三道 `?` 构成的请求流水线**：字符串 `"http://127.0.0.1:18766/books/$id"` 会把传入的 `id` 自动插值进去，并设置 5000 毫秒的总超时时间。最后一行从左到右一气呵成，三个 `?` 各自守一道关：

| 这一步调用 | 顺畅时拿到什么 | 什么时候会失败并立刻中断 |
|---|---|---|
| `http.Client.execute(req)?` | 完整的 HTTP 响应 | 网络连接失败、DNS 失败或超时 |
| `.filter_status_ok()?` | 状态码为 2xx 的成功响应 | 服务端返回 `404`、`500` 等非成功状态 |
| `.json<Book>()?` | 解码好的 `Book` 结构体 | 状态码是 `200`，但正文不是合法的 `Book` JSON |

2. **为什么绝对不能省略 `filter_status_ok()`**：很多 HTTP 客户端库在收到 `404` 时并不会报错，只是老老实实把响应交给你。如果服务端返回 `404` 且响应体恰好是一段结构合法的 JSON（比如 `{"id":9,"title":"Missing"}`），直接调用 `.json<Book>()` 照样能解出一本书！加上 `.filter_status_ok()?` 就能先把非 2xx 状态全部拦成 `http.ClientError`。
3. **测试是如何零网络验证这两点的**：看看 `starter/main.blood` 里的两条 `step1` 测试，它们用 `provide { http.Client.Stub(.empty()) } { ... }`（`provide` 会在代码块内为 `needs { http.Client }` 注入指定的实现，详细设计会在[第 09 章](../09-injection/)展开），再用 `http.ClientStubCtrl.on_get(...)` 分别配置 `200` 和 `404` 的模拟响应。第二条测试用 `try fetch(9)` 接住失败并断言 `.is_err()`，专门守住“合法 JSON 但状态码 404 必须报错”的底线。

### 怎么验证

在 `05-client/starter` 目录下运行第 1 步测试：

```sh
blood test --tag step1
```

预期 2 条测试全部通过（`passed=2 failed=0`）。

> **常见小坑**
> - 如果你手滑删掉了 `.filter_status_ok()?`，第一条测试依然会过，但第二条测试 `rejects a non-success status even with valid JSON` 会立刻亮红灯，告诉你 `404` 居然被当成成功了。

---

## Step 2：实现 `main`——在测试桩 `Stub` 与真实网络 `live` 之间切换

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

```rust
pub fn main() fails { http.ClientError, std.sys.IoError } {
    provide { std.sys.Host } {
        let book = if std.sys.Env.arg(0) == .Some("live") {
            let config = http.ClientFetchConfig { allow_http: true, allow_private_ips: true }
            provide { http.DnsLookup, http.ClientFetch(config) } { fetch(1)? }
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

### 为什么这样写

1. **同一份 `fetch(1)`，两种运行模式**：`fetch` 签名只声明了自己需要 `http.Client`，至于跑起来用测试桩还是真实 TCP/HTTP 客户端，全靠 `main` 外层的 `provide` 决定——切换模式时 `fetch` 一行代码都不用改。
2. **解析 `std.sys.Env.arg(0)`**：我们在[第 04 章](../04-todo/)学过，`std.sys.Env.arg(0)` 取的是 `blood run --` 后面的第一个业务参数（不是程序路径），返回值类型是 `Option<str>`。这里用 `== .Some("live")` 判断用户有没有传入 `live`。
3. **为什么要配 `ClientFetchConfig`**：Blood 的真实 HTTP 客户端默认走更安全的策略（限制明文 HTTP 和内网私有 IP）。因为本地示例服务监听在明文的 `http://127.0.0.1:18766`，所以需要显式打开 `allow_http: true` 和 `allow_private_ips: true`，并同时提供 `http.DnsLookup` 和 `http.ClientFetch(config)`。
4. **`main` 签名为什么没有写 `needs { ... }`**：因为 `main` 函数体最外层已经通过 `provide { std.sys.Host }` 把宿主提供的环境变量、标准输入输出和网络能力都接进来了，对外不再有未满足的 `needs`。

### 怎么验证

先检查编译并运行默认的本地桩模式：

```sh
blood check
blood run
```

预期终端输出：

```text
#1 Blood
```

如果想验证真实联网模式（`-- live`），可以另开一个终端启动第 06 章的参考答案服务，再回来联调：

```sh
# 终端 A：启动图书 API 服务
cd 06-api/solution
blood run
```

```sh
# 终端 B：切回 05-client/starter 用真实请求拉取第 1 本书
cd 05-client/starter
blood run -- live
```

终端 B 同样会打印 `#1 Blood`；试完后可以在终端 A 按 `Ctrl+C` 停掉服务（或者留着它给第 08 章继续用）。

> **常见小坑**
> - 运行实时模式时，命令行一定要写成 `blood run -- live`（中间必须有 `--`），否则 `live` 会被 `blood` CLI 当作自己的参数而不是传给你的程序。
> - 如果没启动 `06-api` 服务就直接跑 `blood run -- live`，连接 `127.0.0.1:18766` 会拒绝连接并打印 `http.ClientError`，这是正常的网络报错。

---

## 最终验收

在 `05-client/starter` 目录下跑完四项门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood build
```

全部通过后，对比一下你的实现和参考答案：

```sh
diff -u main.blood ../solution/main.blood
```

---

## Java / Rust 对照

把“带超时发送 GET、校验 2xx 并反序列化 JSON”放在三种语言里对照一下：

```java
// Java (java.net.http.HttpClient + Jackson)
var req = HttpRequest.newBuilder(URI.create("http://127.0.0.1:18766/books/" + id))
    .timeout(Duration.ofSeconds(5)).GET().build();
var res = client.send(req, HttpResponse.BodyHandlers.ofString());
if (res.statusCode() / 100 != 2) throw new IOException("HTTP " + res.statusCode());
Book book = mapper.readValue(res.body(), Book.class);
```

```rust
// Rust (reqwest blocking)
let book: Book = client
    .get(format!("http://127.0.0.1:18766/books/{id}"))
    .timeout(Duration::from_secs(5))
    .send()?
    .error_for_status()?
    .json()?;
```

- **状态码校验**：Java 需要手动判断 `res.statusCode() / 100 != 2`；Rust 的 `.error_for_status()?` 和 Blood 的 `.filter_status_ok()?` 思路几乎一模一样，都是把非 2xx 响应转成错误，避免下游 JSON 解析器把错误页面或错误 JSON 当成正常数据。
- **测试替换**：Java 和 Rust 往往需要把 `HttpClient` 作为参数传进 `fetch`，或者在单元测试里起一个本地 mock HTTP server；Blood 直接在 `provide { http.Client.Stub(.empty()) }` 里切换实现，`fetch` 函数保持极简签名即可。

---

## 课后挑战

试着在 `starter/main.blood` 上继续挑战下面两个小任务：

1. **测一测坏掉的 JSON**：新增一条 `Stub` 测试，让 `/books/1` 返回状态码 `200`，但响应体写成 `"not-json"`，断言 `(try fetch(1)).is_err()` 为真。
   - **自测**：运行 `blood test`，确认新增测试通过。
2. **支持命令行指定书号**：改造 `main`，读取第二个参数 `std.sys.Env.arg(1)` 并用 `std.num.parse_u64(...)` 转成书号（没传或解析失败时用 `?? 1` 默认查第 `1` 本书），把书号同时传给 `fetch(id)` 和本地桩测试路径。
   - **自测**：启动 [06-api/solution](../06-api/solution/) 服务后，运行 `blood run -- live 2`，确认终端输出 `#2 Java`；直接运行 `blood run` 依然输出 `#1 Blood`。
