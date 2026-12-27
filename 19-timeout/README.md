# 19 · 超时、取消与竞争

[目录](../README.md#章节目录) · [上一章](../18-mutex/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../20-bookstore/)

到这里，我们已经解决了算力并行（第 15 章）、I/O 并发（第 16 章）、背压限流（第 17 章）与数据一致性（第 18 章）。但线上并发程序还差最后一块拼图：**如果下游依赖突然卡死、迟迟不回包怎么办？**

无限等下去会把整条请求链路拖垮；随便设个超时把调用方放行，却把后台工作任务忘在原地继续往磁盘写数据，更会留下难查的**孤儿任务**和**残缺半成品文件**。这一章我们用“双镜像竞速拉取 + 带截止时间的分块落盘”演练 Blood 的三大结构化并发利器：`race`、`race_ok` 和 `with_timeout`，再配合 `scope_token()` 与 `errdefer` 做到——**一旦超时退出，现场干干净净，绝不留任何 `.part` 临时文件，也没有后台孤儿任务继续写盘**。

## 先看成品效果

默认 `demo`（以及 `compare`）模式会在内存文件系统 `MemFs` 下依次演练四个场景：

```text
race winner=from-backup
race_ok winner=from-backup
timeout status=timed_out clean=true
complete status=ok lines=3 clean=true
```

四行输出分别对应四个关键行为：

1. **`race`**：主镜像慢（80 ms）、备用镜像快（10 ms），谁先回来取谁，另一路立刻被取消并收口。
2. **`race_ok`**：主镜像很快报错（5 ms 失败），备用镜像稍慢但健康（25 ms 成功）——`race_ok` 不会因为一路先报错就草率放弃，而是继续等另一路兜底成功！
3. **`timeout`**：下载共 4 块、每块 30 ms（合计 120 ms），但截止时间只有 45 ms——超时退出后，既没有目标文件 `slow.txt`，也没有残留临时文件 `slow.txt.part`（`clean=true`）。
4. **`complete`**：下载共 3 块、每块 5 ms，预算 200 ms 充足——成功写入 3 行正式文件，且顺手清掉临时文件 `fast.txt.part`（`clean=true`）。

想先体验成品，可以在 `solution/` 里运行：

```sh
cd 19-timeout/solution
blood run
blood run -- compare
```

体验完记得回到 `19-timeout/`，我们从 `starter/` 起步，分 3 步亲手把镜像竞速与带取消清理的超时下载写出来。

---

## 准备工作：认识目录结构并确认起点

打开 [19-timeout/](.) 目录，看看这一章的完整布局：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson19`、入口 `lesson19.main` 和工具链版本 `0.0.25`（无外部依赖，离线可运行）。
- [starter/mirrors.blood](starter/mirrors.blood)：竞速与超时模块，**已经为你保留好了 `MirrorSpec`、`MirrorError` 和模拟镜像请求函数 `fetch_mirror`**，留出了 Step 1（`race_mirrors`、`race_ok_mirrors`）和 Step 2（`download_with_timeout`）的 `TODO`。
- [starter/main.blood](starter/main.blood)：主程序入口，**已经保留好了 `main()` 模式分发器（带 `provide { std.sys.MemFs, std.tasks.PoolTasks }`）**，留出了 Step 3 的 `demo` 与 `compare`。
- [starter/timeout_tests.blood](starter/timeout_tests.blood)：独立测试文件，包含 9 条分步单元测试（涵盖 `Tasks.Deterministic` 确定性 `race`、`PoolTasks` 下的 `race`、`race_ok` 失败顺序、正常落盘、超时后多等两轮验证无孤儿写入、零预算立即超时、最终落盘失败时清理 `.part`）。
- [compare/](compare/)：[Mirrors.java](compare/Mirrors.java)、[mirrors.go](compare/mirrors.go)、[mirrors.rs](compare/mirrors.rs) 与四语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 19-timeout/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 9 条分步测试：

- `@tag("step1")`：`race picks the faster backup with a deterministic scheduler`、`race returns the faster healthy mirror`、`race returns a fast error before a slower success`、`race_ok waits for the healthy backup`、`race_ok returns the first arm error even when the backup fails earlier`
- `@tag("step2")`：`a completed download saves all chunks and removes the staging file`、`a timed out download stays clean after two more chunk delays`、`a zero budget times out even without a chunk delay`、`a failed final write removes the staged chunks and preserves the error`

> **动手前先跑一次 `blood test --tag step1` 看到 5 条全红是正常的，补全代码全绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `mirrors.blood` 实现 `race_mirrors` 和 `race_ok_mirrors`——分清“谁先完”与“谁先成功”

先看清 `race` 和 `race_ok` 这对兄弟原语的关键区别：

| 场景 | `race { a, b }` | `race_ok { a?, b? }` |
|---|---|---|
| 一快一慢，都成功 | 返回快的那路，**取消并等待**慢的那路退出 | 返回快的那路，**取消并等待**慢的那路退出 |
| 快的一路报错，慢的一路能成功 | **直接返回快的错误**，取消慢的那路 | **忽略快错误**，继续等慢的那路成功返回 |
| 两路全部报错 | 返回先报错的那一路 | 返回**源码顺序第一路**的错误（即使第二路更早报错！） |

特别留意最后一行：在 Blood 0.0.25 里，`race_ok` 遇到全部支路都失败时，为了保证错误确定性，返回的不是“谁先撞墙”，而是**源码里排在第一位的支路错误**（`timeout_tests.blood` 里专门有一条测试验证了这个细节）。

### 改哪里

打开 [starter/mirrors.blood](starter/mirrors.blood)，找到带 `// TODO(Step 1)` 注释的 `race_mirrors` 和 `race_ok_mirrors`。

### 写什么

补全这两个函数：

```rust
priv fn race_mirrors(primary: MirrorSpec, backup: MirrorSpec) -> Result<str, MirrorError>
    needs { std.tasks.Tasks } {
    race { try fetch_mirror(primary), try fetch_mirror(backup) }
}

priv fn race_ok_mirrors(primary: MirrorSpec, backup: MirrorSpec) -> str
    needs { std.tasks.Tasks } fails { MirrorError } {
    race_ok { fetch_mirror(primary)?, fetch_mirror(backup)? }
}
```

### 为什么这样写

1. **一行表达竞速与自动收口**：无论是 `race` 还是 `race_ok`，一旦决出胜负，Blood 都会自动取消落败支路（唤醒它正在等的 `std.tasks.sleep`，让 `sleep` 抛出 `Cancelled`）并**等它彻底退出后才返回**——绝不把落败支路甩在后台当孤儿。
2. **为什么 `race_mirrors` 里要写 `try fetch_mirror(...)`？**
   我们希望演示 `race`“只要任意一方先结束（哪怕是报错）就立刻拍板”，把可失败调用用 `try` 转成 `Result<str, MirrorError>`，就能原样带回最快结束那一路的 `.Ok` 或 `.Err`。而 `race_ok` 天然理解 `fails` 通道，直接写 `fetch_mirror(primary)?` 即可。

### 怎么验证

在 `19-timeout/starter` 目录下运行第 1 步的 5 条测试：

```sh
blood test --tag step1
```

预期 5 条测试全部变绿——其中 `race picks the faster backup with a deterministic scheduler` 直接复刻了 Blood 官方 README 的经典用法：在 `provide { std.tasks.Tasks.Deterministic }` 下，主镜像睡 40 ms、备用镜像睡 10 ms，虚拟调度器无需真实等待即可零抖动地确定 `"from-backup"` 胜出。

---

## Step 2：在 `mirrors.blood` 实现 `download_with_timeout`——超时取消、清理 `.part` 与防止竞态残留

现在来处理真正的工程难题：把一个分块下载任务放进 `with_timeout(std.time.millis(timeout_ms)) { ... }` 里。注意在 Blood 0.0.25 中，`with_timeout` 是**内建语言语法**（直接写 `with_timeout(...) { ... }`，不需要加 `std.tasks.` 前缀）。

超时发生时，我们要把三件事同时守死：

1. **超时区内绝不碰正式文件**：所有中间进度都先写进临时文件 `"$path.part"`，等 `with_timeout` 完整跑完并成功返回后，再一次性发布到正式文件 `path`——这样就算目标路径原本已有旧版文件，超时也绝不会误伤它。
2. **只清理自己真正创建过的临时文件**：用布尔标志 `staged` 记录“是否已经成功写入过 `part`”，配合 `errdefer { if staged { let _ = try std.sys.Fs.remove(part) } }`——一旦中途失败或被取消，立刻删掉自己建出的 `.part`，同时绝不误删原先就存在的同名路径。
3. **及时响应取消信号**：每次写块前后检查 `std.tasks.scope_token().is_cancelled()`，并且捕获 `std.tasks.sleep` 抛出的 `Cancelled` 主动退出，让 `errdefer` 立刻触发。

### 改哪里

打开 [starter/mirrors.blood](starter/mirrors.blood)，找到带 `// TODO(Step 2)` 注释的 `download_with_timeout` 函数（可以在它上方添加一个构造取消错误的辅助函数 `cancelled`）。

### 写什么

```rust
priv fn cancelled(path: str) -> std.sys.IoError {
    std.sys.IoError { kind: .Other { code: std.os.ECANCELED }, path: path.clone() }
}

priv fn download_with_timeout(path: str, chunks: u64, chunk_delay_ms: i64, timeout_ms: i64) -> str
    needs { std.tasks.Tasks, std.sys.Fs } fails { std.tasks.Timeout, std.sys.IoError } {
    let part = "$path.part"
    let content = with_timeout(std.time.millis(timeout_ms)) {
        let staged = false
        errdefer {
            if staged { let _ = try std.sys.Fs.remove(part) }
        }
        let body = ""
        for i in 1..=chunks {
            if std.tasks.scope_token().is_cancelled() { fail cancelled(part) }
            std.tasks.sleep(std.time.millis(chunk_delay_ms)) catch {
                std.tasks.Cancelled {} => fail cancelled(part),
            }
            body.push("chunk-$i\n")
            std.sys.write_text(part, body)?
            staged = true
        }
        if std.tasks.scope_token().is_cancelled() { fail cancelled(part) }
        body
    }
    defer {
        if chunks > 0 { let _ = try std.sys.Fs.remove(part) }
    }
    std.sys.write_text(path, content)?
    content
}
```

### 为什么这样写

1. **为什么测试里“再睡两个 `chunk_delay_ms`”文件依然不存在？**
   因为 `with_timeout` 遵循结构化并发：超时发生后，它会**先取消内部任务并等待它（连同内部 `errdefer`）彻底跑完退出**，然后才把 `std.tasks.Timeout` 抛给外层调用方。所以当你收到 `Timeout` 的那一刻，后台早已没有任何孤儿任务在偷偷写盘。
2. **零预算 `timeout_ms = 0` 直接生效**：`with_timeout(d)` 只要收到 `d <= 0` 会立刻以 `Timeout` 结束，连第一块都不会写。
3. **发布与清理分离，失败也不留半成品**：把正式发布放在 `with_timeout` 外部，并用 `defer` 负责收尾删除 `part`——哪怕最终路径被同名目录占着导致 `write_text(path, content)?` 报 `.IsDir`（见测试 `a failed final write removes the staged chunks and preserves the error`），原有目录完好无损，`blocked.txt.part` 照样被删得干干净净，错误也原样透传给调用方！

### 怎么验证

运行第 2 步的 4 条测试：

```sh
blood test --tag step2
```

预期 4 条测试全部变绿。

---

## Step 3：在 `main.blood` 实现 `demo` 和 `compare`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `demo` 和 `compare` 函数（`main()` 已经为你包好了 `provide { std.sys.MemFs, std.tasks.PoolTasks }`）。

### 写什么

补全 `demo` 和 `compare`：

```rust
priv fn demo()
    needs { std.tasks.Tasks, std.sys.Fs, std.sys.Stdio } fails { std.sys.IoError, std.tasks.Timeout, MirrorError } {
    let primary = MirrorSpec { name: "primary", delay_ms: 80, ok: true, body: "from-primary" }
    let backup = MirrorSpec { name: "backup", delay_ms: 10, ok: true, body: "from-backup" }
    let winner = race_mirrors(primary, backup)?
    assert winner == "from-backup"
    std.sys.Stdio.write_out("race winner=$winner\n")?

    let offline = MirrorSpec { name: "primary", delay_ms: 5, ok: false, body: "" }
    let healthy = MirrorSpec { name: "backup", delay_ms: 25, ok: true, body: "from-backup" }
    let fallback = race_ok_mirrors(offline, healthy)?
    assert fallback == "from-backup"
    std.sys.Stdio.write_out("race_ok winner=$fallback\n")?

    let timed_out = try {
        let _ = download_with_timeout("slow.txt", 4, 30, 45)?
        false
    } catch {
        std.tasks.Timeout {} => true,
        _ => ?,
    }
    let clean = !std.sys.Fs.exists("slow.txt")? && !std.sys.Fs.exists("slow.txt.part")?
    assert timed_out && clean
    std.sys.Stdio.write_out("timeout status=timed_out clean=$clean\n")?

    let body = download_with_timeout("fast.txt", 3, 5, 200)?
    let lines = body.lines().len()
    let saved = std.sys.Fs.exists("fast.txt")? && !std.sys.Fs.exists("fast.txt.part")?
    assert lines == 3 && saved
    std.sys.Stdio.write_out("complete status=ok lines=$lines clean=$saved\n")?
}

priv fn compare()
    needs { std.tasks.Tasks, std.sys.Fs, std.sys.Stdio } fails { std.sys.IoError, std.tasks.Timeout, MirrorError } {
    demo()?
}
```

### 为什么这样写

注意捕获 `std.tasks.Timeout` 时的写法：`catch { std.tasks.Timeout {} => true, _ => ? }` —— 只吞掉预期内的超时错误，如果真出了意外的 `IoError` 仍然用 `_ => ?` 原样往外传播，不掩盖真实故障。

### 怎么验证

在 `19-timeout/starter` 目录下依次检查并运行：

```sh
blood check
blood run
blood run -- compare
```

预期两种模式都输出四行干净的验收结果。

---

## 最终验收

在 `19-timeout/starter/` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood lint mirrors.blood
blood lint timeout_tests.blood
blood build
```

9 条测试、三个 `.blood` 文件 lint 与构建全绿后，回到 `19-timeout/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java、Go 与 Rust 对照

在 `19-timeout/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 17+、Go 与 Rust 2021+），四门语言会同时跑完四组场景并核对输出完全一致：

```sh
# 用参考答案 solution/ 对照
./compare/run.sh

# 用你自己写好的 starter/ 对照
./compare/run.sh starter
```

把四门语言为了做到“取消 + 等清理结束 + 不留孤儿”所写的样板代码摆在一起，结构化并发的优势一目了然：

- **Java · `ExecutorCompletionService` + `Future.cancel(true)` + `awaitTermination`**：
  [compare/Mirrors.java](compare/Mirrors.java) 里有个非常隐蔽的陷阱——`future.cancel(true)` 只是给线程发中断信号并立刻把 `Future` 标成已完成，**并不会等工作线程把 `finally` 里的临时文件清理跑完**！所以必须额外写一个 `join(pool)` 循环调用 `shutdownNow()` 和 `awaitTermination(...)`，才能确保没有孤儿残留。
- **Go · `context.WithTimeout` + `select` + `sync.WaitGroup`**：
  [compare/mirrors.go](compare/mirrors.go) 用 `context` 传播取消信号，用 `select { case <-ctx.Done(): ... }` 响应超时，但 `cancel()` 本身同样不会等后台 goroutine 退出——必须自己配一个 `sync.WaitGroup` 并 `defer workers.Wait()`（而且顺序还得小心，先 `defer workers.Wait()` 再 `defer cancel()`，利用 LIFO 确保先发取消再等退出）。
- **Rust · 标准库 `AtomicBool` + `unpark`（与生态里的 `tokio::select!`）**：
  [compare/mirrors.rs](compare/mirrors.rs) 在标准库下靠 `thread::scope` 兜底线程回收，用 `AtomicBool` + `park_timeout` / `unpark` 手工实现取消唤醒。在 Tokio 异步生态里则用 `tokio::select!` 或 `tokio::time::timeout` 丢弃（drop）未完成 `Future` 来取消，但异步代码里想在取消时做异步清理仍然得格外小心“取消安全（cancel safety）”。

| 对比维度 | Java（`Future`） | Go（`context` + `select`） | Rust（`tokio::select!` / `scope`） | Blood 0.0.25（`race` / `with_timeout`） |
|---|---|---|---|---|
| 取消后自动等清理完吗？ | 否，需另写 `awaitTermination` | 否，需另配 `WaitGroup` | `scope` 会等；`select!` drop 即停 | **默认取消并 join 全部子任务后才返回** |
| 第一路失败等第二路 | 手写循环 + `ExecutionException` | 手读两次 channel 判断 | 手写或 `futures::select_ok` | 内建 `race_ok { a?, b? }` 一行搞定 |
| 取消时清理临时资源 | `try / finally` | `defer` | `Drop` guard | `errdefer`（只在失败/取消路径触发） |

---

## 课后挑战

做完主流程后，可以继续在 `starter/` 里试试下面三个练习：

1. **试试用 `CancelSource` 从外部手动取消**：查一下 `blood show std.tasks.CancelSource` 和 `CancelToken.wait`，想一想如果取消信号不是来自倒计时，而是来自用户的 `Ctrl+C` 或“点击取消按钮”，应该怎么通过 `CancelSource` 通知工作任务停下来？
2. **验证 `all { ... }` 的失败连坐取消**：在 `starter/timeout_tests.blood` 里加一条测试，用 `all { fetch_mirror(fast_fail)?, fetch_mirror(very_slow)? }` 验证当第一路 5 ms 失败时，另一路 500 ms 不会被傻等满半秒，而是被立刻取消并收口！
3. **保护已存在的目标文件**：在 `starter/timeout_tests.blood` 里加一条测试——先用 `std.sys.write_text("existing.txt", "old")` 写好旧版本，再对 `"existing.txt"` 跑一次必然超时的 `download_with_timeout`，验证超时之后 `"existing.txt"` 依然保持 `"old"` 且没有残留 `.part` 文件。

如果想查阅本机超时与取消原语的完整文档，可以在 `starter/` 目录运行：

```sh
blood show std.tasks.Timeout
blood show std.tasks.Cancelled
blood show std.tasks.scope_token
blood guide concurrency
```

---

至此，第 15–19 章的进阶并发专题已经全部打通——算力池、I/O 多路复用、有界背压、互斥与 Actor、超时与取消，一块不缺。最后，[第 20 章 · 终极综合实战](../20-bookstore/)会把前面 19 章学过的所有积木拼成一座真正的**本地图书订购服务**，亲手验收从 CLI 导入、SQLite 事务回滚、依赖注入运费、并发抢购最后一本到下游通知超时取消的完整闭环！
