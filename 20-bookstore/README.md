# 20 · 终极综合实战：本地图书订购服务

[目录](../README.md#章节目录) · [上一章](../19-timeout/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../21-verify/)

走完前 19 章，你手里已经攒齐了一整套 Blood 工程工具箱：JSON 编解码、多文件包、HTTP API 契约、SQLite 参数绑定与事务、作用域依赖注入、显式错误处理、所有权与线性资源、任务池并发、`Shared<Mutex<T>>` 互斥保护以及 `with_timeout` 超时取消。

最后一章，我们不再拆成孤立的语法练习，而是把前面学过的所有积木真正拼成一座**本地图书订购服务**：

- **CLI 批量导入中文书目**：读取带中文书名的 `catalog.json`，用参数化 SQL 与事务写进 SQLite（第 03、04、07 章）；
- **可插拔运费与下游通知**：用 `shareable service` + `layer` 自由切换标准运费 / 免邮活动、极速通知 / 慢速通知，并在锁外给下游通知套上 `with_timeout`（第 09、19 章）；
- **并发抢购最后一本不超卖**：用 `Shared<Mutex<bsqlite.Database>>` 配合 SQLite 事务，确保两位买家同时抢最后 1 本书时恰好放行 1 单、拒绝 1 单（返回 HTTP `409 Conflict`），模拟写入失败时库存原封不动回滚（第 10、18 章）；
- **真实可运行的 HTTP 服务**：用 `@derive(http.Api)` 暴露 `GET /books`、`GET /books/{id}`、`POST /orders`，既支持零端口 `http.Call.Loopback` 离线测试，也能直接起服真刀真枪用 `curl` 下单（第 06 章）。

> 本章同时依赖 `http` 与 `bsqlite`，已合并好 `package.lock`（复用第 06、07 章缓存包，可直接离线构建）。

## 先看成品效果

默认 `demo` 模式会在内存 SQLite 数据库里一口气演练全部四大验收场景：

```text
imported=3 title=深入浅出 Blood
race succeeded=1 OutOfStock=1 total_cents=7800 stock=0
rollback book_id=2 stock=5
timeout book_id=3 notified=false stock=1
```

四行输出对应四道硬指标：

1. **中文导入**：成功导入 `catalog.json` 中的 3 本中文书，1 号书为《深入浅出 Blood》（68.00 元，库存 1）。
2. **并发抢购最后一本**：`Alice` 与 `Bob` 同时抢 1 号书——标准运费满 80 元包邮、不足加收 10 元，最终恰好 1 人以 `7800` 分成交、1 人收到 `.OutOfStock`，库存归零 `stock=0`。
3. **异常事务回滚**：2 号书《并发编程实战》（库存 5）在扣减库存后模拟写入故障，事务自动回滚，`stock` 稳稳保持 `5`。
4. **下游通知超时不拖死订单**：3 号书《SQLite 权威指南》下单时注入慢速通知 `SlowNotifier(200)` 配合 30 ms 超时，订单照常扣库落库，下游通知及时取消返回 `notified=false`，绝不拖垮主流程或留下孤儿任务。

想先体验成品（包括把目录导入本地 SQLite 文件并起 HTTP 服务），可以在 `solution/` 里运行：

```sh
cd 20-bookstore/solution
blood run
blood run -- import catalog.json bookstore.db
blood run -- serve bookstore.db
```

另开一个终端试试直接请求本地服务（试完按 `Ctrl+C` 停服，生成的 `bookstore.db` 已被 `.gitignore` 忽略）：

```sh
curl -s http://127.0.0.1:18768/books
curl -s -i -X POST http://127.0.0.1:18768/orders \
  -H 'content-type: application/json' \
  -d '{"book_id":1,"buyer":"Alice"}'
# 再买一次同一本（库存已归 0），应返回 409 Conflict：
curl -s -i -X POST http://127.0.0.1:18768/orders \
  -H 'content-type: application/json' \
  -d '{"book_id":1,"buyer":"Bob"}'
```

体验完记得回到 `20-bookstore/`，我们从 `starter/` 起步，分 4 步亲手把整座图书订购服务搭建起来。

---

## 准备工作：认识目录结构并确认起点

打开 [20-bookstore/](.) 目录，看看这个同 `namespace lesson20` 多文件包的分层结构：

```text
starter/
├── package.blood         包清单（依赖 http 与 bsqlite）
├── package.lock          合并后的依赖锁文件
├── catalog.json          带中文书名的示例图书目录
├── models.blood          已保留：Book、OrderRequest、OrderReceipt、StoreError
├── store.blood           Step 1：建表、批量导入、查询与事务性扣库下单
├── shipping.blood        Step 2：运费策略与带超时的下游通知 service/layer
├── service.blood         Step 3：锁外通知下单、HTTP 状态映射与 BookstoreApi
├── main.blood            Step 4：demo 四大场景验收与 import/serve 命令入口
└── bookstore_tests.blood 8 条按 step1–step3 分组的全链路单元测试
```

先进入 `starter/`，确认初始环境是通的：

```sh
cd 20-bookstore/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 8 条分步测试：

- `@tag("step1")`：`import preserves Chinese titles, prices and stock in id order`、`a bad row rolls back earlier upserts in the same catalog`、`failure after deduction rolls back stock and leaves no order`
- `@tag("step2")`：`shipping policies agree at the threshold and differ below it`、`a fast notifier completes and a slow one cancels promptly`
- `@tag("step3")`：`HTTP loopback lists books, creates an order and rejects a second order`、`two buyers race for the last copy and only one order commits`、`notification runs after unlock and timeout keeps the committed order`

> **动手前先跑一次 `blood test --tag step1` 看到 3 条全红是正常的，每完成一步让对应标签全绿再往下走。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `store.blood` 实现 SQLite 存储层与事务回滚

先打好数据底座：建表、导入中文 JSON 目录、查询书目，以及最核心的 `reserve_and_record`——在同一个 SQLite 事务里完成“查库存 → 扣库存 → 写订单”，任何一步出错全部回滚。

### 改哪里

打开 [starter/store.blood](starter/store.blood)，补全带 `// TODO(Step 1)` 注释的五个函数（顺手添加 `integer`、`number`、`read_book` 和 `Rejected` 辅助定义）。

### 写什么

```rust
pub fn init_schema(mut db: bsqlite.Database) needs { std.sys.Fs } fails { bsqlite.Error } {
    let _ = db.exec("CREATE TABLE IF NOT EXISTS books(id INTEGER PRIMARY KEY, title TEXT NOT NULL, price_cents INTEGER NOT NULL, stock INTEGER NOT NULL)")?
    let _ = db.exec("CREATE TABLE IF NOT EXISTS orders(id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL, buyer TEXT NOT NULL, total_cents INTEGER NOT NULL)")?
}

// SQLite INTEGER is signed, including when a value comes from JSON.
priv fn integer(value: u64) -> bsqlite.OwnedVal fails { bsqlite.Error } {
    if value > std.i64.MAX.to_u64() { fail .IntegerOverflow }
    .Int(value.to_i64())
}

pub fn import_catalog(mut db: bsqlite.Database, json_text: str) -> u64
    needs { std.sys.Fs } fails { StoreError } {
    let books = std.json.decode<Vec<Book>>(json_text) catch { err => fail .BadJson(err) }
    db.transaction { mut tx =>
        for book in books {
            let _ = tx.exec_params("INSERT OR REPLACE INTO books(id, title, price_cents, stock) VALUES (?, ?, ?, ?)",
                [integer(book.id)?, bsqlite.OwnedVal.text(book.title), integer(book.price_cents)?, integer(book.stock)?])?
        }
        books.len()
    } catch { err => fail .Db(err) }
}

priv fn number(rows: bsqlite.RowSet, row: u64, col: u64) -> u64 fails { bsqlite.Error } {
    let .Some(cell) = rows.cell(row, col) else { fail .Mismatch }
    let value = cell.as_i64() ?? fail .Mismatch
    if value < 0 { fail .Mismatch }
    value.to_u64()
}

priv fn read_book(rows: bsqlite.RowSet, row: u64) -> Book fails { bsqlite.Error } {
    let .Some(title) = rows.cell(row, 1) else { fail .Mismatch }
    Book {
        id: number(rows, row, 0)?,
        title: title.as_str() ?? fail .Mismatch,
        price_cents: number(rows, row, 2)?,
        stock: number(rows, row, 3)?,
    }
}

pub fn list_books(mut db: bsqlite.Database) -> Vec<Book> needs { std.sys.Fs } fails { StoreError } {
    try {
        let rows = db.query("SELECT id, title, price_cents, stock FROM books ORDER BY id ASC")?
        let books: Vec<Book> = []
        for i in 0..rows.len() { books.push(read_book(rows, i)?) }
        books
    } catch { err => fail .Db(err) }
}

pub fn get_book(mut db: bsqlite.Database, id: u64) -> Book needs { std.sys.Fs } fails { StoreError } {
    if id > std.i64.MAX.to_u64() { fail .NotFound }
    let rows = db.query_params("SELECT id, title, price_cents, stock FROM books WHERE id = ?",
        [.Int(id.to_i64())]) catch { err => fail .Db(err) }
    if rows.is_empty() { fail .NotFound }
    read_book(rows, 0) catch { err => fail .Db(err) }
}

// Keep domain rejections distinct from SQL errors across the transaction boundary.
priv struct Rejected { reason: StoreError }

pub fn reserve_and_record(mut db: bsqlite.Database, req: OrderRequest, shipping_cents: u64,
    fail_after_deduct: bool) -> OrderReceipt needs { std.sys.Fs } fails { StoreError } {
    db.transaction { mut tx =>
        let book = get_book(mut tx, req.book_id) catch { reason => fail Rejected { reason } }
        if book.stock == 0 { fail Rejected { reason: .OutOfStock } }
        let changed = tx.exec_params("UPDATE books SET stock = stock - 1 WHERE id = ? AND stock > 0",
            [integer(book.id)?])?
        if changed == 0 { fail Rejected { reason: .OutOfStock } }
        if fail_after_deduct { fail bsqlite.Error.Io }

        if shipping_cents > std.i64.MAX.to_u64() - book.price_cents { fail bsqlite.Error.IntegerOverflow }
        let total_cents = book.price_cents + shipping_cents
        let _ = tx.exec_params("INSERT INTO orders(book_id, buyer, total_cents) VALUES (?, ?, ?)",
            [integer(book.id)?, bsqlite.OwnedVal.text(req.buyer), integer(total_cents)?])?
        OrderReceipt {
            order_id: tx.last_insert_rowid().to_u64(), book_id: book.id, title: book.title,
            buyer: req.buyer.clone(), total_cents, notified: false,
        }
    } catch {
        Rejected { reason } => fail reason,
        err => fail .Db(err),
    }
}
```

### 为什么这样写

1. **守住 JSON `u64` 到 SQLite 有符号 `INTEGER` 的边界**：SQLite 的整数列是 64 位有符号整数，用 `integer()` 显式校验 `value <= std.i64.MAX`，如果 JSON 里混进超出范围的脏数据，整个 `import_catalog` 事务都会原子回滚，绝不会导入一半好数据、一半坏数据！
2. **用 `Rejected { reason }` 跨过 `db.transaction` 保留领域错误**：`bsqlite.Database.transaction` 只要闭包内发生 `fail` 就会自动执行 `ROLLBACK` 并把错误抛出来。把业务拒绝（`.NotFound`、`.OutOfStock`）包进 `Rejected` 抛出，既能享受自动回滚，又不会在 `catch` 时和真正的数据库故障 `bsqlite.Error` 混为一谈。
3. **参数绑定防注入、原样保留中文与单引号**：书名 `"深入浅出 Blood"` 或带单引号的 `"O'Reilly"` 全都走 `bsqlite.OwnedVal.text(...)` 参数绑定，零拼接 SQL。

### 怎么验证

在 `20-bookstore/starter` 目录下运行第 1 步的 3 条测试：

```sh
blood test --tag step1
```

预期 3 条测试全部通过，验证中文目录导入、坏行整批回滚以及扣库后故障回滚。

---

## Step 2：在 `shipping.blood` 实现可插拔运费与带超时的下游通知

这一步把[第 09 章](../09-injection/)的依赖注入和[第 19 章](../19-timeout/)的 `with_timeout` 结合起来。注意一个关键修饰词：`pub shareable service`——因为后面第 3 步会有多个并发买家在 `fork` 里同时调用 `Shipping` 和 `Notifier`，服务声明必须带 `shareable`，才能安全地跨并发任务共享！

### 改哪里

打开 [starter/shipping.blood](starter/shipping.blood)，找到带 `// TODO(Step 2)` 注释的四个 `layer` 实现和 `notify_with_timeout` 函数。

### 写什么

```rust
pub layer StandardShipping: Shipping {
    fn fee_cents(price_cents: u64) -> u64 {
        if price_cents >= 8000 { 0 } else { 1000 }
    }
}

pub layer FreeShipping: Shipping {
    fn fee_cents(_price_cents: u64) -> u64 { 0 }
}

pub layer FastNotifier: Notifier {
    fn notify(_order_id: u64, _buyer: str) {}
}

pub layer SlowNotifier(delay_ms: i64): Notifier needs { std.tasks.Tasks } {
    fn notify(_order_id: u64, _buyer: str) fails { std.tasks.Cancelled } {
        std.tasks.sleep(std.time.millis(delay_ms))?
    }
}

pub fn notify_with_timeout(order_id: u64, buyer: str, timeout_ms: i64) -> bool
    needs { Notifier, std.tasks.Tasks } {
    try {
        with_timeout(std.time.millis(timeout_ms)) {
            Notifier.notify(order_id, buyer)?
        }
        true
    } catch {
        std.tasks.Timeout {} | std.tasks.Cancelled {} => false,
    }
}
```

### 为什么这样写

1. **把 `needs { std.tasks.Tasks }` 放在 `SlowNotifier` 层上，而不是污染接口**：`Notifier` 服务签名本身只声明 `fails { std.tasks.Cancelled }`，快实现 `FastNotifier` 完全不依赖调度器，只有真正要 `sleep` 的 `SlowNotifier` 才在 `layer` 头声明 `needs { std.tasks.Tasks }`。
2. **超时降级不拖垮订单**：下游发通知（如邮件/短信）属于非核心副作用，一旦超出 `timeout_ms`，`with_timeout` 会立刻取消并收口慢任务，返回 `false` 记入回执 `receipt.notified`，绝不让已扣款的订单一直卡死。

### 怎么验证

运行第 2 步的 2 条测试：

```sh
blood test --tag step2
```

预期 2 条测试全部通过（校验满 80 元包邮边界，以及 `SlowNotifier(200)` 在 25 ms 超时下迅速取消返回 `false`）。

---

## Step 3：在 `service.blood` 实现锁外通知下单、HTTP 状态映射与 `LiveBookstore`

先看清一条高并发服务里最值钱的架构边界：

```text
买家请求 ──► 获取 Shared<Mutex<Database>> 锁
              ├── 查书价、算 Shipping.fee_cents
              └── SQLite 事务：扣库存 + 写 orders（微秒级提交）
           ◄── 释放 Mutex 锁！
           ──► 锁外调用 notify_with_timeout(...)（即使慢 200ms 也不挡住其他买家！）
```

把慢速 I/O（下游通知）挪到**解锁之后**再执行，意味着在并发调用 `place_order` 时（比如 `race_last_copy` 或多工人并发场景），哪怕某个买家的短信通知卡了 30 ms，数据库互斥锁早已放开，其他并发任务查询书目或抢购别的书完全不被锁住！`bookstore_tests.blood` 里还专门写了一个 `ProbeNotifier`，在通知被调用的那一瞬间用 `Shared.try_with_mutex(db)` 探测锁是不是已经释放、事务是不是已经提交。

> **小提示**：本章 `cmd_serve` 为了让代码保持像[第 06 章](../06-api/)那样紧凑易读，直接用了单事件循环的 `http.serve(18768)`；如果在真实生产环境里需要把慢速下游通知接入并发 HTTP 请求，只需结合[第 16 章](../16-io-concurrency/)的 `http.BoundServer` + `http.WorkerPool` 把处理器派发给工作线程池即可。

### 改哪里

打开 [starter/service.blood](starter/service.blood)，补全带 `// TODO(Step 3)` 注释的 `place_order`、`impl http.Status for StoreError` 和 `LiveBookstore`。

### 写什么

```rust
pub fn place_order(db: view std.sync.Shared<std.sync.Mutex<bsqlite.Database>>, req: OrderRequest,
    notify_timeout_ms: i64, fail_after_deduct: bool) -> OrderReceipt
    needs { Shipping, Notifier, std.tasks.Tasks, std.sys.Fs } fails { StoreError } {
    let receipt = std.sync.Shared.with_mutex(db) { mut conn =>
        let book = get_book(mut conn, req.book_id)?
        let fee = Shipping.fee_cents(book.price_cents)
        reserve_and_record(mut conn, req, fee, fail_after_deduct)?
    }
    // The transaction has committed and the mutex is free before the downstream call.
    receipt.notified = notify_with_timeout(receipt.order_id, receipt.buyer, notify_timeout_ms)
    receipt
}

impl http.Status for StoreError {
    fn status(err: Self) -> u16 {
        match err {
            .NotFound => 404,
            .OutOfStock => 409,
            .BadJson(_) => 422,
            .Db(_) | .Io(_) => 500,
        }
    }
}
```

以及 `LiveBookstore` 层：

```rust
pub layer LiveBookstore(db: std.sync.Shared<std.sync.Mutex<bsqlite.Database>>,
    notify_timeout_ms: i64): BookstoreApi needs { Shipping, Notifier, std.tasks.Tasks, std.sys.Fs } {
    fn list() -> Vec<Book> fails { StoreError } {
        std.sync.Shared.with_mutex(db) { mut conn => list_books(mut conn)? }
    }

    fn get(id: u64) -> Book fails { StoreError } {
        std.sync.Shared.with_mutex(db) { mut conn => get_book(mut conn, id)? }
    }

    fn create_order(req: OrderRequest) -> OrderReceipt fails { StoreError } {
        place_order(db, req, notify_timeout_ms, false)?
    }
}
```

### 为什么这样写

1. **一行 `impl http.Status for StoreError` 打通 REST 状态码**：只要为错误枚举实现 `http.Status`，`@derive(http.Api)` 就会自动把领域错误映射成标准 `application/problem+json` 响应：

   | 请求与场景 | HTTP 状态码 |
   |---|---:|
   | `GET /books` / `GET /books/1` | `200 OK` |
   | `GET /books/99` 或为不存在的书下单 | `404 Not Found` |
   | `POST /orders` 下单成功 | `201 Created` |
   | `POST /orders` 买到已售罄的书（`.OutOfStock`） | `409 Conflict` |
   | `POST /orders` 请求体 JSON 格式非法 | `422 Unprocessable Content` |

2. **`LiveBookstore` 接收隐式借用的 `Shared<Mutex<Database>>`**：所有 HTTP 路由处理器共享同一个受互斥锁保护的连接，既能用 `http.Call.Loopback` 零端口测完，也能直接交给 `http.serve(18768)` 跑成真实服务。

### 怎么验证

运行第 3 步的 3 条测试：

```sh
blood test --tag step3
```

预期 3 条测试全部变绿：

- `"HTTP loopback lists books, creates an order and rejects a second order"`（验证 `200` / `201` / `404` / `409` 全链路）
- `"two buyers race for the last copy and only one order commits"`（两人并发抢 1 本库存，1 成 1 拒，库存归 0）
- `"notification runs after unlock and timeout keeps the committed order"`（用 `ProbeNotifier` 验证通知开始前锁已释放且事务已提交，超时后订单照常留存）

---

## Step 4：在 `main.blood` 实现 `demo` 与 `cmd_import`

最后把整套服务串联进命令行入口！`main.blood` 里已经为你准备好了并发抢购辅助函数 `race_last_copy`、目录加载函数 `load_catalog`、`cmd_serve` 服务端启动逻辑和 `main()` 命令行分发器。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 4)` 注释的 `demo` 和 `cmd_import`。

### 写什么

```rust
priv fn demo() needs { std.sys.Fs, std.sys.Stdio, std.tasks.Tasks }
    fails { bsqlite.Error, StoreError, std.sys.IoError, std.Malformed } {
    let db = std.sync.Shared.new_mutex(bsqlite.Database.open_memory_rw()?)
    defer std.sync.Shared.release_mutex_with(move db, { move conn => bsqlite.Database.close(move conn) })

    let imported = std.sync.Shared.with_mutex(db) { mut conn =>
        init_schema(mut conn)?
        load_catalog(mut conn, "catalog.json")?
    }
    let first = std.sync.Shared.with_mutex(db) { mut conn => get_book(mut conn, 1)? }
    std.sys.Stdio.write_out("imported=$imported title=${first.title}\n")?

    provide { StandardShipping, FastNotifier } {
        let results = race_last_copy(db)
        let succeeded: u64 = 0
        let rejected: u64 = 0
        let total_cents: u64 = 0
        for result in move results {
            match result {
                .Ok(receipt) => {
                    succeeded += 1
                    total_cents = receipt.total_cents
                },
                .Err(.OutOfStock) => rejected += 1,
                .Err(err) => fail err,
            }
        }
        let last = std.sync.Shared.with_mutex(db) { mut conn => get_book(mut conn, 1)? }
        assert succeeded == 1 && rejected == 1 && total_cents == 7800 && last.stock == 0
        std.sys.Stdio.write_out("race succeeded=$succeeded OutOfStock=$rejected total_cents=$total_cents stock=${last.stock}\n")?

        let req = OrderRequest { book_id: 2, buyer: "Alice" }
        let failed = try place_order(db, req, 100, true)
        let second = std.sync.Shared.with_mutex(db) { mut conn => get_book(mut conn, 2)? }
        assert failed is .Err(.Db(.Io)) && second.stock == 5
        std.sys.Stdio.write_out("rollback book_id=2 stock=${second.stock}\n")?
    }

    provide { StandardShipping, SlowNotifier(200) } {
        let receipt = place_order(db, OrderRequest { book_id: 3, buyer: "Bob" }, 30, false)?
        let third = std.sync.Shared.with_mutex(db) { mut conn => get_book(mut conn, 3)? }
        assert !receipt.notified && third.stock == 1
        std.sys.Stdio.write_out("timeout book_id=3 notified=${receipt.notified} stock=${third.stock}\n")?
    }
}

