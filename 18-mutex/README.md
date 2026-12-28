# 18 · 共享状态与互斥

[目录](../README.md#章节目录) · [上一章](../17-channel/) · [动手练习](#动手练习) · [下一章](../19-timeout/)

一个账户里有 100 元，同时收到两笔各 80 元的扣款请求。无论哪一笔先处理，最后都应该有一笔成功，一笔因余额不足被拒绝。账户还剩 20 元，明细里只有一条 80 元的支出。

上一章用原子计数器统计页数。扣款还要登记明细，即使余额能用一次原子操作更新，其他任务仍可能看到钱已经扣了，明细却还没写。我们先把一笔扣款涉及的修改放进 `withdraw`，再考虑怎样让两个任务安全地调用它。

```rust
priv struct Account { balance: u64, log: Vec<u64> }

@derive(Copy)
priv struct InsufficientFunds { requested: u64, available: u64 }

@derive(Copy)
priv struct LedgerReport { succeeded: u64, rejected: u64, balance: u64, entries: u64 }

priv fn withdraw(mut acc: Account, amount: u64) fails { InsufficientFunds } {
    if acc.balance < amount {
        fail InsufficientFunds { requested: amount, available: acc.balance }
    }
    acc.balance -= amount
    acc.log.push(amount)
}
```

`withdraw` 要求以 `mut` 借入账户。在这次借用期间，它可以检查余额、扣款并登记明细。余额不足时，`fail` 把请求金额和可用余额一起交给调用方，两个字段都还没改。

如果两个任务分别读取余额，看到的都可能是 100 元。此后哪怕给每一次写入单独加锁，第二个任务的判断也已经过时。我们需要把从检查到记账的整段操作放在同一个临界区里。

## 让两个任务轮流借用同一个账户

Java 里可以让两个任务共享一个 `Account`，用同一把锁保护整个方法调用。

```java
synchronized (account) {
    return account.withdraw(amount);
}
```

Blood 对跨任务修改还有一层限制。试图在两个 `fork` 里直接把外面的局部变量 `acc` 作为 `mut acc` 传给 `withdraw`，编译器会拒绝。要让多个任务共同操作账户，可以把账户交给互斥锁管理。

```rust
let account = std.sync.Shared.new_mutex(Account { balance: initial, log: [] })
```

这里得到的类型是 `Shared<Mutex<Account>>`。外面的 `Shared` 允许不同任务各持有一份指向同一对象的句柄。里面的 `Mutex` 负责安排独占访问。多一个句柄不会多出一份余额。

以 `run_mutex(100, [80, 80])` 为例。`initial` 是初始余额 100，`amounts` 里每个金额对应一个扣款任务。下面是循环里处理一笔 `amount` 的代码，任务只要返回这笔扣款是否成功。

```rust
let task = fork {
    let shared = std.sync.Shared.share(account)
    // A failed withdrawal leaves the lock before we inspect the result.
    let result = try {
        std.sync.Shared.with_mutex(shared) { mut acc => withdraw(mut acc, amount)? }
    }
    std.sync.Shared.release_mutex(move shared)
    result.is_ok()
}
```

`share(account)` 为当前任务取得一个句柄。`with_mutex` 拿到锁后才调用闭包，把锁内的账户作为 `mut acc` 借给它。某个任务先扣掉 80 元，另一个任务进入闭包时读到的余额就是 20 元。

以前用 `try` 接住一次调用的错误，这里 `try { ... }` 把整个代码块的执行结果收进 `Result`。第二次扣款遇到余额不足，`?` 让错误离开闭包，`with_mutex` 会先解锁，外面的 `try` 再把失败保存为 `Result`。于是两条路径都会执行 `release_mutex(move shared)`，最后才把结果简化成布尔值。

**离开闭包时锁就已经释放了。** `release_mutex` 释放的是当前任务持有的共享句柄。解锁之后，其他任务可以立刻扣款，无须等前一个任务把句柄用完。

### 什么时候可以把账户取回来？

调用方收齐各个任务的结果，分别统计成功和拒绝的笔数。扣款失败已经在任务里转成了 `false`，所以任务本身不会向外传播错误，可以用 `join_ok` 取回布尔值。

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
```

把两笔扣款放回 `run_mutex`，就能看到共享句柄的完整生命周期。`scope` 最后一个表达式是 `count_results(move tasks)`，它返回的两个数分别绑定给 `succeeded` 和 `rejected`。此时所有子任务都已退出，各自的句柄也已经释放，主任务应该可以拿回整个账户。

```rust
priv fn run_mutex(initial: u64, amounts: Vec<u64>) -> LedgerReport needs { std.tasks.Tasks } {
    let account = std.sync.Shared.new_mutex(Account { balance: initial, log: [] })
    let (succeeded, rejected) = scope {
        let tasks: Vec<std.tasks.Task<bool, std.tasks.NoError>> = []
        for amount in amounts {
            let task = fork {
                let shared = std.sync.Shared.share(account)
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

`try_unwrap_mutex` 会消耗传入的句柄。如果还有别的持有者，它无法交出账户，就在 `.Err` 里把句柄退回来。这里把这种情况当作程序错误，先释放退回来的句柄，再用断言指出原来的假设有误。正常取回账户后，`LedgerReport` 把两笔请求的处理结果和账户的最终状态放在一起。开头的例子应当是成功 1 笔、拒绝 1 笔、余额 20 元、明细 1 条。

## 把请求交给唯一持有账户的任务

上一章的两个下载任务都能产生页面，真正写文件的只有一个任务。扣款也能照此安排。让一个任务从始至终持有账户，其他任务只把请求发给它。这样，`withdraw` 依然拿到独占的 `mut acc`，账户本身却无须在任务之间共享。这种按消息逐个处理请求的写法常称为 Actor 模式。

和单向传递页面相比，这里多了一个问题。两笔扣款，一笔成功一笔失败，怎样才能让结果回到各自的调用方？

让每个请求带上自己的回复地址。这个地址就是容量为 1 的回复通道的发送端。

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
```

`serve` 每次只从 `requests` 取出一笔请求。扣款成功就向该请求的 `reply` 发送 `true`，失败就发送 `false`。客户端收到的是自己这笔的结果，完全不需要知道自己的请求排在第几位。

发送回复并不会消耗发送端。`release_request` 接管整个请求，再释放其中的 `reply`。这一点在客户端也很有用。

```rust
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
```

`request` 先为自己创建 `reply`，保留接收用的通道，把发送端随请求交出去。即使账户任务处理得非常快，回复也能在通道里等候。发送请求失败时，`item` 里仍有一份待释放的回复发送端，所以失败分支也要调用 `release_request`。本例要求服务一直工作到所有客户端退出，没收到答复就触发断言。

### 没有扣款请求，服务什么时候退出？

如果服务在等待下一条消息，调用方在等服务返回账户，双方就会一直等下去。用上一章的约定，最后一个请求发送端释放时，服务就知道不会再有消息。

```rust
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

内层 `scope` 等每位客户端收到答复。外层还保留着 `req_tx`，要先释放它，才能等待 `owner` 结束。传入空列表时，没有任何客户端会调用 `send`，也没有任何客户端会释放一份发送端。单靠外层这一对 `sink()` 和 `release` 就能让服务原样交回账户。

最后的 `close_drain` 消耗请求通道，并为可能剩下的每个请求提供释放办法。请求里含有必须显式释放的 `Sink`，整条消息不能被直接丢弃。

## 这笔账用哪一种写法？

```text
mutex succeeded=1 rejected=1 balance=20 entries=1
actor succeeded=1 rejected=1 balance=20 entries=1
```

对于这里只涉及余额和明细的操作，我会选第一种。临界区短，直接调用就能知道扣款结果，也不用为每一笔请求单独准备回复通道。

如果账户已经由一个长期运行的任务维护，调用方需要把扣款和其他指令放到同一队列里处理，第二种组织方式更自然。它省去了业务代码中对账户加锁的步骤，代价是多了一次请求和回复，还要规定服务什么时候停止接收消息。两种方式都让同一账户的扣款依次生效，都没有承诺哪位客户先成功。

## 动手练习

从仓库根目录进入[练习包](starter/)。[ledger.blood](starter/ledger.blood) 已经给出 `withdraw` 和报表结构。两种实现都要调用同一个 `withdraw`。

```sh
cd 18-mutex/starter
blood check
blood test --list
blood test --tag step1
```

起点共 6 条测试，第一组 3 条都失败。先补 `TODO(Step 1)` 的 `run_mutex`，为每个金额创建任务，把句柄放进向量。可以把计数提取成两种实现共用的 `count_results`。再在 `TODO(Step 2)` 补上请求类型、客户端、账户任务和 `run_actor`。

| 输入 | 成功 | 拒绝 | 余额 | 明细条数 |
|---|---:|---:|---:|---:|
| 两次扣 80 元 | 1 | 1 | 20 | 1 |
| 十次扣 20 元 | 5 | 5 | 0 | 5 |
| 先扣 150 元，再扣 40 元 | 1 | 1 | 60 | 1 |
| 没有请求 | 0 | 0 | 100 | 0 |

前两行两组都测。第三行用确定性调度验证失败后锁仍然可用，第四行专门检查账户任务能否结束。

```sh
blood test --tag step1
blood test --tag step2
```

在 [main.blood](starter/main.blood) 的 `TODO(Step 3)` 中，`demo` 打印开头两笔扣款的报表，`compare` 再核对十笔扣款。等额扣款时，余额加上明细条数乘以每笔金额，应当始终等于 100。

```sh
blood run
blood run -- compare
blood test
blood check
for f in ledger.blood main.blood mutex_tests.blood; do blood lint "$f"; done
blood build
diff -u ledger.blood ../solution/ledger.blood
diff -u main.blood ../solution/main.blood
```

在章目录运行 [`./lab.sh shared_mut`](labs/shared_mut.bad)，查看直接修改外部账户时的 `worker_violation`。再运行 [`./lab.sh release`](labs/release.bad)，观察已经离开临界区却漏掉句柄释放时的 `linear_not_consumed`。[`./compare/run.sh starter`](compare/run.sh) 会对照 [Java](compare/Ledger.java)、[Go](compare/ledger.go) 和 [Rust](compare/ledger.rs) 的四份报表。

### 把第二笔改成 30 元

对 `run_mutex(100, [80, 30])` 和 `run_actor(100, [80, 30])` 分别写测试。两笔合起来超过余额，无论先后顺序如何，都应成功一次、拒绝一次，写入一条明细。余额可能是 20 元，也可能是 70 元。这时只用明细条数已经无法校验总额了。试着在报告里加上实际支出总额，让同一条断言能检查这两种情况。

[上一章 · Channel 与背压](../17-channel/) · [目录](../README.md#章节目录) · [下一章 · 超时、取消与竞争](../19-timeout/)
