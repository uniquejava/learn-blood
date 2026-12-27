# 07 · 用 SQLite 保存书名

[目录](../README.md#章节目录) · [上一章](../06-api/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../08-download/)

这一章我们引入高层 `sql` 与 `sql.sqlite` 包，用 `@derive(sql.Row)` 让编译器自动把查询结果映射成 `Book` 结构体，再通过 `provide { std.sys.Clock.Live, sql.sqlite.Memory }` 一行切到内存数据库，免去手写结果集下标解析和手动关闭连接。

> 如果想看看更底层的 `bsqlite` 连接管理、事务回滚与 `defer bsqlite.Database.close(move db)` 写法，我们在终极实战[第 20 章](../20-bookstore/)还会亲手演练。

## 先看成品效果

程序会建一张 `books` 表，依次插入 `"Blood"`、查询、改名为 `"Blood 2"`、再查询、最后删除并再查一次，输出三个阶段的书名状态：

```text
Blood -> Blood 2 -> (empty)
```

想提前看最终运行效果？可以先切到 `solution/` 跑一遍：

```sh
cd 07-sqlite/solution
blood run
```

接下来回到 `07-sqlite/`，进入 `starter/` 分 3 步把程序补全。

---

## 准备工作：进入 `starter/` 确认起点

打开 [starter/](starter/) 目录，里面有三个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明直接依赖 `sql`（`caps: [.Clock]`）与 `sql.sqlite`（`caps: [.Clock, .Fs, .Stdio]`），并通过 `grants` 显式放行 `sql.sqlite -> bsqlite` 的传递能力（`[.Clock, .Fs, .Stdio]`）。
- [starter/package.lock](starter/package.lock)：依赖锁文件，固定 `sql`、`sql.sqlite` 和 `bsqlite` 的精确版本。
- [starter/main.blood](starter/main.blood)：源码骨架，已保留 `@derive(sql.Row) priv struct Book { id: i64, title: str }`，留好了 `read_title`、`demo`、`main` 的 `TODO(Step N)` 占位与两条分步测试。

> **关于联网拉取依赖的说明**：本章依赖外部包 `sql` 与 `sql.sqlite`。首次运行 `blood check` / `blood test` / `blood run` 时需要联网从 GitHub 拉取并缓存依赖；缓存到本地后就可以凭 `package.lock` 离线运行了。

先进入 `starter/` 检查起步状态：

```sh
cd 07-sqlite/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 2 条测试：

- `@tag("step1")`：`read_title returns empty placeholder or stored text`
- `@tag("step2")`：`bound text and three states`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关**！卡壳时随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `read_title`——用 `sql.query_as<Book>` 映射查询结果

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `read_title` 函数（上方已经为你定义好了 `@derive(sql.Row) priv struct Book { id: i64, title: str }`）。

### 写什么

把 `read_title` 补全如下：

```rust
priv fn read_title() -> str needs { sql.Db } fails { sql.Error } {
    let books = sql.query_as<Book>("SELECT id, title FROM books WHERE id = ?", [sql.int(1)])?
    if books.is_empty() { "(empty)" } else { books[0].title.clone() }
}
```

### 为什么这样写

1. **用 `@derive(sql.Row)` 替代手拆单元格**：只要给 `Book` 挂上 `@derive(sql.Row)`，Blood 编译器就会在编译期生成从查询行到 `Book` 字段的映射代码。调用 `sql.query_as<Book>(...)` 直接返回 `Vec<Book>`，字段名和类型都由编译器把关。
2. **用 `needs { sql.Db }` 声明数据库能力**：和前面章节的 `std.sys.Fs` 一样，`read_title` 不关心底层连的是内存 SQLite、磁盘 SQLite 还是 PostgreSQL——它只声明自己需要 `sql.Db` 服务，具体实现交给调用方的 `provide` 注入。
3. **空表判断简单明了**：查不到 `id = 1` 时，`sql.query_as<Book>` 不会报错，而是返回空 `Vec<Book>`，用 `if books.is_empty()` 返回 `"(empty)"` 即可；查到时用 `books[0].title.clone()` 取回书名。（真实业务里如果书名本身可能叫 `"(empty)"`，更严谨的做法是返回 `Option<str>`。）

### 怎么验证

运行第 1 步测试：

```sh
blood test --tag step1
```

预期 1 条测试通过（`passed=1 failed=0`）：库里只有 `id = 2` 时返回 `"(empty)"`，插入 `id = 1` 后能准确读回 `"Blood"`。

> **常见小坑**
> - `SELECT id, title` 的列名和顺序要与 `@derive(sql.Row)` 结构体 `Book { id: i64, title: str }` 对齐。
> - 不要漏掉 `books[0].title.clone()` 里的 `.clone()`：直接从 `Vec` 索引出的字符串是借用视图，返回给调用方需要一份拥有所有权的 `str`。

---

## Step 2：实现 `demo`——参数绑定跑通增删改查

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `demo` 函数。

### 写什么

把 `demo` 补全如下：

```rust
priv fn demo(title: str) -> Vec<str> needs { sql.Db } fails { sql.Error } {
    sql.exec_script("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)")?
    let _ = sql.exec("INSERT INTO books(id, title) VALUES (?, ?)", [sql.int(1), sql.text(title)])?
    let before = read_title()?
    let _ = sql.exec("UPDATE books SET title = ? WHERE id = ?", [sql.text("Blood 2"), sql.int(1)])?
    let after = read_title()?
    let _ = sql.exec("DELETE FROM books WHERE id = ?", [sql.int(1)])?
    [before, after, read_title()?]
}
```

### 为什么这样写

1. **DDL 用 `exec_script`，DML 用 `exec` + 参数数组**：建表语句直接交给 `sql.exec_script(...)`；带参数的插入、更新、删除统一交给 `sql.exec(query, [...])`，用 `sql.int(...)` 与 `sql.text(...)` 构造参数数组。即使传入 `"O'Reilly"` 这类带单引号的书名，也不会出错或引发 SQL 注入。
2. **分清同一行里的两个 `?`**：
   ```rust
   let _ = sql.exec("INSERT INTO books(id, title) VALUES (?, ?)", [sql.int(1), sql.text(title)])?
   ```
   字符串里的 `?` 是 SQL 参数占位符；行尾的 `?` 是 Blood 的错误传播运算符。
3. **免传连接句柄，也免手动关闭**：因为数据库实例由外层 `provide { std.sys.Clock.Live, sql.sqlite.Memory }` 统一提供，`demo` 和 `read_title` 的参数列表非常清爽；作用域结束时，`sql.sqlite.Memory` 会自动释放内存数据库。

### 怎么验证

运行第 2 步测试：

```sh
blood test --tag step2
```

预期 1 条测试通过：它专门传入带单引号的 `"O'Reilly"`，断言 `states == ["O'Reilly", "Blood 2", "(empty)"]`。

> **常见小坑**
> - `sql.exec(...)` 会返回受影响行数等元数据，因此前面用 `let _ = ...?` 显式忽略返回值。
> - `sql.sqlite.Memory` 在 Blood 0.0.25 中需要同时提供 `std.sys.Clock.Live`，测试和 `main` 里都要写 `provide { std.sys.Clock.Live, sql.sqlite.Memory }`。

---

## Step 3：实现 `main`——注入内存数据库并打印结果

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

```rust
pub fn main() needs { std.sys.Stdio } fails { sql.Error, std.sys.IoError } {
    provide { std.sys.Clock.Live, sql.sqlite.Memory } {
        let states = demo("Blood")?
        std.sys.Stdio.write_out("${std.text.join(states, " -> ")}\n")?
    }
}
```

### 为什么这样写

1. **在边界处装配依赖**：`main()` 只需对外声明 `needs { std.sys.Stdio }`，把 `Clock.Live` 和 `sql.sqlite.Memory` 在 `provide` 块里一次性装配好，`demo` 和 `read_title` 就能直接运行在内存 SQLite 上。
2. **用 `std.text.join` 拼接状态列表**：`demo("Blood")?` 返回三个阶段的 `Vec<str>`，用 `" -> "` 一行拼成清晰的演变输出。

### 怎么验证

在 `07-sqlite/starter` 下做类型检查并运行：

```sh
blood check
blood run
```

预期终端打印：

```text
Blood -> Blood 2 -> (empty)
```

---

## 最终验收

在 `07-sqlite/starter` 目录下执行四项门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood build
```

全部绿灯后，对比一下自己的实现与参考答案：

```sh
diff -u main.blood ../solution/main.blood
```

---

## Java / Rust 对照

把“开内存 SQLite、建表、参数化插入并把查询结果映射为结构体”放在三种语言里对照一下：

```java
// Java (JDBC)
try (var db = DriverManager.getConnection("jdbc:sqlite::memory:")) {
    try (var ddl = db.createStatement()) {
        ddl.execute("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)");
    }
    try (var stmt = db.prepareStatement("INSERT INTO books(id, title) VALUES (?, ?)")) {
        stmt.setInt(1, 1);
        stmt.setString(2, title);
        stmt.executeUpdate();
    }
    try (var ps = db.prepareStatement("SELECT id, title FROM books WHERE id = ?")) {
        ps.setInt(1, 1);
        try (var rs = ps.executeQuery()) {
            // 手动从 ResultSet 读出列并构造 record Book
        }
    }
}
```

```rust
// Rust (rusqlite)
let db = Connection::open_in_memory()?;
db.execute("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)", [])?;
db.execute("INSERT INTO books(id, title) VALUES (?1, ?2)", params![1, title])?;
let mut stmt = db.prepare("SELECT id, title FROM books WHERE id = ?1")?;
let books: Vec<Book> = stmt.query_map([1], |row| Ok(Book { id: row.get(0)?, title: row.get(1)? }))?
    .collect::<Result<_, _>>()?;
```

- **行映射与依赖注入**：JDBC 和 `rusqlite` 默认都要手写列映射闭包（或借助 ORM / 宏），且要显式传递连接对象；Blood 内置的 `@derive(sql.Row)` 在编译期生成 `sql.query_as<Book>` 映射，再配合 `provide { std.sys.Clock.Live, sql.sqlite.Memory }`，业务函数甚至不用关心连接从哪来、何时关。
- **想看底层控制？** Blood 也没有把底层能力藏死——到了[第 20 章 · 本地图书订购服务](../20-bookstore/)，我们会直接使用 `bsqlite` 处理显式事务回滚、`Shared<Mutex<bsqlite.Database>>` 并发保护以及 `defer bsqlite.Database.close(move db)` 线性资源释放。

---

## 课后挑战

试着在 `starter/main.blood` 上完成下面两个小练习：

1. **一次插两本书并按 `id` 排序查询**：仿照官方 README 的批量插入写法，用一条 `INSERT INTO books(id, title) VALUES (?, ?), (?, ?)` 插入两条记录，再用 `sql.query_as<Book>("SELECT id, title FROM books ORDER BY id", [])?` 一次性取回整个 `Vec<Book>`。
   - **自测**：编写测试验证 `books.len() == 2` 且顺序正确，运行 `blood test` 验收。
2. **用 `sql.query_as<Book>` 做条件过滤**：插入两本价格或书名不同的书（可在 `Book` 与表结构里加一列 `price: i64`），查出高于指定价格的记录。
   - **自测**：运行 `blood test` 验证返回数量与字段值都匹配。
