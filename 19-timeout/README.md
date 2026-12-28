# 19 · 超时、取消与竞争

[目录](../README.md#章节目录) · [上一章](../18-mutex/) · [动手练习](#动手练习) · [下一章](../20-bookstore/)

同一份文件可以从主站或备用站下载。为了尽早拿到文件，客户端同时向两处发出请求。这次主站需要 80 毫秒，备用站只需要 10 毫秒。收到备用站的完整文件后，就可以取消还在等的那次请求。

现在主站出了故障，只花 5 毫秒就返回了错误。备用站工作正常，25 毫秒后会交付完整的文件。客户端还应该在收到第一份答复时就结束吗？

如果在测哪个站点最先响应，那次错误本身就是结果。如果目的是下载文件，等备用站多花的 20 毫秒显然值得。这两种需求在 Blood 里只差几行代码。

## 先完成，还是先成功？

为了控制两次响应的先后顺序，我们用 `sleep` 模拟等待。每个站点用一份 `MirrorSpec` 描述。实际下载的文件内容应当相同，这里特意用 `"from-primary"` 和 `"from-backup"` 两段文字代替文件，方便看出最终采用了哪一份响应。先把站点不可用和等待被取消分开，后面就能看出一个请求为什么结束。

```rust
priv struct MirrorSpec { name: str, delay_ms: i64, ok: bool, body: str }

priv struct MirrorError { mirror: str, reason: str }

priv fn fetch_mirror(spec: MirrorSpec) -> str needs { std.tasks.Tasks } fails { MirrorError } {
    std.tasks.sleep(std.time.millis(spec.delay_ms)) catch {
        std.tasks.Cancelled {} => fail MirrorError { mirror: spec.name.clone(), reason: "cancelled" },
    }
    if spec.ok { return spec.body.clone() }
    fail MirrorError { mirror: spec.name.clone(), reason: "unavailable" }
}
```

`sleep` 由 `std.tasks.Tasks` 提供，所在的任务被取消时，它可以提前结束并报告 `Cancelled`。这里的 `catch` 把它转换成带有站点名的 `MirrorError`。只有等满了设定的时间，函数才根据 `ok` 返回正文或报告 `unavailable`。

上一章的两笔扣款都要记入报表，所以我们逐个用 `join_ok` 收集结果。现在要测哪个站点响应更快，只需要保留第一个结果。`race` 让两个分支并发执行，选出先完成的那个。

```rust
priv fn race_mirrors(primary: MirrorSpec, backup: MirrorSpec) -> Result<str, MirrorError>
    needs { std.tasks.Tasks } {
    race { try fetch_mirror(primary), try fetch_mirror(backup) }
}
```

两个分支都用了 `try`，成功和失败都成了普通的 `Result` 值。选出结果后，`race` 会取消其余分支并等待它们结束。主站在第 5 毫秒返回的 `.Err` 同样有资格胜出，备用站不会再有机会交付文件。

真正的下载器要等到一个分支成功。把两个分支的错误交给 `race_ok` 处理。

```rust
priv fn race_ok_mirrors(primary: MirrorSpec, backup: MirrorSpec) -> str
    needs { std.tasks.Tasks } fails { MirrorError } {
    race_ok { fetch_mirror(primary)?, fetch_mirror(backup)? }
}
```

分支里的 `?` 把失败传给 `race_ok`。只要还有分支可能成功，它就继续等。于是主站在第 5 毫秒失败，备用站仍可以在第 25 毫秒返回 `"from-backup"`。函数签名也随之改变，成功时直接得到 `str`，所有分支都失败时才从 `fails` 所声明的路径返回错误。

两边都失败时，还有个值得单独检查的细节。`race_ok` 按**分支的书写顺序**选择要传播的错误。假设备用站 5 毫秒就失败，主站等了 40 毫秒才失败，上面这段程序仍报告主站的错误。单凭最后那个错误无法推断谁先响应。

| 主站 | 备用站 | `race` 包住两次 `try` | `race_ok` |
|---|---|---|---|
| 80 ms 成功 | 10 ms 成功 | 备用站的内容 | 备用站的内容 |
| 5 ms 失败 | 25 ms 成功 | 主站的错误 | 备用站的内容 |
| 40 ms 失败 | 5 ms 失败 | 备用站的错误 | 主站的错误 |

表中假设两个请求都已发出，按给定延迟完成。实际网络的先后顺序随时可能变化。要单独检验选择规则，可以把调度器换成 `Tasks.Deterministic`，让虚拟机按虚拟时间推进两次等待。

```rust
test "race picks the faster backup with a deterministic scheduler" {
    provide { std.tasks.Tasks.Deterministic } {
        let primary = MirrorSpec { name: "primary", delay_ms: 40, ok: true, body: "from-primary" }
        let backup = MirrorSpec { name: "backup", delay_ms: 10, ok: true, body: "from-backup" }
        assert race_mirrors(primary, backup)? == "from-backup"
    }
}
```

这条测试用 40 和 10 毫秒，两个站点都正常。使用真实任务池的测试还会检查快速失败、双重失败和取消时的清理。

## 等待可以取消，写了一半的文件怎么办？

两个站点都很慢时，`race_ok` 仍会继续等。要给等待设个期限，得先想清楚一件事。镜像返回的字符串可以直接丢弃，已经写到磁盘上的内容怎么办？

先只看一个请求。把一次返回完整字符串的 `fetch_mirror` 换成分块下载，每隔 30 毫秒收到一块，共四块。调用方只愿等 45 毫秒。

| 时刻 | 预期进展 |
|---|---|
| 0 ms | 开始下载 `slow.txt` |
| 约 30 ms | 第一块已到，写入 `slow.txt.part` |
| 约 45 ms | 仍在等第二块，下载超时 |
| 约 60 ms | 如果没有取消，此时第二块才会到 |

调用方不希望在 `slow.txt` 里看到第一块，也不希望超时返回后又冒出一个临时文件。为此，下载过程中只写临时文件 `slow.txt.part`。`with_timeout` 给接收这四块数据的过程设定期限。若能按时收齐，才把完整内容写进正式文件 `slow.txt`。

这就有了两处清理。限时块里的 `errdefer` 负责下载中途失败的情形。成功离开这个块以后，临时文件还在，外层用 `defer` 安排函数退出时执行的清理，无论最后写正式文件是否成功。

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

### 超时从哪里打断下载？

在第 45 毫秒，限时块通常还在等第二块。时间一到，运行时发出取消请求，由下载任务响应。`scope_token()` 取得当前作用域的取消标记，每次开始处理下一块之前，程序都用 `is_cancelled()` 检查这个标记。如果正在 `sleep`，取消会唤醒等待中的任务。两条路径都用 `cancelled(part)` 让正在下载的代码带着 I/O 错误退出。

当期限届满触发取消时，`with_timeout` 会等待块里的任务结束，再向调用方报告 `std.tasks.Timeout`。这也解释了最后一次检查的作用。写完最后一块的过程中也可能收到取消请求，返回正文之前还有一次机会走清理路径。

把时间预算改成 0，即使下载本身无须等待，`with_timeout` 也会立即超时。反过来，给出 45 毫秒的预算并不保证函数一定能在第 45 毫秒返回。任务得有机会响应取消并完成清理，最后写入正式文件的那一步更是在限时块之外。

### 为什么要在两处删除临时文件？

第一处是块里的 `errdefer`。第一次成功写入临时文件后，`staged` 才变成 `true`。后续等待或写入失败时，退出这个块就会尝试删掉已暂存的内容。

第二处是块外的 `defer`。执行到这里，正文已经完整，第一次清理不会触发。接着写正式文件，无论写入成功，还是因为目标路径恰好是一个目录而失败，函数退出时都会尝试清除临时文件。

`let _ = try std.sys.Fs.remove(part)` 会忽略删除本身的错误。这样调用方能看到原来的失败原因，代价是删除失败时仍可能有残留。示例使用独立的内存文件系统，每次重写已收到的全部内容，最后再写一次正式文件。实际下载大文件还应考虑增量写入、同名下载之间的隔离，以及如何原子地替换旧文件。

## 检查取消之后发生的事

Java 的 `Future.get(timeout, unit)` 超时后，等待方可以结束等待，工作线程却可能还在写文件。配套 Java 程序在 `finally` 里请求取消，并等待线程池终止。只看一次 `isDone()`，并不能知道清理动作是否结束。

Blood 这边，测试会在捕获超时后查两次文件系统。

```rust
test "a timed out download stays clean after two more chunk delays" {
    provide { std.sys.MemFs, std.tasks.PoolTasks } {
        let delay: i64 = 30
        let timed_out = try {
            let _ = download_with_timeout("slow.txt", 4, delay, 45)?
            false
        } catch {
            std.tasks.Timeout {} => true,
            _ => ?,
        }
        assert timed_out
        assert_absent("slow.txt", 0)?
        assert_absent("slow.txt", 2 * delay)?
    }
}
```

这里的 `try { ... } catch { ... }` 直接产生一个布尔值。下载按时完成，代码块就执行到最后的 `false`。`catch` 只把 `Timeout` 转成 `true`，`_ => ?` 让其他错误继续传播，免得把一次磁盘错误误判成超时。`assert_absent` 先等待指定的毫秒数，再检查目标和临时文件都不存在。第一次立即查，第二次多等两个分块间隔。要是调用方只停止了等待，后台任务仍在写，第二次检查就有机会发现迟到的写入。

## 动手练习

从仓库根目录进入[练习包](starter/)。[镜像定义和单次读取](starter/mirrors.blood)已经提供。

```sh
cd 19-timeout/starter
blood check
blood test --list
blood test --tag step1
```

起点共 9 条测试，第一组 5 条都会失败。在 `TODO(Step 1)` 实现两种竞争规则，特别留意两个函数返回类型的区别。第一组通过后，可以只运行虚拟时间的例子。

```sh
blood test --tag step1
blood test -k 'deterministic scheduler' --engine vm
```

在 `TODO(Step 2)` 实现分块下载，运行 `blood test --tag step2`。4 条[测试](starter/timeout_tests.blood)分别检查完整写入、超时后没有迟到的写入、零预算和写正式文件失败。最后一条预先建好 `blocked.txt` 目录，预期收到 `.IsDir`，目录仍在，`blocked.txt.part` 已被删除。

在 [main.blood](starter/main.blood) 的 `TODO(Step 3)` 实现 `demo` 和 `compare`。先跑表中前两组镜像，分别取最早完成和最早成功的结果。再用 45 毫秒的预算下载 4 块，每块等 30 毫秒。最后把预算改为 200 毫秒，下载 3 块，每块只等 5 毫秒。两种模式都应输出以下四行，`compare` 还要检查结果，可以直接复用带断言的 `demo`。

```text
race winner=from-backup
race_ok winner=from-backup
timeout status=timed_out clean=true
complete status=ok lines=3 clean=true
```

```sh
blood run
blood run -- compare
blood test
blood check
for f in mirrors.blood main.blood timeout_tests.blood; do blood lint "$f"; done
blood build
diff -u mirrors.blood ../solution/mirrors.blood
diff -u main.blood ../solution/main.blood
```

### 交换两个分支

只在 `race_ok_mirrors` 里把备用站写到第一位，延迟保持不变。再跑 `blood test --tag step1`，这次 4 条通过，双重失败那条报告 `"backup" != "primary"`。恢复原来的顺序，确认测试重新通过。

在章目录运行 [`./compare/run.sh starter`](compare/run.sh)，对照 [Java](compare/Mirrors.java)、[Go](compare/mirrors.go) 和 [Rust](compare/mirrors.rs) 怎样等待工作结束。四行输出相同，具体取消方式各有区别。

[上一章 · 共享状态与互斥](../18-mutex/) · [目录](../README.md#章节目录) · [下一章 · 本地图书订购服务](../20-bookstore/)
