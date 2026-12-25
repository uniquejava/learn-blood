# 06 · 提供图书 API

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../05-client/) · [源码](main.blood) · [下一章](../07-sqlite/)

这一章我们来搭建一个图书 HTTP 服务端（可以配合[第 5 章的客户端](../05-client/)联动，也可以直接用 `curl` 单独体验）。最有意思的地方在于：只需要声明一次接口和路径，Blood 就能顺手把服务端路由和类型安全的客户端一起生成出来。

## 按编号找书

我们希望服务支持两条接口：`GET /books` 返回全部书目，`GET /books/2` 返回 Java，而查不存在的 `GET /books/99` 时返回 404。在 Blood 里，先把这份接口契约写成 `service Books`：

```blood
@derive(http.Api)
pub service Books {
    @http.get(path: "/books")
    fn list() -> Vec<Book>

    @http.get(path: "/books/{id}")
    fn get(id: u64) -> Book fails { std.NotFound }
}
```

路径里的 `{id}` 会自动绑定到 `get` 的参数 `id` 上，而上面的 `@derive(http.Api)` 会帮我们把路由分发逻辑和配套的 HTTP 客户端一并生成好。

## 在书架上查找

契约定好了，还得有人真正干活。我们先准备一个两本书的小书目：

```blood
priv fn catalog() -> Vec<Book> {
    [Book { id: 1, title: "Blood" }, Book { id: 2, title: "Java" }]
}
```

接着用 `layer Shelf: Books` 实现这两个方法：

```blood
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

查 `2` 的时候，循环跳过第一本 Blood，在第二本 Java 处提前返回——因为 `books` 是函数内的局部变量，这里用 `book.clone()` 拷贝一份交出去，调用方才能安心继续用。要是查 `99`，整个循环走完都没找到，就执行 `fail std.NotFound {}`。

测试这段业务逻辑时，连 HTTP 都不用启动，直接用 `provide { Shelf }` 就能测书架本身：

```blood
test "look up a book by id" {
    provide { Shelf } {
        assert Books.get(2)?.title == "Java"
        assert (try Books.get(99)).is_err()
    }
}
```

如果还想连路由和 JSON 编解码一起测，可以看看[源码](main.blood)里的 `http.Call.Loopback` 测试——它让请求在内存中走完一整套 HTTP 链路，全程不用真去监听网络端口。

## 用 curl 查看响应

现在来真实启动服务：在本章目录运行 `blood run`，然后另开一个终端敲下面三条 `curl` 命令（带上 `-i` 可以把响应状态行和请求头一并打出来）：

```sh
curl -i http://127.0.0.1:18766/books
curl -i http://127.0.0.1:18766/books/2
curl -i http://127.0.0.1:18766/books/99
```

第一条会吐出两本书的 JSON 数组；第二条查到的正文长这样：

```json
{"id":2,"title":"Java"}
```

第三条会返回 `404`——HTTP 框架自动把代码里抛出的 `std.NotFound` 映射成了 404 状态码，这正好和[上一章](../05-client/)客户端用 `filter_status_ok()` 拦截的错误对上了。试完后按 `Ctrl+C` 关掉服务就行，或者先让它开着，留给[第 8 章的下载器](../08-download/)继续用。

## Java 对照

```java
@GetMapping("/books/{id}")
Book get(@PathVariable long id) {
    return catalog().stream().filter(b -> b.id() == id).findFirst()
        .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
}
```

写 Spring MVC 时，路径注解和业务处理往往揉在同一个 Controller 类里。而在 Blood 这边，接口契约（`service Books`）、业务实现（`layer Shelf`）以及最终如何组装上线（`main` 里的 `provide`）天然是分开的，读代码时脉络特别清爽。

## 练习

1. **多加一本书**：往 `catalog()` 里添上第 3 本书，并同步更新回环测试里的列表长度断言，确认 `GET /books/3` 拿到的书名和列表里的一致。
2. **加一个计数接口**：新增 `GET /count` 返回书本总数。先在 `Books.Http.Client` 的回环测试里核对计数和列表长度相等，再用 `curl` 实际请求一遍，确保总数会跟着书目增减而变化。