priv fn cmd_import(path: str, db_path: str) needs { std.sys.Fs, std.sys.Stdio }
    fails { bsqlite.Error, StoreError, std.sys.IoError, std.Malformed } {
    let conn = bsqlite.Database.open_rw(db_path)?
    defer bsqlite.Database.close(move conn)
    init_schema(mut conn)?
    let imported = load_catalog(mut conn, path)?
    std.sys.Stdio.write_out("imported=$imported\n")?
}
```

### 为什么这样写

留意 `demo` 开头那一行极其优雅的线性资源清理：

```rust
let db = std.sync.Shared.new_mutex(bsqlite.Database.open_memory_rw()?)
defer std.sync.Shared.release_mutex_with(move db, { move conn => bsqlite.Database.close(move conn) })
```

`bsqlite.Database` 本身需要显式 `close`，外层又包了一层线性 `Shared<Mutex<...>>`。用 `Shared.release_mutex_with` 挂上释放回调，无论 `demo` 正常结束还是中途出错返回，都会在最后一份引用归零时自动调用 `bsqlite.Database.close(move conn)`，两层线性资源一次收得干干净净！

### 怎么验证

在 `20-bookstore/starter` 目录下依次检查并跑通 `demo` 和 `import`：

```sh
blood check
blood run
blood run -- import catalog.json bookstore.db
rm -f bookstore.db
```

预期 `blood run` 输出全部四行验收报告：

```text
imported=3 title=深入浅出 Blood
race succeeded=1 OutOfStock=1 total_cents=7800 stock=0
rollback book_id=2 stock=5
timeout book_id=3 notified=false stock=1
```

---

## 最终验收

在 `20-bookstore/starter/` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint models.blood
blood lint store.blood
blood lint shipping.blood
blood lint service.blood
blood lint main.blood
blood lint bookstore_tests.blood
blood build
```

