# 18 · 共享状态与互斥

[目录](../README.md#章节目录) · [上一章](../17-channel/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../19-timeout/)

[第 17 章](../17-channel/)用有界通道把数据一份份往下游传递，任何两段流水线都不碰同一块可变内存。但现实业务里总绕不开同一份共享账本——比如**一个只有 100 元余额的账户，两个并发任务同时发起各 80 元的转账**。如果不加保护，两边都可能先看到余额 100 元、各自扣掉 80 元，账本直接透支，甚至连流水记录都写乱。

在 Blood 里，如果直接试图在 `fork` 里修改外层普通结构体，编译器会在运行前就直接把你拦下来。这一章我们会用两种截然不同却同样安全的主流并发架构解决同一道账本并发题，再放到同一张表里正面比较：

1. **加锁共享内存**：`std.sync.Shared<std.sync.Mutex<Account>>`（类似 Rust 的 `Arc<Mutex<T>>` / Java 的 `synchronized`）。
2. **独占账本 Actor**：零锁！让唯一一个任务独占 `Account`，外部全部通过[第 17 章](../17-channel/)学过的 `Channel` 发请求、用一次性回执 `Sink<bool>` 等结果。

## 先看成品效果

默认 `demo` 模式会用两种架构分别跑一遍“100 元账户同时转出两笔 80 元”：

```text
mutex succeeded=1 rejected=1 balance=20 entries=1
actor succeeded=1 rejected=1 balance=20 entries=1
```

无论哪一边，都严格保证**恰好 1 笔成功、1 笔被拒、余额剩下 20 元、流水记下 1 条**。

`compare` 模式还会再加测一组“10 个并发任务同时各转出 20 元”（结果必须是 5 笔成功、5 笔被拒、余额归零、流水 5 条）。想先体验成品，可以在 `solution/` 里运行：

```sh
cd 18-mutex/solution
blood run
blood run -- compare
```

体验完记得回到 `18-mutex/`，我们从 `starter/` 起步，分 3 步把互斥锁版和通道独占版账本亲手写出来。

---

## 准备工作：认识目录结构并确认起点

打开 [18-mutex/](.) 目录，看看这一章的完整布局：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson18`、入口 `lesson18.main` 和工具链版本 `0.0.23`（无外部依赖，离线可运行）。
- [starter/ledger.blood](starter/ledger.blood)：核心账本模块，**已经为你保留好了 `Account`、`InsufficientFunds`、`LedgerReport` 以及单次扣款逻辑 `withdraw`**，留出了 Step 1（`run_mutex`）和 Step 2（`run_actor`）的 `TODO`。
- [starter/main.blood](starter/main.blood)：主程序入口，**已经保留好了 `main()` 模式分发器（带 `provide { std.tasks.PoolTasks }`）**，留出了 Step 3 的 `demo` 与 `compare`。
- [starter/mutex_tests.blood](starter/mutex_tests.blood)：独立测试文件，包含 6 条分步单元测试（涵盖双人抢 80 元、十人抢 20 元、失败扣款自动解锁、空请求列表）。
- [lab.sh](lab.sh) 与 [labs/](labs/)：两个编译错误实验——演示忘记释放线性 `Shared<Mutex<T>>`，以及试图在 `fork` 里直接改普通 `Account` 时编译器当场拦下的 `worker_violation`。
- [compare/](compare/)：[Ledger.java](compare/Ledger.java)、[ledger.go](compare/ledger.go)、[ledger.rs](compare/ledger.rs) 与四语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 18-mutex/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 6 条分步测试：

- `@tag("step1")`：`the mutex allows only one withdrawal of 80 from 100`、`the mutex allows five of ten withdrawals of 20`、`a failed withdrawal unlocks the mutex for the next caller`
- `@tag("step2")`：`the actor allows only one withdrawal of 80 from 100`、`the actor allows five of ten withdrawals of 20`、`the actor returns the untouched account when no clients send requests`

> **动手前先跑一次 `blood test --tag step1` 看到 3 条全红是正常的，补全代码全绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `ledger.blood` 实现 `run_mutex`——用 `Shared<Mutex<Account>>` 守住临界区

先看清 `Shared<Mutex<T>>` 在 Blood 里的四个固定动作：

```text
1. 装箱：let account = Shared.new_mutex(Account { ... })
2. 分发：在每个 fork 内调用 let shared = Shared.share(account)
3. 加锁：Shared.with_mutex(shared) { mut acc => ... }  （退出或 fail 都会自动解锁）
4. 回收：每个 fork 内 Shared.release_mutex(move shared)
         最后全部 join 完，用 Shared.try_unwrap_mutex(move account) 拆箱取回最终账本
```

### 改哪里

打开 [starter/ledger.blood](starter/ledger.blood)，找到带 `// TODO(Step 1)` 注释的 `run_mutex` 函数（可以在它上方添加一个统计成功/失败次数的辅助函数 `count_results`，Step 2 也会复用它）。

### 写什么

```rust
priv fn count_results(move tasks: Vec<std.tasks.Task<bool, std.tasks.NoError>>) -> (u64, u64)
    needs { std.tasks.Tasks } {
    let succeeded: u64 = 0
    let rejected: u64 = 0
    for task in move tasks {
        if std.tasks.Task.join_ok(move task) { succeeded += 1 }
        else { rejected += 1 }
    }
    (succeeded, rejected)
}

priv fn run_mutex(initial: u64, amounts: Vec<u64>) -> LedgerReport needs { std.tasks.Tasks } {
    let account = std.sync.Shared.new_mutex(Account { balance: initial, log: [] })
    let (succeeded, rejected) = scope {
        let tasks: Vec<std.tasks.Task<bool, std.tasks.NoError>> = []
        for amount in amounts {
            let task = fork {
                let shared = std.sync.Shared.share(account)
                // A failed withdrawal leaves the lock before we inspect the result.
                let result = try {
                    std.sync.Shared.with_mutex(shared) { mut acc => withdraw(mut acc, amount)? }
                }
                std.sync.Shared.release_mutex(move shared)
                result.is_ok()
            }
            tasks.push(move task)
        }
        count_results(move tasks)
    }
    let acc = match std.sync.Shared.try_unwrap_mutex(move account) {
        .Ok(acc) => acc,
        .Err(shared) => {
            std.sync.Shared.release_mutex(move shared)
            assert false
        },
    }
    LedgerReport { succeeded, rejected, balance: acc.balance, entries: acc.log.len() }
}
```

### 为什么这样写

1. **为什么把“查余额 → 扣款 → 记流水”整个放进 `with_mutex`？**
   只有在持锁期间把检查（`acc.balance < amount`）和修改（`acc.balance -= amount` + `acc.log.push(amount)`）合成同一个不可打断的临界区，才不会出现“两个任务同时看见余额 100，然后一起扣成负数”的竞态。
2. **扣款失败不会导致死锁或锁中毒**：
   当余额不足、`withdraw` 抛出 `InsufficientFunds` 时，`Shared.with_mutex` 会立刻自动释放锁并把错误透传出来；外层用 `try { ... }` 块接住转成 `Result`，后续任务照常拿锁扣款！（注意 Blood 0.0.23 里需要写成 `try { Shared.with_mutex(...) { ... } }` 块形式。）
3. **为什么 `try_unwrap_mutex` 还要处理 `.Err(shared)` 分支？**
   因为 `Shared<Mutex<T>>` 是线性值！就算我们确定所有子任务都已经释放了各自的份额、拆箱一定成功，编译器仍要求在 `.Err(shared)` 分支里把退回来的线性 `shared` 妥善消费掉（`Shared.release_mutex(move shared)`），绝不留半点泄漏隐患。

### 怎么验证

在 `18-mutex/starter` 目录下运行第 1 步的 3 条测试：

```sh
blood test --tag step1
```

预期 3 条测试全部通过——其中第 3 条测试还在 `Tasks.Deterministic` 下验证了“先扣 150 失败后，下一笔扣 40 照常拿锁成功，余额剩 60”。

---

## Step 2：在 `ledger.blood` 实现 `run_actor`——零互斥锁的 Channel 独占账本

现在换一种完全不同的思路：与其让所有任务拿着锁轮流冲进同一块内存，不如**把 `Account` 彻底交给唯一一个“记账员”任务独占**，外面谁也不碰账本，只往 `requests: Channel<TransferReq>` 里递单子！

```text
客户任务 A ──┐                                  ┌── 收到 req { amount, reply }
             ├──► requests: Channel<TransferReq> ──► 记账员任务（独占 Account，无锁）
客户任务 B ──┘                                  └── 往 req.reply 发回 true / false
```

这正是 Go 社区常说的名言——*“不要通过共享内存来通信，而要通过通信来共享内存”*——在 Blood 里的原汁原味实现！

### 改哪里

打开 [starter/ledger.blood](starter/ledger.blood)，在 `// TODO(Step 2)` 处补充 `TransferReq`、`release_request`、`serve`、`request` 和 `run_actor`。

### 写什么

```rust
priv struct TransferReq { amount: u64, reply: std.sync.Sink<bool> }

priv fn release_request(move req: TransferReq) {
    std.sync.Sink.release(move req.reply)
}

priv fn serve(requests: std.sync.Channel<TransferReq>, initial: u64) -> Account {
    let acc = Account { balance: initial, log: [] }
    loop {
        let req = requests.recv() catch { std.sync.ChannelClosed {} => break }
        let result = try withdraw(mut acc, req.amount)
        let sent = req.reply.send(result.is_ok())
        release_request(move req)
        assert sent.is_ok()
    }
    acc
}

priv fn request(move tx: std.sync.Sink<TransferReq>, amount: u64) -> bool {
    let reply = std.sync.Channel.new<bool>(1)
    let req = TransferReq { amount, reply: reply.sink() }
    match tx.send(move req) {
        .Ok(()) => (),
        .Err(.Full { item }) => release_request(move item),
        .Err(.Closed { item }) => release_request(move item),
    }
    std.sync.Sink.release(move tx)
    let result = try reply.recv()
    std.sync.Channel.release(move reply)
    match result {
        .Ok(ok) => ok,
        .Err(_) => assert false,
    }
}

priv fn run_actor(initial: u64, amounts: Vec<u64>) -> LedgerReport needs { std.tasks.Tasks } {
    let requests = std.sync.Channel.new<TransferReq>(1)
    let report = scope {
        let owner = fork { serve(requests, initial) }
        let req_tx = requests.sink()
        let (succeeded, rejected) = scope {
            let tasks: Vec<std.tasks.Task<bool, std.tasks.NoError>> = []
            for amount in amounts {
                let task = fork {
                    let tx = std.sync.Sink.share(req_tx)
                    request(move tx, amount)
                }
                tasks.push(move task)
            }
            count_results(move tasks)
        }
        // Closing the last sink lets the owner return even when there were no clients.
        std.sync.Sink.release(move req_tx)
        let acc = std.tasks.Task.join_ok(move owner)
        LedgerReport { succeeded, rejected, balance: acc.balance, entries: acc.log.len() }
    }
    std.sync.Channel.close_drain(move requests) { move req => release_request(move req) }
    report
}
```

### 为什么这样写

1. **在通道里传递“回执通道”**：每个客户任务自己开一条容量为 1 的临时通道 `reply`，把它的发送端 `reply.sink()` 装进 `TransferReq` 发给记账员；记账员改完独占账本后往 `req.reply` 塞回 `true`/`false` 再释放 `req.reply`，客户任务立刻收到结果并释放自己的 `reply`。全程一把锁都没有！
2. **含线性字段的通道用 `close_drain` 释放**：因为 `TransferReq` 里装了一个线性类型 `Sink<bool>`，普通的 `Channel.release` 没法直接丢弃可能还留在队列里的线性元素，所以 Blood 要求改用 `Channel.close_drain(move requests) { move req => release_request(move req) }`——就算异常退出时队列里还有未处理请求，里面的回执 `Sink` 也会被逐一妥善释放。
3. **空列表 `amounts = []` 也能优雅退出**：外层 `req_tx` 在嵌套 `scope` 结束后才 `Sink.release(move req_tx)`，哪怕一个客户任务都没起，记账员也会立刻收到 `ChannelClosed` 并把完好无损的初始账本交回来。

### 怎么验证

运行第 2 步的 3 条测试：

```sh
blood test --tag step2
```

预期 3 条测试全部变绿。

---

## Step 3：在 `main.blood` 实现 `demo` 和 `compare`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `demo` 和 `compare` 函数（底部的 `main()` 已写好）。

### 写什么

```rust
priv fn show_report(label: str, report: LedgerReport) needs { std.sys.Stdio } fails { std.sys.IoError } {
    std.sys.Stdio.write_out("$label succeeded=${report.succeeded} rejected=${report.rejected} balance=${report.balance} entries=${report.entries}\n")?
}

priv fn demo() needs { std.tasks.Tasks, std.sys.Stdio } fails { std.sys.IoError } {
    show_report("mutex", run_mutex(100, [80, 80]))?
    show_report("actor", run_actor(100, [80, 80]))?
}

priv fn check_report(label: str, report: LedgerReport, clients: u64, amount: u64)
    needs { std.sys.Stdio } fails { std.sys.IoError } {
    assert report.succeeded + report.rejected == clients
    assert report.entries == report.succeeded
    assert report.balance + report.entries * amount == 100
    assert report.rejected == 0 || report.balance < amount
    show_report(label, report)?
}

priv fn compare() needs { std.tasks.Tasks, std.sys.Stdio } fails { std.sys.IoError } {
    let two: Vec<u64> = [80, 80]
    let ten = Vec.filled<u64>(10, 20)
    check_report("mutex_two", run_mutex(100, two), two.len(), 80)?
    check_report("actor_two", run_actor(100, two), two.len(), 80)?
    check_report("mutex_ten", run_mutex(100, ten), ten.len(), 20)?
    check_report("actor_ten", run_actor(100, ten), ten.len(), 20)?
}
```

### 怎么验证

在 `18-mutex/starter` 目录下检查并运行两种模式：

```sh
blood check
blood run
blood run -- compare
```

预期 `blood run -- compare` 输出：

```text
mutex_two succeeded=1 rejected=1 balance=20 entries=1
actor_two succeeded=1 rejected=1 balance=20 entries=1
mutex_ten succeeded=5 rejected=5 balance=0 entries=5
actor_ten succeeded=5 rejected=5 balance=0 entries=5
```

---

## 动手实验：用 `./lab.sh` 亲眼看编译器拦下数据竞争与句柄泄漏

回到 `18-mutex/` 章根目录，运行 [lab.sh](lab.sh)：

```sh
cd ..
./lab.sh release
./lab.sh shared_mut
# 或一次跑完两个：
./lab.sh
```

1. **实验一 `release`（[labs/release.bad](labs/release.bad) → [labs/release.fixed](labs/release.fixed)）**：
   创建 `let s = Shared.new_mutex(100u64)` 却忘了 `Shared.release_mutex(move s)`（或 `try_unwrap_mutex`），编译器直接拒绝：
   ```text
   [access] rejected linear_not_consumed: linear value `s` must be consumed before scope exit
   ```
2. **实验二 `shared_mut`（[labs/shared_mut.bad](labs/shared_mut.bad) → [labs/shared_mut.fixed](labs/shared_mut.fixed)）**：
   直接把普通 `Account` 放进 `fork { acc.balance -= 80 }` 里改写，还没等你跑出数据竞争，编译器当场拦截：
   ```text
   [access] rejected worker_violation: parallel callbacks can only read captures: pass the data workers need and keep pinned state on the caller. Generic captures and direct fork views must be Shareable; values moved across threads must be Portable
   ```
   这一条诊断把 Blood 的并发安全底线交代得清清楚楚：**子任务回调只能只读借用外层变量；想跨任务共享修改，必须显式走 `Shared<Mutex<T>>`、`Atomic<T>` 或 `Channel`！**

---

## 什么时候选 `Shared<Mutex<T>>`，什么时候选 Channel 独占账本？

两套方案在这道题里给出了完全一致的正确结果，但工程权衡各有千秋：

| 维度 | `Shared<Mutex<T>>`（互斥锁） | Channel 独占 Actor（消息通信） |
|---|---|---|
| 代码量与直觉 | 短小直接，适合简单内存状态与同步事务 | 需要定义请求结构体和回执通道，结构更清晰 |
| 适用场景 | 临界区极短的内存缓存、连接句柄、计数器、SQLite 连接保护 | 状态机复杂、需要排队限流/批处理/异步驱动多个下游 |
| 风险点 | 千万别在持锁闭包里做慢网络 I/O，也别嵌套拿两把锁防死锁 | 队列满时发送方会阻塞，需留意通道容量与关闭顺序 |

一条很实用的经验法则：**能把数据拆成互不重叠的块就不共享（第 14–15 章）；必须共享且临界区很短就用 `Shared<Mutex<T>>`；一旦状态变更伴随着复杂调度或天然是流式请求，就换成 Channel 独占 Actor。**

---

## 最终验收

回到 `18-mutex/starter/` 目录，跑完所有门禁检查：

```sh
cd starter
blood test
blood check
blood lint main.blood
blood lint ledger.blood
blood lint mutex_tests.blood
blood build
```

6 条测试、lint 与构建全绿后，回到 `18-mutex/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java、Go 与 Rust 对照

在 `18-mutex/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 17+、Go 与 Rust 2021+），四门语言同时跑通互斥锁和 Actor 两种方案并逐行核对输出：

```sh
# 用参考答案 solution/ 对照
./compare/run.sh

# 用你自己写好的 starter/ 对照
./compare/run.sh starter
```

- **Java · `synchronized` vs `BlockingQueue`**：
  [compare/Ledger.java](compare/Ledger.java) 的 `synchronized (account)` 锁对象和受保护的数据其实是分离的——要是另一处代码忘了写 `synchronized` 直接改 `account.balance`，Java 编译器完全不会报错！
- **Go · `sync.Mutex` vs goroutine + `chan`**：
  [compare/ledger.go](compare/ledger.go) 同样把 `mu sync.Mutex` 和 `account` 分开声明，靠代码审查或 `go test -race` 运行时检测守住纪律；Actor 版用 `chan TransferReq` 则非常简洁自然。
- **Rust · `Arc<Mutex<Account>>` vs `mpsc` Actor**：
  [compare/ledger.rs](compare/ledger.rs) 和 Blood 一样**把数据关进锁的类型里**——不先加锁根本拿不到 `&mut Account`。区别在于 Rust 用 `MutexGuard` RAII 令牌（可能因为 panic 触发锁中毒 `.unwrap()`），而 Blood 用 `with_mutex { mut acc => ... }` 回调闭包自动限定持锁范围，绝不可能把锁句柄一不小心带出临界区或长期攥着不放。

| 对比维度 | Java（`synchronized`） | Go（`sync.Mutex`） | Rust（`Arc<Mutex<T>>`） | Blood 0.0.23（`Shared<Mutex<T>>`） |
|---|---|---|---|---|
| 锁和数据的绑定关系 | 松散约定，易漏加锁 | 松散约定，靠 `-race` 兜底 | 类型系统强绑定 | 类型系统强绑定 |
| 怎么保证解锁？ | `synchronized` 块自动解 | `defer mu.Unlock()` | `MutexGuard` 离开作用域 drop | `with_mutex { ... }` 闭包退出/失败自动解 |
| 无锁直改共享变量 | 能编过（运行时竞态） | 能编过（运行时竞态） | 编译报错 | 编译报错（`worker_violation`） |

---

## 课后挑战

做完主流程后，可以在 `starter/` 里尝试下面三个练习：

1. **给 `Account` 加上存款操作**：给 `TransferReq` 改成枚举（`Deposit(u64)` / `Withdraw(u64)`），让 Actor 同时支持并发存钱和取钱，在 `mutex_tests.blood` 写一条测试验证最终余额守恒。
2. **用 `try_with_mutex` 实现“抢不到锁就立刻放弃”**：查一下 `blood show std.sync.Shared.try_with_mutex`，想想什么业务场景（如定时巡检、防重复刷新缓存）宁愿直接跳过也不想排队等锁？
3. **想想“锁里千万别发 HTTP 请求”**：假设每次扣款后都要通知一个耗时 200 ms 的外部短信服务——如果你把短信调用塞进 `with_mutex` 闭包里，10 个并发用户下单会花多久？如果改到解锁之后再发通知呢？（[第 20 章](../20-bookstore/)终极实战里我们会亲手落地这条最佳实践！）

如果想翻看本机 `Mutex` 与 `Shared` 的全部方法，可以在 `starter/` 目录运行：

```sh
blood show std.sync.Mutex
blood show std.sync.Shared
```

---

现在我们守住了并发共享数据的一致性。可如果并发请求里某个下游突然**卡死不回包**，我们怎么在截止时间一到就果断取消、同时把临时文件和后台任务打扫干净？[第 19 章](../19-timeout/)就来攻克**超时、取消与竞争**。
