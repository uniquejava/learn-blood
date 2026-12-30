# 13 · 用迭代器查成绩

[目录](../README.md#章节目录) · [上一章](../12-closures/) · [动手练习](#动手练习) · [下一章](../14-threads/)

还是上章那五个分数，按录入顺序排好。

```text
55    60    85    90    100
```

上一章只拿 85 分试算了两次加分。这次换一条适用于整张表的规则，原始成绩达到 60 分就加 5 分，允许超过 100 分。我们想找出加分后第一个达到 90 分的成绩。55 不及格，60 加到 65，85 加到 90。读到第三项就已经有答案了。

用上一章的闭包来写，筛选、加分、查找各占一行。

```rust
let passed = scores.filter { x => x >= 60 }
let adjusted = passed.map { x => x + 5 }
let eager = adjusted.find { x => x >= 90 }
```

`find` 返回第一个符合条件的值，找不到时返回 `.None`。这次 `eager` 是 `.Some(90)`。`find` 在 `adjusted` 中看过 65 和 90 就停了。可是等它开始查找时，`passed` 已经装着 `[60, 85, 90, 100]`，`adjusted` 里也已经有了 `[65, 90, 95, 105]`。

如果熟悉 Java Stream，这一点很容易判断错。在 Java 的顺序流里，`filter` 和 `map` 是惰性的中间操作，后面的 `findFirst` 可以让它们一起停下来。Blood 这两次调用的接收者都是 `Vec`，它们各自返回一个已经填好的新向量。更接近的 Java 写法是在查找之前先调用 `toArray()`。

要知道程序从原表里读了多少项，可以把第一行换成下面这段。每次检查及格线时，都给 `reads` 加一。

```rust
let reads: u64 = 0
let passed = scores.filter { x =>
    reads += 1
    x >= 60
}
```

查找结束后，`reads` 是 5。我们希望它停在 3。

## 把循环停在第三项

直接写一个循环，遇到第一个达标值就 `break`，已经足够解决眼前的问题。现在多加一个要求。找到第一个达标值之后，调用方还可以决定要不要接着看下一个加分后的成绩。

要从中途继续，得记住下次该读哪一项。把原始成绩和这个位置放在一起，就有了一个迭代器。

```rust
priv struct Adjusted {
    scores: Vec<u64>
    pos: u64
}

impl std.Iter<u64> for Adjusted {
    fn next(mut it: Self) -> Option<u64> {
        while it.pos < it.scores.len() {
            let score = it.scores[it.pos]
            it.pos += 1
            if score >= 60 { return .Some(score + 5) }
        }
        .None
    }
}
```

`impl std.Iter<u64> for Adjusted` 表示为 `Adjusted` 实现标准库的迭代器接口。`u64` 是每次产出的值的类型。这里的 `Self` 就是 `Adjusted`，`next` 要改变下一次开始的位置，所以借用方式是 `mut`。

一次 `next` 可以读好几项。它先取出分数，随即推进 `pos`，然后才决定是否把加分后的结果交出去。若只在及格时推进，迭代器会一直停在开头的 55。若在 `return` 之后才推进，下次又会读到同一个及格分数。

```rust
let it = Adjusted { scores: move scores, pos: 0 }
while it.next() is .Some(value) {
    if value >= 90 { break }
}
```

`move scores` 把原向量交给迭代器，创建时还没读任何分数。这里把两种判断分开了。迭代器知道什么分数可以加分，调用方知道要找多少分。

| 调用 | 这次检查的原始分数 | 返回值 | 下一次开始的位置 `pos` |
|---|---|---|---:|
| 第一次 `next()` | 55、60 | `.Some(65)` | 2 |
| 第二次 `next()` | 85 | `.Some(90)` | 3 |
| 如果继续调用 | 90 | `.Some(95)` | 4 |
| 再调用一次 | 100 | `.Some(105)` | 5 |
| 此后每一次 | 无 | `.None` | 5 |

开头的问题只需前两次调用。`pos` 既是下一项的下标，也是已经检查过的原始分数的个数，正好可以和 `reads` 比较。

两种程序找到的分数都是 90。`filter` 检查了 5 个分数，迭代器的 `pos` 只走到 3。换成一张没有人达标的成绩单，两种程序都得读到最后。这时按需读取还剩什么好处？

## 全部都要求和，迭代器还值得用吗？

把查找改成求和。规则不变，仍然先检查原始分数是否及格，及格才加 5，不设 100 分的上限。现在四个调整后的分数都得参与计算，`65 + 90 + 95 + 105 = 355`。

```rust
priv fn sum_chain(scores: Vec<u64>) -> u64 {
    let passed = scores.filter { x => x >= 60 }
    let adjusted = passed.map { x => x + 5 }
    adjusted.fold(0, { acc, x => acc + x })
}

priv fn sum_cursor(mut it: Adjusted) -> u64 {
    it.pos = 0
    let total: u64 = 0
    while it.next() is .Some(value) { total += value }
    total
}
```

`fold` 从初值 0 开始，每次把上一次的和与下一项交给闭包。`sum_cursor` 做同样的事，区别在于每拿到一项就能把它加到总数里。它主动把 `pos` 归零，这样哪怕刚才的查找已经读走了三项，求的仍然是全表总和。单独调用 `next` 不会自动重置。

如果只想求和，这个专用的迭代器显得有些费事。筛选和加分可以写在同一个循环里，标准库也有一次遍历完成三步的函数。

```rust
priv fn sum_loop(scores: Vec<u64>) -> u64 {
    let total: u64 = 0
    for x in scores {
        if x >= 60 { total += x + 5 }
    }
    total
}

priv fn sum_fused(scores: Vec<u64>) -> u64 {
    std.iter.filter_map_fold<u64, u64, u64>(
        scores.view_of(), 0,
        { x => x >= 60 },
        { x => x + 5 },
        { move acc, move x => acc + x },
    )
}
```

`filter_map_fold` 接受一个切片和累加初值，后面三个闭包依次判断是否保留、怎样转换、怎样累加。三个类型参数对应原元素、映射结果和累加值，恰好都是 `u64`。最后的闭包接管本轮累加值和映射结果，返回下一轮继续使用的和。

输入可以借用 `scores` 的切片，但映射结果和累加值都要满足 `std.Storable`，不能包含借来的切片或 `view`。这里的加分结果和总分都是独立的整数，符合这个要求。

这四个函数的取舍已经能从代码看出来了。需要反复使用及格名单，保存 `passed` 很合理。需要随时停下来再继续，`Adjusted` 记住了位置。只求一个总数，我更愿意用这里的单次循环。

## 一百万项成绩，多出的内存花在哪里？

把 0 到 99 重复一万次。每组有 40 个及格分数，加分后为 65 到 104，每组的和是 `(65 + 104) × 40 ÷ 2 = 3380`。因此第一项达标的原始成绩 85 在第 86 个位置，全表总和是 33,800,000。

下面只测全量求和。测试在 macOS 15.7.4 arm64 上进行，使用[课程指定的 Blood 版本](../README.md#快速上手)和发布构建。输入向量提前创建，四种方法轮换执行顺序，各预热 4 轮、测量 20 轮。每次都核对结果，并用 `black_box()` 防止计算被优化掉。

| 实现 | 耗时中位数（纳秒） | 额外堆分配次数 | 累计分配字节 |
|---|---:|---:|---:|
| `chain` | 1,127,437 | 2 | 11,200,016 |
| `cursor` | 465,062 | 0 | 0 |
| `loop` | 613,167 | 0 | 0 |
| `fused` | 616,646 | 0 | 0 |

链式写法的两个中间向量各有 40 万项，每项 8 字节。这样算下来一共只有 640 万字节。为什么计数器记了 1120 万？

答案在 `Vec.filter` 的第一行。还没检查任何一项时，它不知道能留下多少个分数，于是按输入长度预留空间。`passed` 的长度只有 40 万，容量却有 100 万。`map` 知道每个输入都会产生一个输出，给 `adjusted` 预留 40 万项就够了。两块缓冲区的容量合计 `(1,000,000 + 400,000) × 8 = 11,200,000` 字节，与实测增量只差 16 字节。

这张表记录当前线程在求和过程中新增的分配，不包括输入向量，也不能用来推算进程的内存峰值。另三种写法在这次运行中都没有新增堆分配。各自快多少，还取决于数据分布、编译器和机器。

[下一章](../14-threads/)仍然计算这 33,800,000 分。到时我们只把输入拆开，看看让多个线程各自求一部分和，省下的计算时间能不能抵消创建线程的开销。

## 动手练习

从仓库根目录进入[练习包](starter/)。[main.blood](starter/main.blood) 给出了 `Adjusted` 的字段和接口，[sums.blood](starter/sums.blood) 留下四个求和函数。[计时程序](starter/benchmark.blood)已写好。

```sh
cd 13-lazy/starter
blood check
blood test --list
blood test --tag step1
```

共有 7 条测试。起点的 `next` 总返回 `.None`，第一组 3 条都会失败。

1. 在 `TODO(Step 1)` 实现 `next`。`blood test --tag step1` 分别检查停在什么位置、耗尽后是否保持耗尽，以及能否直接写 `for n in it`。
2. 在 `TODO(Step 2)` 实现四种求和。`blood test --tag step2` 的 4 条测试覆盖空表、无人及格、边界分数和完整的 100 项。测试会对同一个迭代器连续调用两次 `sum_cursor`。
3. 在 `TODO(Step 3)` 实现 `demo` 和 `compare_million`。前者比较五项数据，后者用 `million()` 创建输入。先保存查找到的 `pos` 再调用 `sum_cursor`，否则读到的位置已经变成一百万。

```sh
blood run --release -- compare
```

```text
立即求值：读了 5 项，首个达标值 90
创建迭代器：读了 0 项
next → 65，已读 2 项
next → 90，已读 3 项
百万项：首次达标读了 86 项，全量求和 33800000
```

```sh
blood test
blood check
for f in main.blood sums.blood benchmark.blood lazy_tests.blood; do blood lint "$f"; done
blood build
blood run --release -- bench
blood show std.Vec.filter std.Vec.map
diff -u main.blood ../solution/main.blood
diff -u sums.blood ../solution/sums.blood
```

回到章目录，运行 [`./compare/run.sh starter`](compare/run.sh)，核对 [Java](compare/Lazy.java)、[Rust](compare/lazy.rs) 和 [JavaScript](compare/lazy.mjs) 在相同输入上读了几项、算出了多少。这里比较结果，不比较各个运行时的内存计数。

### 把每一组分数倒过来

临时把 `million()` 里的 `i % 100` 改成 `99 - (i % 100)`。总和不变，第一项就达到目标。把 `compare_million` 中对读取次数的断言改为 1，重新运行 `compare` 和 `bench`。查找只读了一项，为什么计时程序仍然要读完一百万项？做完恢复输入和断言，再运行跨语言对照。

[上一章 · 用闭包统计成绩](../12-closures/) · [目录](../README.md#章节目录) · [下一章 · 多线程求和](../14-threads/)