8 条测试、六个 `.blood` 文件 lint 与构建全绿后，回到 `20-bookstore/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## 回望全书：20 章积木如何拼成一座服务

| 你在本章写下的代码 | 对应的前置章节 |
|---|---|
| `models.blood` 的 `@derive(std.Json)` 与中文 `catalog.json` | [第 03 章](../03-config/) · [第 04 章](../04-todo/) |
| `store.blood` 的参数绑定（升级为底层 `bsqlite` + `db.transaction` 回滚） | [第 07 章](../07-sqlite/) |
| `shipping.blood` 的 `shareable service`、`layer` 与 `provide` 切换 | [第 09 章](../09-injection/) |
| `StoreError` 枚举、`try` / `catch` 与 `impl http.Status` | [第 10 章](../10-option-result/) |
| `service.blood` 的 `@derive(http.Api)` 与 `http.Call.Loopback` | [第 06 章](../06-api/) |
| `Shared<Mutex<Database>>`、`release_mutex_with` 与锁外通知 | [第 11 章](../11-ownership/) · [第 18 章](../18-mutex/) |
| `scope` / `fork` 并发抢购与 `with_timeout` 下游取消 | [第 15 章](../15-pool/) · [第 19 章](../19-timeout/) |

---

## 课后挑战

恭喜通关前 20 章！接下来可以先进入[第 21 章 · 属性测试与模型检查](../21-verify/)，补齐 Blood 最具特色的 `std.Tape` 随机属性测试与 `pkg/verify` 有限状态证明；如果想继续把这座图书订购服务打磨得更像真实线上系统，也可以试试下面三个延伸改造：

1. **增加 `GET /orders` 订单列表接口**：在 `store.blood` 增加 `list_orders`，在 `BookstoreApi` 挂上 `@http.get(path: "/orders")`，再补一条 `http.Call.Loopback` 测试，确认下单后的记录能按创建时间顺序查出来。
2. **用 `Channel` 做一个异步通知重试队列**：结合[第 17 章](../17-channel/)，当 `notify_with_timeout` 超时返回 `false` 时，把 `(order_id, buyer)` 放进一条有界通道，由后台通知工人异步重试，避免丢通知也不撑爆内存。
3. **支持命令行切换免邮活动**：给 `blood run -- serve` 增加一个 `--free-shipping` 开关，启动时按参数在 `provide { StandardShipping, ... }` 与 `provide { FreeShipping, ... }` 之间切换，亲自用 `curl` 对比同一本 68 元的书总价从 `7800` 变成 `6800`！

接下来还可以去 [进阶加练](../ROADMAP.md) 挑一道跨章综合题继续打磨，或者运行 `blood guide ui`、`blood guide ffi`、`blood guide perf` 探索 Blood 的原生界面、C 互操作与性能剖析世界。
