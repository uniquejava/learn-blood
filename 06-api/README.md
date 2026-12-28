# 06 · 提供图书 API

[目录](../README.md#章节目录) · [上一章](../05-client/) · [动手练习](#动手练习) · [下一章](../07-sqlite/)

上一章，测试桩用一段预先写好的 JSON 回答 `GET /books/1`。现在我们来写真正的图书服务。除了按编号查一本书，它还接受 `GET /books`，返回整个目录。

```json
[{"id":1,"title":"Blood"},{"id":2,"title":"Java"}]
```

查询单本书时，客户端期待的是一个对象，哪怕整个目录里恰好也只有一本书，两个响应的格式依然不同。

```json
{"id":1,"title":"Blood"}
```

在 Java 里，我们很可能会给控制器写两个方法，一个返回 `List<Book>`，另一个返回 `Book`。Blood 也可以从这两个方法的签名开始。它还能根据同一份声明生成一个懂得如何调用这两个方法的客户端。

## 客户端和服务端怎样共用同一条路径？

以查书为例，客户端得把编号 1 写进 `/books/1`，服务端又要从同一个位置把它读出来。这两段代码一旦对路径的约定不一致，服务端就找不到对应的处理函数。把路径和方法签名写在一起，两边就能从同一份声明生成代码。

```rust
@derive(std.Json)
pub struct Book { id: u64, title: str }

@derive(http.Api)
pub service Books {
    @http.get(path: "/books")
    fn list() -> Vec<Book>

    @http.get(path: "/books/{id}")
    fn get(id: u64) -> Book fails { std.NotFound }
}
```

第一处 `@derive` 告诉编译器怎样把一本书和 JSON 相互转换。第二处 `@derive(http.Api)` 用在 `service Books` 上。`service` 声明可调用的操作，和 Java 接口一样，这里只写签名，先不指定从哪里查书。

看 `get` 上面的路径。`/books/{id}` 里的 `id` 和方法参数同名。服务端收到 `GET /books/1` 时，生成的路由负责取出路径里的 `1`，按签名把它解析成 `u64`，再交给 `get`。反过来，调用生成的客户端方法 `api.get(1)`，它也知道如何把整数 1 填回路径。

两个方法处理空结果的方式不同。书店暂时没有书，`list` 仍然可以成功返回 `[]`。请求一个不存在的编号，`get` 却没有一本合适的书可以返回。因此它的签名里多了 `fails { std.NotFound }`。这样就无需编造一本编号为 0、书名为空的书来表示缺失。

## 两本书的目录

当前的目录很小，也不接受修改。每次调用都可以用同一个函数构造书单。

```rust
priv fn catalog() -> Vec<Book> {
    [Book { id: 1, title: "Blood" }, Book { id: 2, title: "Java" }]
}
```

要把书单接到刚才的服务上，需要为 `list` 和 `get` 提供实现。Blood 把这样一组实现称为 `layer`。`Shelf: Books` 可以读作「`Shelf` 实现了 `Books`」。

```rust
priv layer Shelf: Books {
    fn list() -> Vec<Book> { catalog() }

    fn get(id: u64) -> Book fails { std.NotFound } {
        let books = catalog()
        for book in books {
            if book.id == id { return book.clone() }
        }
        fail std.NotFound {}
    }
}
```

`list` 直接交出整张书单。`get` 遍历时只读借用了每一本书，函数返回后局部向量 `books` 就不复存在。用 `book.clone()` 复制命中的那本书，调用方就能单独持有它。

如果请求的是 99 号书，循环结束时仍然没有匹配项。前几章用 `?` 把别处发生的错误传出去。这里是 `get` 自己发现书不存在，于是用 `fail` 报告签名里声明的 `std.NotFound`。`std.NotFound {}` 构造的错误不带额外字段。由 `http.Api` 生成的 `Books.Http.App` 负责把这次失败转成 HTTP 响应。

```text
HTTP/1.1 404 Not Found
```

```json
{"title":"Not Found","status":404}
```

到此为止，`Shelf` 中没有出现路径、状态码和 JSON。它只负责按编号找书。这让我们可以单独验证查书的逻辑，也可以连同路由一起测。

## 穿过路由再查一次

如果继续沿用第 05 章的 `http.Client.Stub`，测试会读到事先登记的响应，根本不会调用 `Shelf`。要检查 `{id}` 能否传到 `get`，就得让请求真的经过生成的应用。

```rust
test "read the catalog via loopback" {
    provide { Shelf, Books.Http.App, http.Call.Loopback } {
        let api = Books.Http.Client { base: "http://local" }
        assert api.list()?.len() == 2
        assert api.get(1)?.title == "Blood"
        assert (try api.get(99)).is_err()
    }
}
```

`Books.Http.Client` 是 `@derive(http.Api)` 为 `Books` 生成的客户端。上一章还要自己拼出请求路径、检查响应和解码图书，现在测试只需要传入服务地址，再调用 `list` 和 `get`。

`provide` 里依次选了三个实现。`Shelf` 负责查询，`Books.Http.App` 负责路由，`http.Call.Loopback` 把客户端的调用交给同一进程里的应用。`http://local` 用来构造 URL，这个测试无须在本机打开监听端口。

`Books` 声明的 `list()` 不会失败，测试里却写了 `api.list()?`。调用者用的是 HTTP 客户端，哪怕查书本身总能成功，客户端仍有可能收不到响应，或者无法把响应读成书单。

沿着第二条断言看，`api.get(1)` 生成请求，路由匹配 `/books/{id}`，`Shelf.get` 找到《Blood》。应用把书编码为 JSON，生成的客户端再解码成 `Book`，测试才读到 `title`。

最后一条断言只要求调用失败。若将来服务把查无此书错误地映射成 500，`is_err()` 仍会通过。要把 404 也写进契约，可以把这一行收紧。

```rust
assert (try api.get(99)) is .Err(.Response { status: 404, .. })
```

`try` 把错误保存在 `Result` 中，`is` 检查外层的 `.Err` 和里面的 `.Response` 是否同时匹配。这里只关心 `status`，用 `..` 忽略其余字段。这样一来，连「没有收到 HTTP 响应」也不能冒充一次正确的 404。

## 让上一章的客户端连进来

把应用接到网络上，`Shelf` 和 `Books.Http.App` 都可以保留。入口提供 `std.sys.Host`，用系统的网络和 I/O 服务监听 18766 端口。

```rust
pub fn main() fails { std.sys.IoError, http.RouteConflict } {
    provide { std.sys.Host, Shelf, Books.Http.App } {
        std.sys.Stdio.eprintln("http://127.0.0.1:18766/books")
        http.serve(18766)?
    }
}
```

`eprintln` 在调用 `serve` 之前就打印了地址。即使端口已被占用，仍有可能先看到这行字。要确认服务确实在工作，可以让上一章的客户端发送一次真实请求。路由注册冲突和网络 I/O 失败则由入口签名里的两种错误分别报告。

## 动手练习

从仓库根目录进入[练习包](starter/)。[main.blood](starter/main.blood) 已有 `Book` 和 `Books` 的声明，项目使用和上一章相同的 [http 包](starter/package.blood)。

```sh
cd 06-api/starter
blood check
blood test --list
blood test --tag step1
```

起点有 2 条测试。第一组只有 1 条，初始的 `catalog` 返回空列表，它会在检查书目数量时失败。

1. 在 `TODO(Step 1)` 实现 `catalog`，保持 1 号《Blood》在前、2 号《Java》在后。运行 `blood test --tag step1`。
2. 在 `TODO(Step 2)` 补好 `Shelf` 的两个方法。运行 `blood test --tag step2`，确认回环调用能列出书目、找到 1 号书并拒绝 99 号书。
3. 在 `TODO(Step 3)` 补全入口。回环测试不会运行 `main`，还需要单独确认网络访问。

```sh
blood test
blood check
blood lint main.blood
blood build
./lesson06
```

保持服务运行，在仓库根目录执行以下命令。

```sh
curl -i http://127.0.0.1:18766/books
curl -i http://127.0.0.1:18766/books/1
curl -i http://127.0.0.1:18766/books/99
(cd 05-client/solution && blood run -- live)
```

三次查询应依次返回 200、200、404，最后一行打印 `#1 Blood`。停止服务后，在练习包里运行 `diff -u main.blood ../solution/main.blood`，对照[参考实现](solution/main.blood)。参考包只保留 1 条回环测试，没有分步标签。

### 增加一个查询数量的接口

在 `Books` 中声明 `@http.get(path: "/count")` 和 `fn count() -> u64`，在 `Shelf` 中实现 `count`，返回 `catalog().len()`。不必手写客户端方法，回环测试里可以直接加上 `assert api.count()? == 2`。

再向目录加入 3 号书《Rust》。更新目录长度和计数断言，增加 `api.get(3)` 的书名检查。这时再看 `catalog`，每次查询都要重新构造全部记录。要让目录能增删和改名，[下一章](../07-sqlite/)会先单独解决书名的存储问题。

[上一章 · 用 HTTP 读取一本书](../05-client/) · [目录](../README.md#章节目录) · [下一章 · 用 SQLite 保存书名](../07-sqlite/)
