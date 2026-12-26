# 06 · 提供图书 API

[目录](../README.md#章节目录) · [上一章](../05-client/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../07-sqlite/)

这一章我们写一个图书 HTTP 服务端：对 `GET /books` 返回书目列表，对 `GET /books/1`、`GET /books/2` 返回单本书，查不到的编号则返回 404。最有意思的地方在于：只需用 `@derive(http.Api)` 声明一次接口契约，Blood 就会顺手把服务端路由分发和类型安全的回环测试客户端一并生成出来。

## 先看成品效果

服务启动后会监听本机 `18766` 端口并把地址打印到标准错误流：

```text
http://127.0.0.1:18766/books
```

此时用 `curl` 请求不同路径，可以看到完整的响应：

```sh
curl -i http://127.0.0.1:18766/books
# HTTP/1.1 200 OK ... [{"id":1,"title":"Blood"},{"id":2,"title":"Java"}]

curl -i http://127.0.0.1:18766/books/1
# HTTP/1.1 200 OK ... {"id":1,"title":"Blood"}

curl -i http://127.0.0.1:18766/books/99
# HTTP/1.1 404 Not Found ...
```

想提前试运行成品？可以到 `solution/` 启动服务，然后另开终端用上面的 `curl` 命令测试（试完按 `Ctrl+C` 停止）：

```sh
cd 06-api/solution
blood run
```

接下来回到 `06-api/`，我们进入 `starter/`，分 3 步把服务端写出来。

---

## 准备工作：进入 `starter/` 确认起点

打开 [starter/](starter/) 目录，你会看到三个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明了外部依赖 `http`（`source: .Blood`）以及运行所需的系统能力授权 `grants`。
- [starter/package.lock](starter/package.lock)：依赖锁文件，锁定 `http` 依赖包版本。
- [starter/main.blood](starter/main.blood)：源码骨架，**已经提前保留好了数据模型与服务契约**：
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
  - `@derive(std.Json)`（我们在[第 03 章](../03-config/)见过）自动生成 `Book` 和 `Vec<Book>` 的 JSON 编解码；
  - `@derive(http.Api)` 会根据 `service Books` 上的 `@http.get` 注解，自动生成 `Books.Http.App`（服务端路由处理器）以及 `Books.Http.Client`（类型安全的客户端，测试时特别好用）。

> **关于联网拉取依赖的说明**：本章依赖外部 `http` 包。首次运行 `blood check` / `blood test` / `blood run` 时需要联网从 GitHub 拉取并缓存依赖，缓存到本地后即可离线运行。

先进入 `starter/` 确认起点状态：

```sh
cd 06-api/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 2 条按步骤标记的测试：

- `@tag("step1")`：`catalog contains two starter books`
- `@tag("step2")`：`read the catalog via loopback`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关**！中途随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `catalog`——准备初始书目

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `catalog` 函数。

### 写什么

把 `catalog` 补全为：

```rust
priv fn catalog() -> Vec<Book> {
    [Book { id: 1, title: "Blood" }, Book { id: 2, title: "Java" }]
}
```

### 为什么这样写

1. **用返回值类型引导集合推断**：函数签名明确写了 `-> Vec<Book>`，所以函数体里的 `[...]` 字面量会自动被编译器推断成 `Vec<Book>` 动态列表，不用额外再写 `let` 变量标注类型。
2. **先让数据来源保持简单**：把初始书目收口在 `catalog()` 里，后面的 `list` 和 `get` 都能直接调用它，也不用提前引入数据库状态。

### 怎么验证

运行第 1 步测试：

```sh
blood test --tag step1
```

预期 1 条测试通过（`passed=1 failed=0`），确认 `catalog()` 返回长度为 `2` 的列表且两本书分别是 `"Blood"` 和 `"Java"`。

---

## Step 2：实现 `priv layer Shelf: Books`——用 `layer` 兑现服务契约

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `Shelf` 层定义。

### 写什么

把 `Shelf` 补全如下：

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

### 为什么这样写

1. **`service` 定契约，`layer` 给实现**：在 Blood 里，接口定义（`pub service Books`）和具体业务实现（`priv layer Shelf: Books`）是分开写的。这样同一套接口既能挂在内存书架 `Shelf` 上，将来也能无缝换成真实数据库实现。
2. **为什么返回的是 `book.clone()`**：`books` 是 `get` 函数体里的局部变量，循环结束后就会被销毁；用 `book.clone()` 复制出一份拥有独立所有权的 `Book`（我们在[第 02 章](../02-grades/)也用过 `.clone()`），才能安全地把找到的那本书返回给调用方。
3. **找不到书时用 `fail std.NotFound {}`**：方法签名声明了 `fails { std.NotFound }`。当循环走完都没匹配到 `id` 时，执行 `fail std.NotFound {}` 抛出错误；由 `@derive(http.Api)` 生成的 `Books.Http.App` 会自动把这个错误映射成 HTTP `404` 状态码，刚好能被[第 05 章](../05-client/)客户端的 `.filter_status_ok()` 拦截。
4. **用回环通道 `http.Call.Loopback` 测试全链路**：看看 `step2` 测试：
   ```rust
   provide { Shelf, Books.Http.App, http.Call.Loopback } {
       let api = Books.Http.Client { base: "http://local" }
       assert api.list()?.len() == 2
       assert api.get(1)?.title == "Blood"
       assert (try api.get(99)).is_err()
   }
   ```
   这里的 `provide`（为代码块提供服务实现的依赖注入机制）把业务逻辑 `Shelf`、路由应用 `Books.Http.App` 以及内存回环传输 `http.Call.Loopback` 拼到了一起。`api.get(1)` 会真正走完“客户端编码请求 → 路由匹配 `/books/{id}` → 调用 `Shelf.get(1)` → JSON 序列化 → 客户端反序列化”整套流程，全程不用占用本机网络端口！

### 怎么验证

运行第 2 步测试：

```sh
blood test --tag step2
```

预期 1 条测试通过，验证列表长度为 `2`、编号 `1` 返回 `"Blood"`、编号 `99` 报错。

> **常见小坑**
> - 在 `layer Shelf: Books` 内部编写 `list` 和 `get` 时，参数类型、返回类型和 `fails` 列表必须与 `service Books` 里的声明完全一致。

---

## Step 3：实现 `main`——把服务挂到 `18766` 端口上线

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

```rust
pub fn main() fails { std.sys.IoError, http.RouteConflict } {
    provide { std.sys.Host, Shelf, Books.Http.App } {
        std.sys.Stdio.eprintln("http://127.0.0.1:18766/books")
        http.serve(18766)?
    }
}
```

### 为什么这样写

1. **三块能力一次 `provide` 到位**：`http.serve(18766)?` 需要宿主系统网络与 I/O（`std.sys.Host`）、路由应用（`Books.Http.App`），而路由应用又依赖业务层（`Shelf`），所以这里把三者一起 `provide` 进去。
2. **用 `eprintln` 提示服务已就绪**：`std.sys.Stdio.eprintln(...)` 会把监听地址立即打印到标准错误流，方便在终端里一眼看到服务已经启动并监听在 `18766` 端口。
3. **声明 `http.RouteConflict` 与 `IoError`**：如果 `@derive(http.Api)` 发现了冲突路由，或者 `18766` 端口已经被其他程序占用，`http.serve(18766)?` 就会把对应错误交给调用方并安全退出。

### 怎么验证

先做静态检查，再启动服务：

```sh
blood check
blood run
```

当终端打印出 `http://127.0.0.1:18766/books` 后，另开一个终端依次用 `curl` 验证三条路径：

```sh
curl -i http://127.0.0.1:18766/books
curl -i http://127.0.0.1:18766/books/1
curl -i http://127.0.0.1:18766/books/99
```

预期分别看到：
- `/books` 返回 `200 OK` 和包含两本书的 JSON 数组 `[{"id":1,"title":"Blood"},{"id":2,"title":"Java"}]`；
- `/books/1` 返回 `200 OK` 和 `{"id":1,"title":"Blood"}`；
- `/books/99` 返回 `404`。

测试完回到服务端终端按 `Ctrl+C` 停止即可；如果想顺手联调[第 05 章](../05-client/)（`blood run -- live`）或[第 08 章](../08-download/)，也可以先让它开着。

---

## 最终验收

在 `06-api/starter` 目录下执行四项门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood build
```

全部通过后，对比一下你的代码与参考答案：

```sh
diff -u main.blood ../solution/main.blood
```

---

## Java / Rust 对照

把 `GET /books/{id}` 的路由与 404 处理放在三种语言里对照看看：

```java
// Java (Spring MVC)
@GetMapping("/books/{id}")
Book get(@PathVariable long id) {
    return catalog().stream().filter(b -> b.id() == id).findFirst()
        .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
}
```

```rust
// Rust (axum)
async fn get_book(Path(id): Path<u64>) -> Result<Json<Book>, StatusCode> {
    catalog().into_iter().find(|b| b.id == id)
        .map(Json)
        .ok_or(StatusCode::NOT_FOUND)
}
```

- **契约与实现分离**：Spring MVC 和 Axum 都是直接在处理函数上绑路径或挂载 Router；而 Blood 先用 `service Books` 声明纯契约，再用 `layer Shelf: Books` 实现业务，最后在 `main` 或测试里通过 `provide` 决定接真实的 `http.serve` 还是内存 `http.Call.Loopback`，同时还顺带免费获赠了类型安全的 `Books.Http.Client`。

---

## 课后挑战

试着在 `starter/main.blood` 上完成下面两个扩展练习：

1. **多加一本书**：往 `catalog()` 里添上第 3 本书（比如 `Book { id: 3, title: "Rust" }`），并同步更新回环测试里的 `api.list()?.len()` 断言为 `3`。
   - **自测**：运行 `blood test` 确认回环测试通过，再启动 `blood run` 用 `curl -i http://127.0.0.1:18766/books/3` 验证能拿到第 3 本书。
2. **加一个计数接口**：在 `service Books` 里新增 `@http.get(path: "/count") fn count() -> u64`，并在 `Shelf` 中实现它返回 `catalog().len()`。
   - **自测**：先在 `step2` 回环测试里断言 `api.count()? == api.list()?.len()`，运行 `blood test` 通过后，再用 `curl http://127.0.0.1:18766/count` 实测返回结果。
