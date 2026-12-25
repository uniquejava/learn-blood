# 07 · 用 SQLite 保存书名

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../06-api/) · [源码](main.blood) · [下一章](../08-download/)

写完内存里的图书接口，下一步自然要跟数据库打交道。这一章用 `pkg/bsqlite` 在内存里建一张表，一口气跑通增、删、改、查，同时看看 Blood 是如何用参数绑定防注入、又如何用 `defer` 稳稳关掉数据库连接的。

## 创建内存数据库

在本章目录运行 `blood run`，程序会依次插入一本书、改一次书名、再把它删掉，每做一步都查出来打印一下，最终输出三个状态：

```text
Blood -> Blood 2 -> (empty)
```

开库和建表的写法非常干净：

```blood
let db = bsqlite.Database.open_memory_rw()?
defer bsqlite.Database.close(move db)

let _ = db.exec("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)")?
```

这个库只活在内存里，程序每次重启都会是一张白纸。留意第二行的 `defer`——它把关闭数据库的动作挂到了当前作用域退出时。不管函数是正常走完，还是半路被某个 `?` 提前打断返回，数据库都会老老实实关掉，不怕漏连接。

## 插入带单引号的书名

如果书名叫 `Reader's Guide`，中间带了个单引号，直接拼 SQL 字符串肯定会炸。正确的做法是把书名作为参数交给 SQLite，让驱动自己处理转义：

```blood
let params: Vec<bsqlite.OwnedVal> = [bsqlite.OwnedVal.text(title)]
let _ = db.exec_params("INSERT INTO books VALUES (1, ?)", params.view_of())?
```

这一行里有两个长相一样、身份却完全不同的 `?`，别看混了：字符串里面的 `?` 是 SQL 的参数占位符，`params.view_of()` 会把参数切片借给 SQLite 填进去；而行尾那个 `?` 则是 Blood 的错误传播运算符，用来把执行错误往外抛。

## 查询第一行

```blood
priv fn read_title(mut db: bsqlite.Database) -> str needs { std.sys.Fs } fails { bsqlite.Error } {
    let rows = db.query("SELECT title FROM books WHERE id = 1")?
    let .Some(cell) = rows.cell(0, 0) else { return "(empty)" }
    cell.as_str() ?? "(not text)"
}
```

`cell(0, 0)` 用来取查询结果第一行第一列的格子。把书删掉之后，这条 `SELECT` 依然能执行成功，只不过结果集是空的、`cell(0, 0)` 返回 `.None`，于是我们就顺手返回约定的 `"(empty)"`。（当然，如果现实中真有一本书就叫 `"(empty)"`，那业务代码里还是改成返回 `Option<str>` 更稳妥。）

## 更新和删除

```blood
let before = read_title(mut db)?
let _ = db.exec("UPDATE books SET title = 'Blood 2' WHERE id = 1")?
let after = read_title(mut db)?
let _ = db.exec("DELETE FROM books WHERE id = 1")?
[before, after, read_title(mut db)?]
```

`demo` 按操作顺序返回三个时刻的书名：第一个保留了插入时的单引号，第二个是改名后的结果，第三个则证实记录已经被删掉了。

```blood
test "a quote in the title" {
    provide { std.sys.MemFs } {
        let states = demo("Reader's Guide")?
        assert states[0] == "Reader's Guide"
        assert states[1] == "Blood 2"
        assert states[2] == "(empty)"
    }
}
```

## Java 对照

```java
try (var db = DriverManager.getConnection("jdbc:sqlite::memory:")) {
    try (var ddl = db.createStatement()) {
        ddl.execute("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)");
    }
    try (var stmt = db.prepareStatement("INSERT INTO books VALUES (1, ?)")) {
        stmt.setString(1, title);
        stmt.executeUpdate();
    }
}
```

Java 这边通常用 `try-with-resources` 自动关连接、用 `PreparedStatement` 绑定参数；Blood 则是 `defer` 搭配 `OwnedVal.text(title)`。留意 `defer bsqlite.Database.close(move db)` 里的 `move db`——离开作用域时，数据库连接的所有权被正式交出并关闭，不管是正常返回还是半路出错，都会走这一步。

运行 `blood test`，你会看到自带的测试用 `"O'Reilly"` 验证了单引号能原样存进去再读出来。把测试和 `demo` 放在一块对照着读，顺便留心哪几处传的是可修改的 `mut db`，最后 `close` 时又是怎么用 `move db` 收尾的。

## 练习

1. **更新语句也用参数绑定**：把 `UPDATE` 语句改成 `exec_params`，新书名换用 `"Beginner's Guide"`。记得把测试里 `states[1]` 的预期值也一并改过来，确认单引号同样能安全入库。
2. **多插一条记录**：再插入一条 `id` 为 `2` 的书，删掉 `id = 1` 后按 `ORDER BY id` 查询所有书名，验证结果集里只剩下第 2 本书。
