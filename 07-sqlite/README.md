# 07 · 用 SQLite 保存书名

[目录](../README.md#章节目录) · [上一章](../06-api/) · [动手练习](#动手练习) · [下一章](../08-download/)

第 06 章的图书 API 从程序里的书单取数据。如果书名改了，总不能每次都去改 `catalog()` 再编译服务。我们先把读写书目的代码单独写出来，用一个 SQLite 内存库验证它，暂时不接 HTTP。

先在目录里登记 1 号书《Blood》，再把书名改成《Blood 2》，最后将它下架。每次改动后都按编号查一次，把三次查询的结果打印在同一行。

```text
Blood -> Blood 2 -> (empty)
```

## 登记第一本书

书名会变，编号保持不变。我们用编号做主键，再用一列存书名，要求它不能为 `NULL`。

在 JDBC 里，经常先创建表，再用 `PreparedStatement` 插入记录。Blood 的 `sql` 包也把 SQL 和参数分开传。用 `sql.exec_script` 执行建表语句，用 `sql.exec` 执行带参数的插入。

```rust
priv fn create_and_insert(title: str) needs { sql.Db } fails { sql.Error } {
    sql.exec_script("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)")?
    let _ = sql.exec("INSERT INTO books(id, title) VALUES (?, ?)", [sql.int(1), sql.text(title)])?
}
```

`sql.int(1)` 和 `sql.text(title)` 把 Blood 的值封装成 SQL 参数，依次绑定到两个占位符。SQLite 的整数使用有符号 64 位表示，所以 `sql.int` 接收 `i64`。函数用 `needs { sql.Db }` 声明它需要数据库服务，调用时无须额外传入连接对象。

同一行有两种问号。引号内的是 SQL 参数占位符。调用末尾的 `?` 属于 Blood，执行失败时，它将 `sql.Error` 传给调用方。成功时 `sql.exec` 返回影响的行数。这次我们会再查一遍结果，用 `let _ = ...` 丢弃计数即可。

把 `title` 换成 `"O'Reilly"`，SQLite 仍会原样存下书名。它解析的 SQL 始终是 `INSERT INTO books(id, title) VALUES (?, ?)`，单引号留在参数值里。占位符能放在值的位置。若想动态选择表或列，SQL 需要的是标识符，例如 `SELECT ? FROM books` 绑定 `"title"` 后会为每行返回常量 `"title"`，无法读到书名。允许用户选择列时，可以把选项映射到预先写好的 SQL。

## 读回 1 号书

查询返回两列，程序希望拿到带字段名的 `Book`。以 JDBC 为例，每拿到一行，就要用 `ResultSet` 的 `getLong("id")` 和 `getString("title")` 取值，再构造一个对象。给 `Book` 加上 `@derive(sql.Row)`，Blood 编译器就会为它生成这段映射代码。

```rust
@derive(sql.Row)
priv struct Book { id: i64, title: str }

priv fn read_title() -> str needs { sql.Db } fails { sql.Error } {
    let books = sql.query_as<Book>("SELECT id, title FROM books WHERE id = ?", [sql.int(1)])?
    if books.is_empty() { "(empty)" } else { books[0].title.clone() }
}
```

`query_as<Book>` 把每行解码为一个 `Book`，返回 `Vec<Book>`。派生代码按查询结果的列名找字段，所以 `SELECT title, id` 也能填好同一个结构体。若在有结果的查询中把 `title` 起别名为 `book_title`，映射就找不到原来的列名，默认会在运行时出错。编译器生成映射时还没有连接数据库，SQL 能否执行、返回的值能否解码，都要等查询执行才知道。

主键保证最多返回一行。找到时，`books[0].title` 借用的是列表里的字符串。`read_title` 返回后列表就销毁了，`.clone()` 让调用方得到一份由自己持有的书名。执行 SQL 失败由 `?` 传播，成功但没有符合条件的记录则得到空列表。这里把后者写成 `"(empty)"` 以便打印。如果真实书名也可能是 `"(empty)"`，就让查询函数返回 `Option<str>`，到显示时再决定如何表示缺失。

## 改名和下架之后，查询有什么变化

为了看清三次查询的先后顺序，这里把 `create_and_insert` 的两行语句直接写进 `demo`。更新和删除使用同一个编号 1，查询函数也始终按这个编号查。每次调用都读取操作后的数据库状态。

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

更新时，占位符依次取新书名和编号。最后一次查询照常执行，只是那一行已经被删除。于是 `demo("Blood")` 依次得到 `["Blood", "Blood 2", "(empty)"]`。

`read_title()` 没有接收连接参数。它怎么知道该去哪个库里查刚才插入的记录？`demo` 和 `read_title` 都声明了 `needs { sql.Db }`。只要在调用 `demo` 之前用 `provide` 打开一个库，里面的三次查询就都能用到它。

```rust
pub fn main() needs { std.sys.Stdio } fails { sql.Error, std.sys.IoError } {
    provide { std.sys.Clock.Live, std.sys.Random.Live, sql.sqlite.Memory } {
        let states = demo("Blood")?
        std.sys.Stdio.write_out("${std.text.join(states, " -> ")}\n")?
    }
}
```

进入 `provide` 时，`sql.sqlite.Memory` 打开一个全新的内存库，库在离开这个块时关闭。三次查询共享这一次打开的库。再次进入一个这样的块，就会得到另一个空库。它适合在测试里为每个用例准备独立的数据，类似 JDBC 里每条测试各自打开并关闭一个 `jdbc:sqlite::memory:` 连接。

按编号查书名，为什么还要提供时钟和随机数？`sql.sqlite.Memory` 打开连接时，会用 `std.sys.Random` 为 SQL 函数 `random()` 和 `randomblob()` 设置随机种子。执行查询前，它还会用 `std.sys.Clock` 更新连接上的时钟。即使这条 SQL 只用到了书号，这两步也会执行。选用内存库的 `main` 提供了这两项服务，`read_title` 仍然只依赖 `sql.Db`。

`provide` 决定的是数据库连接的生存期。它不会把刚才的写入自动合成一次事务。如果要求几次写入要么全部成功、要么全部撤销，还需要显式的事务。[第 20 章](../20-bookstore/)会直接用 `bsqlite` 管理连接和事务。本章的程序打印完三次查询的结果就关闭内存库，磁盘上不会留下数据库文件。

## 动手练习

从仓库根目录进入[练习包](starter/)。首次运行需要下载 `sql` 和 `sql.sqlite` 等依赖，已缓存时可按 [package.lock](starter/package.lock) 离线复用。只修改 [starter/main.blood](starter/main.blood)。

```sh
cd 07-sqlite/starter
blood check
blood test --list
blood test --tag step1
```

起点能通过静态检查，列出三条测试。最后一条命令选中一条测试，由于 `read_title` 暂时返回空字符串，测试会在检查缺失结果时失败。

| 位置 | 完成后的行为 | 验证 |
|---|---|---|
| `TODO(Step 1)` · `read_title` | 用现成的 `Book` 查询 1 号书。库里只有 2 号书时应返回 `"(empty)"`，插入 1 号书后能读到 `"Blood"` | `blood test --tag step1`，1 条通过 |
| `TODO(Step 2)` · `demo` | 每次写操作后都调用 `read_title`。测试传入带单引号的 `"O'Reilly"`，期望得到 `["O'Reilly", "Blood 2", "(empty)"]` | `blood test --tag step2`，1 条通过 |
| `TODO(Step 3)` · `main` | 提供时钟、随机数服务和内存数据库，调用 `demo("Blood")`，用 `" -> "` 连接三项后输出 | `blood run`，显示开头那一行 |

检查整个练习包。应有三条测试通过，其余命令也应成功。

```sh
blood test
blood check
blood lint main.blood
blood build
```

可以用 `diff -u main.blood ../solution/main.blood` 查看[参考实现](solution/main.blood)的三个函数。两边使用相同的分步测试。

### 把电子书里的书名写进目录

店员拿到一本 `001.epub`，文件名里没有书名。书的封面写着《山与海》，第一章的标题是「序」。登记时该读哪个字段？

[第三条测试](starter/epub_tests.blood)先用 `epub.encode` 在内存里做了一本只有一章的电子书，把「山与海」写入整本书的 `title`，把「序」写入章节的 `title`。`data` 就是生成的 EPUB 文件内容。接下来把它当作刚收到的文件来读。

```rust
let book = epub.Book.open(data)?
provide { std.sys.Clock.Live, std.sys.Random.Live, sql.sqlite.Memory } {
    let states = demo(book.metadata().title)?
    assert states == ["山与海", "Blood 2", "(empty)"]
}
```

`metadata()` 取出整本书的书目信息。只换了传给 `demo` 的字符串，原来的 SQL 和参数绑定都可以照用。这里为了检验插入、改名、下架三个步骤，最后仍会删掉记录。做真正的导入器时要把插入那一步单独留下。

在练习包运行 `blood test --tag epub`。试着只改章节标题，第一次查询应该仍然得到「山与海」。再改整本书的标题，看看哪条断言会失败。`epub` 放在 `test_deps` 里，只有测试需要它。想一次登记多本书，可以继续做[电子书入库练习](../ROADMAP.md#从电子书文件建立目录)。

### 一次查询两本书

用一条 `INSERT INTO books(id, title) VALUES (?, ?), (?, ?)` 插入两本书，先插编号 2，再插编号 1。用 `SELECT title, id FROM books ORDER BY id` 取回结果。写一条测试同时检查两个编号的顺序和对应书名，区分 SQL 的行排序和 `sql.Row` 的列映射。若要改成查指定编号范围，在 `ORDER BY` 前加 `WHERE id >= ?` 并绑定下界，验证只返回符合条件的书。

[上一章 · 提供图书 API](../06-api/) · [目录](../README.md#章节目录) · [下一章 · 并发下载两本书](../08-download/)
