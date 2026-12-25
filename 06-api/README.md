# 06 · 提供只读 REST API

[课程目录](../README.md) · [源码](main.blood) · [下一章](../07-sqlite/)

## 用两个终端观察一次请求

终端 A 在本章运行 `blood run`，等它打印本地地址。终端 B 执行以下命令。

```sh
curl -i http://127.0.0.1:18766/books
curl -i http://127.0.0.1:18766/books/2
curl -i http://127.0.0.1:18766/books/99
```

列表应有两本书，第二次返回 `{"id":2,"title":"Java"}`，第三次返回 HTTP 404。`-i` 同时显示响应头，便于检查状态。练完在终端 A 按 Ctrl+C，或保留它继续做第 8 章。

## 从 URL 走到响应

`@derive(http.Api)` 根据 `Books` 服务上的注解生成路由和类型化客户端。`/books/{id}` 把路径中的数字交给 `get(id: u64)`。`Shelf` 实现查询逻辑，`catalog()` 给列表和详情提供相同数据。遍历时借用的书属于局部列表，返回 `book.clone()` 让结果拥有自己的标题。

`fail std.NotFound {}` 由框架映射成 404。可以先运行 `blood test`，测试通过 `http.Call.Loopback` 走应用路由，无需监听端口。再用 curl 检查实际 HTTP 状态和响应正文，二者覆盖的范围不同。

## Java 对照

```java
@GetMapping("/books/{id}")
Book get(@PathVariable long id) {
    return catalog().stream().filter(b -> b.id() == id).findFirst()
        .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
}
```

在 Spring MVC 里，路径和处理方法常放在同一个 Controller。这里可以分别阅读 `service Books` 的接口声明、`layer Shelf` 的实现和 `provide` 中的装配。

## 课后练习

1. 在 `catalog()` 增加第 3 本书，更新列表长度断言。`GET /books/3` 和列表中的标题必须一致。
2. 新增 `GET /count` 返回书本数量。在 `Books.Http.Client` 的回环测试里比较计数与列表长度，再用 curl 检查。计数应随书目变化。
