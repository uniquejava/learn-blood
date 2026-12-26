# 07 · 用 SQLite 保存书名

[目录](../README.md#已有章节) · [上一章](../06-api/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../08-download/)

这一章我们引入 `bsqlite` 包，在内存数据库里建一张图书表，一口气跑通建表、参数化插入、查询、更新与删除，同时学会用 `defer` 搭配 `move` 在任何退出路径上稳稳关掉数据库连接。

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

- [starter/package.blood](starter/package.blood)：包清单，声明外部依赖 `bsqlite`（`source: .Blood`，需要 `.Clock`、`.Fs`、`.Stdio` 能力）。
- [starter/package.lock](starter/package.lock)：依赖锁文件，固定 `bsqlite` 的精确版本。
- [starter/main.blood](starter/main.blood)：源码骨架，留好了 `read_title`、`demo`、`main` 的 `TODO(Step N)` 占位与两条分步测试。

> **关于联网拉取依赖的说明**：本章依赖外部包 `bsqlite`。首次运行 `blood check` / `blood test` / `blood run` 时需要联网从 GitHub 拉取并缓存依赖；缓存到本地后就可以离线运行了。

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

## Step 1：实现 `read_title`——查询第一行书名并处理空表

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `read_title` 函数。

### 写什么

把 `read_title` 补全如下：

```rust
priv fn read_title(mut db: bsqlite.Database) -> str needs { std.sys.Fs } fails { bsqlite.Error } {
    let rows = db.query("SELECT title FROM books WHERE id = 1")?
    let .Some(cell) = rows.cell(0, 0) else { return "(empty)" }
    cell.as_str() ?? "(not text)"
}
```

### 为什么这样写

1. **为什么参数写 `mut db: bsqlite.Database`**：我们在[第 01 章](../01-guess/)和[第 04 章](../04-todo/)见过可变借用参数——因为执行 SQL 查询会改变数据库连接内部状态，所以参数和后续调用点都要显式标出 `mut`。
2. **用 `let ... else` 区分“查无此行”**：把记录删掉之后，`SELECT title FROM books WHERE id = 1` 本身依然执行成功，只是返回空结果集，`rows.cell(0, 0)` 会返回 `Option` 枚举的 `.None`。这里的 `let .Some(cell) = rows.cell(0, 0) else { return "(empty)" }` 会在取不到第一行第一列时立刻早返回 `"(empty)"`。
3. **用 `??` 给类型转换兜底**：我们在[第 01 章](../01-guess/)用过 `??` 运算符（左边是 `.None` 或失败时，改用右边的值）。`cell.as_str()` 会把单元格里的文本取出，万一列里存的不是文本类型，就用 `?? "(not text)"` 兜底返回说明文本。（如果在真实业务里，某本书的书名本身就可能叫 `"(empty)"`，那更严谨的做法是把返回类型改成 `Option<str>`。）

### 怎么验证

运行第 1 步测试：

```sh
blood test --tag step1
```

预期 1 条测试通过（`passed=1 failed=0`），验证空表查询返回 `"(empty)"`，插入记录后能正确读回文本。

> **常见小坑**
> - 注意 `rows.cell(0, 0)` 的行列下标都从 `0` 开始，且当查询结果为空时它返回的是 `.None`，而不是报错，因此不要在 `rows.cell(0, 0)` 后面加 `?`。

---

## Step 2：实现 `demo`——用 `defer` 护航并用参数绑定跑通增删改查

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `demo` 函数。

### 写什么

把 `demo` 补全如下：

```rust
priv fn demo(title: str) -> Vec<str> needs { std.sys.Fs } fails { bsqlite.Error } {
    let db = bsqlite.Database.open_memory_rw()?
    defer bsqlite.Database.close(move db)

    let _ = db.exec("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)")?
    let params: Vec<bsqlite.OwnedVal> = [bsqlite.OwnedVal.text(title)]
    let _ = db.exec_params("INSERT INTO books VALUES (1, ?)", params.view_of())?
    let before = read_title(mut db)?
    let _ = db.exec("UPDATE books SET title = 'Blood 2' WHERE id = 1")?
    let after = read_title(mut db)?
    let _ = db.exec("DELETE FROM books WHERE id = 1")?
    [before, after, read_title(mut db)?]
}
```

### 为什么这样写

1. **用 `defer bsqlite.Database.close(move db)` 保证连接必关**：`defer` 会把关闭数据库的语句挂在当前函数作用域退出时自动执行——无论函数是正常走到最后一行返回，还是半路被某个 `?` 提前打断退出，连接都会稳稳关闭。注意里面的 `move db`：因为关闭连接要消耗并释放它，这里用 `move` 把 `db` 的所有权正式交给 `close`（所有权转移规则会在[第 11 章](../11-ownership/)详述）。
2. **用 `OwnedVal.text(title)` 参数绑定防注入**：如果传入的书名叫 `"O'Reilly"` 或 `"Reader's Guide"`，直接拼 SQL 字符串肯定会因为单引号导致语法错误甚至 SQL 注入。用 `[bsqlite.OwnedVal.text(title)]` 构造参数列表，再通过 `params.view_of()` 借给 `exec_params` 填入 SQL 里的占位符 `?`，驱动会自动安全地处理所有特殊字符。
3. **分清同一行里的两个 `?`**：
   ```rust
   let _ = db.exec_params("INSERT INTO books VALUES (1, ?)", params.view_of())?
   ```
   字符串里面的 `?` 是 SQLite 的参数占位符；而行尾那个 `?` 是 Blood 的错误传播运算符。
4. **测试里为什么写 `provide { std.sys.MemFs }`**（来自[第 03 章](../03-config/)的技巧）：`bsqlite` 在包声明里需要 `std.sys.Fs` 能力，在测试中用 `provide { std.sys.MemFs }` 提供内存文件系统替身，就能零磁盘副作用地跑通全套测试。

### 怎么验证

运行第 2 步测试：

```sh
blood test --tag step2
```

预期 1 条测试通过：它专门传入带单引号的 `"O'Reilly"`，验证三个时刻依次返回 `"O'Reilly"`、`"Blood 2"` 和 `"(empty)"`。

> **常见小坑**
> - 调用 `read_title(mut db)?` 时别漏掉调用处的 `mut`；否则编译器会报错提示缺少可变借用标记。
> - `db.exec(...)` 会返回受影响行数等值，所以前面用 `let _ = ...?` 显式忽略返回值。

---

## Step 3：实现 `main`——格式化输出三阶段结果

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

```rust
pub fn main() needs { std.sys.Fs, std.sys.Stdio } fails { bsqlite.Error, std.sys.IoError } {
    let states = demo("Blood")?
    std.sys.Stdio.write_out("${std.text.join(states, " -> ")}\n")?
}
```

### 为什么这样写

1. **组合两类能力与两类错误**：`main` 自己要打印终端（`std.sys.Stdio`，可能出 `IoError`），同时调用了需要 `std.sys.Fs` 的 `demo`（可能出 `bsqlite.Error`），因此签名把两套 `needs` 和两套 `fails` 合并声明出来。
2. **用 `std.text.join` 拼接状态列表**：`demo("Blood")?` 返回一个包含三个元素的 `Vec<str>`，传给 `std.text.join(states, " -> ")` 就能用 `" -> "` 一行拼成清晰的演变过程。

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

把“开内存库、建表、参数化插入并自动关闭连接”放在三种语言里对照一下：

```java
// Java (JDBC)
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

```rust
// Rust (rusqlite)
let db = Connection::open_in_memory()?;
db.execute("CREATE TABLE books(id INTEGER PRIMARY KEY, title TEXT NOT NULL)", [])?;
db.execute("INSERT INTO books VALUES (1, ?1)", params![title])?;
// Connection 实现 Drop，离开作用域自动关闭
```

- **资源清理时机**：Java 依赖 `try-with-resources` 代码块缩进；Rust 依赖结构体实现 `Drop` 在离开作用域时自动清理；Blood 则用 `defer bsqlite.Database.close(move db)` 显式把清理动作注册到作用域末尾，不用额外套一层缩进，而且 `move db` 在编译器层面保证了关闭后不会再被误用。

---

## 课后挑战

试着在 `starter/main.blood` 上完成下面两个小练习：

1. **更新语句也用参数绑定**：把 `demo` 里的 `UPDATE` 语句改成 `exec_params`，新书名换用带单引号的 `"Beginner's Guide"`。记得把 `step2` 测试里 `states[1]` 的断言同步改成 `"Beginner's Guide"`。
   - **自测**：运行 `blood test` 确认带单引号的更新结果同样能安全入库并读回。
2. **多插一条记录**：再插入一条 `id` 为 `2` 的书，删掉 `id = 1` 后按 `ORDER BY id` 查询所有书名，验证结果集里只剩下第 2 本书。
   - **自测**：编写一条测试验证上述行为，运行 `blood test` 验收。
