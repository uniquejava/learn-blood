# 07 · 用 SQLite 观察一条记录的生命周期

[课程目录](../README.md) · [源码](main.blood) · [下一章](../08-download/)

运行 `blood run`，应看到 `Blood -> Blood 2 -> (empty)`。再运行一次结果相同，数据库由 `bsqlite.Database.open_memory_rw()` 创建，每次都是新的空库，无需启动服务，也不会生成数据库文件。

## 按 SQL 顺序单步阅读

| 操作 | 关键调用 | 观察点 |
|---|---|---|
| 建表 | `db.exec` | 主键 id 和非空 title |
| 新增 | `db.exec_params` | 把书名绑定到占位符 `?` |
| 读取 | `db.query` | `rows.cell(0, 0)` 取第一行第一列 |
| 更新 | `UPDATE ... WHERE id = 1` | 再查应读到新标题 |
| 删除 | `DELETE ... WHERE id = 1` | 再查没有第一行 |

SQL 字符串里的 `?` 是参数位置，Blood 调用末尾的 `?` 表示错误传播。`params.view_of()` 只在调用期间借用参数。`read_title` 把没有结果显示成 `(empty)`，这只是展示用的占位文字，真实业务可以用 `Option<str>` 区分空结果与同名书籍。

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

JDBC 用 PreparedStatement 绑定参数。Blood 用 `OwnedVal.text(title)` 构造带类型的值。`defer bsqlite.Database.close(move db)` 在离开作用域时交出数据库所有权并关闭它，正常返回和 `?` 提前返回都会走这一步。

执行 `blood test`，测试使用 `O'Reilly` 验证单引号能作为数据原样读回。把测试和 `demo` 放在一起看，注意哪里借用 `mut db`，哪里消耗 `move db`。

## 课后练习

1. 把更新语句也改成参数绑定，传入 `Reader's Guide`，中间状态应完整保留单引号。
2. 新增 id 为 2 的记录。删除 1 之后查询 `SELECT title FROM books ORDER BY id`，结果应只剩第 2 本。
