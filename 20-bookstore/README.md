# 20 · 本地图书订购服务

[目录](../README.md#章节目录) · [上一章](../19-timeout/) · [动手练习](#动手练习) · [下一章](../21-verify/)

Alice 在网上书店买了一本《深入浅出 Blood》。书价 68 元，运费 10 元，合计 78 元。提交订单后，她在结账页面上看到了订单号。书店还会另发一条确认消息，方便她关掉页面后查找这笔订单。

本章实现的是结账页面调用的 HTTP 接口。它在同一个事务里扣减库存、保存订单，提交成功后才把订单号和买家姓名交给通知服务。发送确认消息的过程用一个函数模拟。

Alice 提交订单时，请求正文里只有书的编号和买家的名字。

```http
POST /orders HTTP/1.1
Host: 127.0.0.1:18768
Content-Type: application/json
Content-Length: 29

{"book_id":1,"buyer":"Alice"}
```

书店返回 `201 Created` 和一张订单回执。接口用分表示金额，`7800` 就是 Alice 应付的 78 元。

```json
{
  "order_id": 1,
  "book_id": 1,
  "title": "深入浅出 Blood",
  "buyer": "Alice",
  "total_cents": 7800,
  "notified": true
}
```

`order_id` 是书店保存订单时生成的编号。为了把通知结果也写进回执，书店会等通知服务一小段时间。这里的 `notified` 为 `true`，表示发送操作按时完成。即使等到超时，页面仍能显示订单号，只是 `notified` 会变成 `false`。

保存订单失败，已经扣掉的库存得还回去。如果订单已保存，只是确认消息没能按时发出，订单依然有效，库存也就不能再加回去。

## 书价和库存由书店决定

客户端没有提交金额。书店按 `book_id` 从自己的目录里查书价和库存，再按当时的配送规则计算运费。初始目录中有三种书。

| 编号 | 书名 | 单价 | 库存 |
|---|---|---:|---:|
| 1 | 深入浅出 Blood | 68 元 | 1 |
| 2 | 并发编程实战 | 89 元 | 5 |
| 3 | SQLite 权威指南 | 59 元 | 2 |

程序启动时，可以从一份 JSON 数组导入这些书。第一条记录如下。

```json
{"id":1,"title":"深入浅出 Blood","price_cents":6800,"stock":1}
```

和[第 03 章的配置](../03-config/)一样，给结构体加上 `@derive(std.Json)` 就能按字段名解码。这里的 `Book` 比第 06 章多了价格和库存两个字段。

```rust
@derive(std.Json)
pub struct Book { id: u64, title: str, price_cents: u64, stock: u64 }
```

解码成功的记录还要写入 SQLite 的 `books` 表。`Book` 里三个数字都是 `u64`，SQLite 的整数却是有符号的 64 位数。要是第二本书的价格超出了这个范围，第一本书该不该留下？

我们希望这批记录要么全部写入，要么一条也不改。为此，`import_catalog` 先解码全部记录，再把所有写入放在同一个事务里。这里直接使用 SQLite 驱动 `bsqlite` 提供的连接 `db`。

```rust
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
```

`integer` 先检查数值范围，再用 `.Int` 把合法整数包装成可以绑定到 SQL 占位符的 `bsqlite.OwnedVal`。书名则用 `.text` 包装。参数的顺序和[第 07 章](../07-sqlite/)一样，要与 SQL 中的问号一一对应。

`db.transaction` 把本次事务使用的连接作为 `mut tx` 传给闭包。闭包正常返回就提交，沿失败路径退出就回滚。第一处 `catch` 把解码错误包装为 `.BadJson`，第二处把事务错误包装为 `.Db`。它们都属于书店对外报告的 `StoreError`。

```rust
pub enum StoreError {
    NotFound,
    OutOfStock,
    Db(bsqlite.Error),
    BadJson(std.json.Bad),
    Io(std.sys.IoError),
}
```

`.Io` 保留读目录文件时的错误。没有这本书和有书却没库存也得分开，前者是 `.NotFound`，后者是 `.OutOfStock`。

损坏的 JSON 在事务开始前就会被拒绝。若第一本书已经更新，第二本书的价格却超过了 `i64` 的上限，`integer` 报告的错误就会让事务回滚，撤销对第一本书的修改。

表 `books` 用 `id` 作主键。`INSERT OR REPLACE` 遇到已有编号会替换整条记录，包括库存。所以程序只在空书表上自动导入初始目录。否则每重启一次，Alice 买走的书就又回到架上了。

### 从一行 SQL 结果读出书价

下单只需要查一本书。先检查编号能否表示为 SQLite 整数。若编号超过 `i64` 上限，这个库里不可能有对应的书。

```rust
pub fn get_book(mut db: bsqlite.Database, id: u64) -> Book needs { std.sys.Fs } fails { StoreError } {
    if id > std.i64.MAX.to_u64() { fail .NotFound }
    let rows = db.query_params("SELECT id, title, price_cents, stock FROM books WHERE id = ?",
        [.Int(id.to_i64())]) catch { err => fail .Db(err) }
    if rows.is_empty() { fail .NotFound }
    read_book(rows, 0) catch { err => fail .Db(err) }
}
```

`query_params` 绑定编号，返回一张结果表。没有行是 `.NotFound`，执行查询失败则是 `.Db`。本章自行解码，和第 07 章的按列名映射不同，`read_book` 要按 `SELECT` 里的顺序取值。

```rust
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
```

`rows.cell(row, col)` 可能找不到单元格，找到了也可能不是预期的类型。`let .Some(cell) = ... else` 和 `?? fail .Mismatch` 分别处理这两种情况。即使列里确实是整数，也要在转为 `u64` 之前拒绝负数。以后如果调整查询的列顺序，这里也要一起调整。

## 最后一本书只能记在一笔订单上

Alice 买走的是书店里最后一本《深入浅出 Blood》。如果 Bob 也刚好看到了「库存 1」，两位顾客都能发出下单请求。页面上的库存只能说明他们浏览时看到了什么，能不能成交还得看扣减库存的那一刻。

先看数据库里决定能否扣减的语句。

```sql
UPDATE books SET stock = stock - 1 WHERE id = ? AND stock > 0
```

把 `stock > 0` 放进 `UPDATE` 的条件，数据库只会在仍有库存时扣减。主键相同的行最多一条，所以影响一行表示成功，影响零行就不能继续创建订单。

扣完库存还没结束。假如写订单时出错，书店就会少一本书，却找不到对应的买家。两次写入必须放进同一个事务。

章首两段 JSON 在程序中分别对应 `OrderRequest` 和 `OrderReceipt`。每次请求只买一本书。书店在 `orders` 表里保存书号、买家和应付金额，由数据库分配订单号。回执还带上书名和本次通知的结果。

```rust
@derive(std.Json)
pub struct OrderRequest { book_id: u64, buyer: str }

@derive(std.Json)
pub struct OrderReceipt {
    order_id: u64,
    book_id: u64,
    title: str,
    buyer: str,
    total_cents: u64,
    notified: bool,
}
```

运费由书店算好后通过 `shipping_cents` 传给这个函数。以 Alice 的订单为例，这个参数的值是 1000 分。为了验证刚才担心的写入失败，函数还留了一个测试开关 `fail_after_deduct`。正常下单时它是 `false`。

```rust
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

沿着 Alice 的请求走一遍。`get_book` 查到库存 1，`UPDATE` 改成 0。书价 6800 分，加运费 1000 分。写入 `orders` 后，在同一连接上用 `last_insert_rowid()` 取得刚生成的订单号，构造回执。此时 `notified` 仍是 `false`，还没有调用通知服务。

计算应付金额前那条减法和导入时的范围检查有关。书价已经来自非负的 SQLite 整数，必然不超过 `std.i64.MAX`。先算还能加多少钱，再比较运费，就不用冒险先计算一个可能越界的总价。

### 客户端怎样区分缺货和数据库故障？

缺货和数据库写入失败都会让事务回滚。前一种情况，客户端可以告诉顾客这本书已经售完。后一种情况，书店连订单都没能保存，客户端没有理由把书标成售罄。

`get_book` 已经把查询错误翻译成了 `StoreError`，而 `tx.exec_params` 还会直接报告 `bsqlite.Error`。为了在事务外区分这两类错误，程序把已有的 `StoreError` 临时包进 `Rejected`。外面的 `catch` 拆出 `reason` 原样返回。这样缺货仍然是 `.OutOfStock`，只有尚未转换的数据库错误才需要包装成 `.Db`。

把 `fail_after_deduct` 设为 `true`，程序就会在扣完库存、插入订单之前报告一次 I/O 错误。用库存为 5 的《并发编程实战》做这个实验，事务内曾经有过 4 本，退出后再查仍是 5 本，订单表里也没有新记录。

## 事务提交之后再发通知

刚才那笔 10 元运费是怎么算出来的？这家书店满 80 元包邮，否则收 10 元。Alice 买的书定价 68 元，差 12 元才够包邮。这里沿用[第 09 章](../09-injection/)替换运费规则的办法，金额统一用分表示。

写订单之前，程序调用 `Shipping` 算运费。写入订单时就能拿到订单号，但要等事务成功提交，才能让 `Notifier` 把这个号码发给顾客。把它们分开，测试时就能只换通知的实现来模拟超时，原来的运费规则照常生效。

```rust
pub shareable service Shipping {
    fn fee_cents(price_cents: u64) -> u64
}

pub layer StandardShipping: Shipping {
    fn fee_cents(price_cents: u64) -> u64 {
        if price_cents >= 8000 { 0 } else { 1000 }
    }
}

pub layer FreeShipping: Shipping {
    fn fee_cents(_price_cents: u64) -> u64 { 0 }
}

pub shareable service Notifier {
    fn notify(order_id: u64, buyer: str) fails { std.tasks.Cancelled }
}
```

这里多了 `shareable`。两个顾客的下单任务会通过 `fork` 并发调用这些服务，声明为可共享后，子任务才能使用外层提供的实现。运费规则只读价格，通知服务接收已生成的订单号和买家姓名。

为了观察通知的快慢，示例使用两个模拟实现。`FastNotifier` 立即完成，`SlowNotifier(200)` 等待 200 毫秒。它们都不会向真实顾客发送消息。等待的上限由调用方给出。

```rust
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

[第 19 章](../19-timeout/)里，超时会让下载失败。这里超时的是通知操作，订单在那之前就已经提交。因此 `catch` 只把超时或取消转换成 `false`，让调用方能把通知结果写回回执。

把这两次调用放回 `place_order`。这里还有一个和[第 18 章](../18-mutex/)类似的问题。服务只打开了一个数据库连接，多个请求都要用它。如果等通知时还占着连接，下一位顾客连查书都得等。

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
```

参数类型里的 `view` 表示函数只借用共享句柄。`with_mutex` 让使用这份句柄的任务轮流访问同一个连接。这里两次查同一本书，各有用途。第一次把查到的书价交给 `Shipping` 计算运费。第二次在 `reserve_and_record` 的事务内读取库存和书价，用于扣减库存和写入订单。`reserve_and_record` 成功返回时事务已经提交，离开闭包时锁也释放了。

锁和事务解决的是两件不同的事。锁让两个任务不能同时使用这一个连接。事务保证即使第二次写入失败，第一次写入也会撤销。只有锁，没有事务，写订单失败时仍然可能丢失库存。

`notify_with_timeout` 写在闭包外。假设 Bob 买一本《SQLite 权威指南》，通知需要 200 毫秒，书店只愿意等 30 毫秒。等候通知期间，其他顾客照常使用数据库。最后 Bob 拿到的回执上 `notified` 为 `false`，库存从 2 减到了 1。

这个布尔值只记录本次调用的结果。示例没有持久化通知状态，也没有实现重试。把通知放在提交之后，还会留下一个需要单独处理的故障情形。若进程在提交后、调用通知前退出，数据库里有订单，却没有任何待发送记录。

## 两位顾客同时下单

现在让 Alice 和 Bob 在同一个新建的书店里争购 1 号书。

```rust
priv fn race_last_copy(db: std.sync.Shared<std.sync.Mutex<bsqlite.Database>>)
    -> Vec<Result<OrderReceipt, StoreError>> needs { Shipping, Notifier, std.tasks.Tasks, std.sys.Fs } {
    scope {
        let alice = fork { try place_order(db, OrderRequest { book_id: 1, buyer: "Alice" }, 250, false) }
        let bob = fork { try place_order(db, OrderRequest { book_id: 1, buyer: "Bob" }, 250, false) }
        [std.tasks.Task.join_ok(move alice), std.tasks.Task.join_ok(move bob)]
    }
}
```

两个任务分别把业务失败捕获成 `Result`，所以 `join_ok` 能拿回两份结果，包括缺货的那一份。向量依次放 Alice 和 Bob 的结果。等待 Alice 的任务时，Bob 的任务已经发出，完全可能由 Bob 先拿到锁。

如果 Alice 先成交，Bob 随后看到库存 0，得到 `.OutOfStock`。反过来也一样。于是测试不必指定赢家。核对一次成功、一次缺货、最终库存为 0，再查询 `orders` 确认只有一行，才能说明扣减和记账吻合。

锁是否真的在通知前释放，还能单独验证。把模拟通知换成一个尝试取得同一把锁的实现。

```rust
priv layer ProbeNotifier(db: std.sync.Shared<std.sync.Mutex<bsqlite.Database>>): Notifier {
    fn notify(order_id: u64, _buyer: str) {
        let ready = std.sync.Shared.try_with_mutex(db) { mut conn =>
            !conn.is_in_transaction() && conn.last_insert_rowid().to_u64() == order_id
        }
        assert ready == .Some(true)
    }
}
```

`try_with_mutex` 在拿不到锁时直接返回 `.None`。断言要求得到 `.Some(true)`，既要能取得锁，还要确认事务已结束，连接上最后插入的编号正是本次通知的订单号。这个测试单独运行一笔订单，检查的就是调用顺序。多个订单并发时，不能拿连接上最近一次插入的编号代替回执里的订单号。

## 把下单结果交给 HTTP 客户端

[第 06 章](../06-api/)已经用 `@derive(http.Api)` 声明过查询接口。这里增加一个 `POST`，把请求正文解码为 `OrderRequest`，成功时返回 201。

```rust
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

@derive(http.Api)
pub service BookstoreApi {
    @http.get(path: "/books")
    fn list() -> Vec<Book> fails { StoreError }

    @http.get(path: "/books/{id}")
    fn get(id: u64) -> Book fails { StoreError }

    @http.post(path: "/orders", status: 201)
    @http.body(req)
    fn create_order(req: OrderRequest) -> OrderReceipt fails { StoreError }
}
```

`impl http.Status for StoreError` 把业务结果翻译成客户端认识的状态码。不存在的编号返回 404，已售完的书返回 409，数据库和文件错误返回 500。`.BadJson` 映射到 422，这条映射针对业务层返回的错误。请求还没进入业务函数就被框架拒绝时，响应由框架决定。

顾客没收到确认消息，店员要按订单号查这次请求的结果。单写一句「通知失败」容易让人以为下单也失败了。我们让 API 在拿到回执后记录一条 `order_created` 事件，把订单号和通知结果分开放进两个字段。写事件用到 `std.Log`，所以 API 的实现多了一项依赖。

`LiveBookstore` 保存数据库句柄和通知的等待上限。它把两个读取操作交给查询函数，把创建订单交给 `place_order`。来自客户端的真实请求总是关闭模拟故障开关。

```rust
pub layer LiveBookstore(db: std.sync.Shared<std.sync.Mutex<bsqlite.Database>>,
    notify_timeout_ms: i64): BookstoreApi needs { Shipping, Notifier, std.tasks.Tasks, std.sys.Fs, std.Log } {
    fn list() -> Vec<Book> fails { StoreError } {
        std.sync.Shared.with_mutex(db) { mut conn => list_books(mut conn)? }
    }

    fn get(id: u64) -> Book fails { StoreError } {
        std.sync.Shared.with_mutex(db) { mut conn => get_book(mut conn, id)? }
    }

    fn create_order(req: OrderRequest) -> OrderReceipt fails { StoreError } {
        let receipt = place_order(db, req, notify_timeout_ms, false)?
        std.Log.info("order_created", [
            .Uint("order_id", receipt.order_id),
            .Bool("notified", receipt.notified),
        ])
        receipt
    }
}
```

回到 Alice 的订单。HTTP 入口选用 `StandardShipping` 和 `FastNotifier`，把等待上限设为 100 毫秒。普通配送收 10 元，模拟通知立即完成，所以回执里 `total_cents` 是 7800，`notified` 是 `true`。客户端看到 `201 Created` 就可以显示订单号和应付金额。即使换成慢通知，回执里的 `notified` 变成 `false`，也不该重新提交购买请求。

### 两次购买请求应该留下几条下单记录？

Alice 买走最后一本书后，再提交一次相同的请求。第二次调用 `place_order` 会失败，`?` 使函数在写日志前返回。两次请求只应留下一条 `order_created`。相反，Bob 的通知超时了，`place_order` 仍然交回一张有效回执。日志里也应该找到他的订单，`notified` 为 `false`。

测试时提供 `std.Log.Sim`，它让每个 `provide` 块拥有独立的内存记录。下面这段接在测试建好数据库、提供慢通知服务之后。`BookstoreApi.create_order` 直接调用同一层业务实现，省去了 HTTP 编解码。

```rust
provide { std.Log.Sim, LiveBookstore(db, 30) } {
    let receipt = BookstoreApi.create_order(OrderRequest { book_id: 3, buyer: "Bob" })?
    assert !receipt.notified
    assert BookstoreApi.get(3)?.stock == 1
    let events = std.sim.Log.events()
    assert events.len() == 1
    assert events[0].msg == "order_created"
    assert events[0].fields == [
        std.log.OwnedField.uint("order_id", receipt.order_id),
        std.log.OwnedField.bool("notified", false),
    ]
}
```

`std.Log.info` 写入事件，`std.sim.Log.events()` 取出快照。测试用回执里的真实订单号来核对第一项字段。只检查日志条数，容易漏掉把另一笔订单号写进来的错误。

示例的 `serve` 入口提供 `std.Log.Null`，会丢弃日志，终端只显示原来的服务地址。部署时应换成实际的日志输出实现。即使把日志写到文件，进程仍可能在订单提交后、写日志前退出。要判断顾客有没有下单，最终还得查订单表。

## 动手练习

从仓库根目录进入[练习包](starter/)。[模型](starter/models.blood)、[目录数据](starter/catalog.json)、[测试](starter/bookstore_tests.blood)和 [HTTP、SQLite 依赖](starter/package.blood)都已准备好。

```sh
cd 20-bookstore/starter
blood check
blood test --list
blood test --tag step1
```

起点可以通过静态检查，列出 9 条测试，第一组 3 条都失败。

### 先让三个部分分别通过测试

| 位置 | 实现与验收 | 命令 |
|---|---|---|
| [store.blood](starter/store.blood) 的 Step 1 | 建表、导入、按编号排序列出图书、查单本书、提交订单。验证导入中途失败和扣减后失败都能回滚 | `blood test --tag step1`，3 条 |
| [shipping.blood](starter/shipping.blood) 的 Step 2 | 核对 79.99 元和 80 元的运费，保留免邮实现，分别模拟立即完成和超时 | `blood test --tag step2`，2 条 |
| [service.blood](starter/service.blood) 的 Step 3 | 组织下单流程，实现状态映射和 API。核对回环响应、并发争购、锁外通知和下单日志 | `blood test --tag step3`，4 条 |

建表时，`books` 需要 `id INTEGER PRIMARY KEY`、`title TEXT`、`price_cents INTEGER` 和 `stock INTEGER`。`orders` 的主键用 `id INTEGER PRIMARY KEY AUTOINCREMENT`，另存 `book_id INTEGER`、`buyer TEXT` 和 `total_cents INTEGER`。非主键字段都要求 `NOT NULL`。服务可能多次启动，两条语句都用 `CREATE TABLE IF NOT EXISTS`。可以自行补上正文里的转换函数和 `Rejected` 类型。

### 让入口重现三种结果

在 [main.blood](starter/main.blood) 的 Step 4 补全 `demo` 和 `cmd_import`。这一步没有单独的测试标签。

`demo` 用 `bsqlite.Database.open_memory_rw()` 创建内存库，把连接放进 `Shared.new_mutex`。退出时用 `defer` 安排释放，最后一份句柄由 `release_mutex_with` 交给关闭连接的函数。下面是初始化部分。

```rust
let db = std.sync.Shared.new_mutex(bsqlite.Database.open_memory_rw()?)
defer std.sync.Shared.release_mutex_with(move db, { move conn => bsqlite.Database.close(move conn) })

let imported = std.sync.Shared.with_mutex(db) { mut conn =>
    init_schema(mut conn)?
    load_catalog(mut conn, "catalog.json")?
}
```

三种情形各用一本书。给 1 号书使用普通运费和快速通知，调用 `race_last_copy`。给 2 号书打开 `fail_after_deduct`。给 3 号书提供 `SlowNotifier(200)`，把等待上限设为 30 毫秒。每次都重新读取库存。

```sh
blood run
```

```text
imported=3 title=深入浅出 Blood
race succeeded=1 OutOfStock=1 total_cents=7800 stock=0
rollback book_id=2 stock=5
timeout book_id=3 notified=false stock=1
```

`cmd_import` 则用 `open_rw(db_path)` 打开文件数据库，建表、调用已有的 `load_catalog` 并打印导入条数。单独持有连接时用 `defer bsqlite.Database.close(move conn)` 关闭即可。

```sh
blood test
blood check
for f in models.blood store.blood shipping.blood service.blood main.blood bookstore_tests.blood; do blood lint "$f"; done
blood build
for f in store.blood shipping.blood service.blood main.blood; do diff -u "$f" "../solution/$f"; done
```

### 让两次运行共享一个数据库

用一个新目录存放本次练习的数据库，避免重置已售出的库存。导入命令应打印 `imported=3`。

```sh
db_dir=$(mktemp -d)
./lesson20 import catalog.json "$db_dir/bookstore.db"
./lesson20 serve "$db_dir/bookstore.db"
```

服务运行期间，先查一次目录，再让两位顾客先后提交订单。

```sh
curl -sS http://127.0.0.1:18768/books
curl -i http://127.0.0.1:18768/orders \
  -H 'Content-Type: application/json' -d '{"book_id":1,"buyer":"Alice"}'
curl -i http://127.0.0.1:18768/orders \
  -H 'Content-Type: application/json' -d '{"book_id":1,"buyer":"Bob"}'
```

第一笔应返回 201 和章首的回执，第二笔应返回 409。停止服务，在同一个终端里只重跑 `serve` 那一行，再查 `/books/1`，库存仍应为 0。重新执行 `import` 会把目录里的初始库存写回去。

### 两个后续改动

给 `BookstoreApi` 增加 `GET /orders`，按订单号排序返回结果。用回环测试检查两个人先后购买最后一本书后，列表里恰好只有一笔订单。列表很长时，怎样算出最后一页的页码？这正是[下一章](../21-verify/)要检验的函数。

若还想解决提交后进程退出导致的通知遗漏，可以把待发通知和订单写入同一事务。后台任务读取待发记录，发送成功后再标记完成。考虑另一种中断，通知已经发出，标记却还没写入。如何让接收方用订单号识别重复通知？

[上一章 · 超时、取消与竞争](../19-timeout/) · [目录](../README.md#章节目录) · [下一章 · 属性测试与模型检查](../21-verify/)
