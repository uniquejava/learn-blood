# 12 · 用闭包统计成绩

[目录](../README.md#章节目录) · [上一章 · 给学生改名](../11-ownership/) · [动手练习](#动手练习) · [下一章 · 用迭代器查成绩](../13-lazy/)

一张成绩单上有五个分数，依次是 55、60、85、90 和 100。统计时要列出及格的分数，算出未及格人数，还要看有没有人达到 90 分。三项统计都要逐个检查分数，差别在于每看一个分数做什么、看到哪一项可以停。

以下是及格线为 60 分时的报告。第四行单独试算一条加分规则，以 85 分为起点，每次加 2 分，连续加两次。其余各行仍按原始成绩统计。

```text
及格：60 分、85 分、90 分、100 分
有人达到 90 分：true
未及格人数：1
两次加分后：89
首个及格分（缺省 0）：60
```

及格线是 `report(scores: Vec<u64>, pass: u64)` 的参数。把它提到 85，及格列表和未及格人数都要重新算，有没有人达到 90 分却是另一个条件。遍历这几项成绩时，可以把每个条件单独写出来，交给向量的方法执行。

## 用同一段代码筛选不同及格线下的成绩

要列出及格分，`filter` 需要知道哪些分数要保留。

```rust
let passed = scores.filter { score => score >= pass }
let labels = passed.map { score => "$score 分" }
```

`{ score => score >= pass }` 是一个闭包。箭头左边的 `score` 是每次检查时由 `filter` 传进来的参数，右边的表达式返回一个布尔值。`pass` 来自外层的 `report`，闭包可以直接引用它，这叫捕获。每次遍历都用同一条及格线，无需把它再传一遍。

这和 Java 写 `score -> score >= pass` 相近。在 Blood 里可以写成 `scores.filter({ score => score >= pass })`。当闭包是最后一个实参，也可以把它放在圆括号外，接在同一行，称为尾随闭包。这个 `filter` 调用只有一个带参数的闭包，外面的空括号也可以省掉。

`filter` 将每个命中的分数复制到新 `Vec<u64>`，顺序和重复项都保留。`map` 则把保留下来的分数逐个转换成带单位的字符串，得到 `Vec<str>`。用 `std.text.join(labels, "、")` 把这些标签连起来，就有了报告的第一行。

## 什么时候可以提前结束遍历？

要确认有没有人达到 90 分，看到第一个符合条件的分数就能停止。要算有多少人不及格，每个分数都要检查。

```rust
let excellent = scores.any { score => score >= 90 }
let failed = scores.count { score => score < pass }
```

`any` 看到第四项 90 时返回 `true`，不会再把 100 传给闭包。`count` 检查了五项，得到 1。不及格人数也可以用 `filter` 先筛出来再取长度，但当报告只需要一个数字时，用 `count` 就不必为这些分数另建向量。空向量上两种方法都不会执行闭包，分别返回 `false` 和 0。

如果把 `any` 的调用直接写进 `if` 条件，可以把闭包放回括号里，明确区分回调和分支的代码块。

```rust
if scores.any({ score => score >= 90 }) {
    // 处理高分成绩
}
```

## 把加分规则作为参数

到这里，接收闭包的都是 `Vec` 自带的方法。报告里的加分试算也需要调用方提供一条规则，但 `map` 对每个分数只执行一次变换。我们要对同一个分数执行两次，第二次还要从第一次的结果开始。可以自己写一个接收闭包的函数 `twice`。

```rust
priv fn twice(score: u64, rule: u64 -> u64) -> u64 {
    rule(rule(score))
}
```

`rule: u64 -> u64` 表示传进来的是一条规则，接收一个 `u64`，再返回一个 `u64`。`twice` 这样的函数接收另一个函数作为参数，称为高阶函数。调用时可以把最后一个实参写成尾随闭包。

```rust
let bonus: u64 = 2
let adjusted = twice(85) { score => score + bonus }
```

闭包捕获了 `bonus`，第一次计算 85 加 2，第二次计算 87 加 2。这里传给 `twice` 的 85 是固定的试算起点，即使换了一张成绩单，这一行仍然得到 89。把这个闭包换成乘法，`twice` 仍按同样的顺序调用两次。Java 版将这条规则声明为 `IntUnaryOperator`，两次调用写成 `rule.applyAsInt(rule.applyAsInt(score))`。

### 默认值什么时候计算？

报告的最后一行要显示第一个及格分。要是全班都没及格，`passed` 就是空向量，直接读 `passed[0]` 会越界。换用 `get_cloned(0)` 就能在没有这一项时得到 `.None`。

固定显示 0，写 `passed.get_cloned(0) ?? 0` 就够了。若另一份报告需要临时计算一个替代值，怎样让调用方指定算法，又只在确实没人及格时才计算？

```rust
priv fn first_or(scores: Vec<u64>, fallback: () -> u64) -> u64 {
    scores.get_cloned(0) ?? fallback()
}
```

`() -> u64` 表示无参数的函数。报告里写 `first_or(passed) { 0 }`，这对大括号便是一个返回 0 的无参闭包。也可以写 `first_or(passed, { => 0 })`，在参数位置用箭头明确标出闭包。前者保留了 `(passed)`，使大括号能作为尾随闭包接在一次调用后面。

对于开头的数据，首个及格分已经是 60，`fallback()` 不会执行。即使输入向量第一项就是 0，`get_cloned(0)` 给出的也是 `.Some(0)`。只有空向量才会用上默认值。

## 已经找到及格分，前面做了多少工作？

为了单独观察遍历顺序，这次只问有没有人及格。及格线仍是 60，所以 `any` 检查完 55 和 60 就可以停。如果它接在 `map` 后面，前面的变换也只会做到 60 为止吗？让两个闭包各在调用时留下一个标记，`map` 原样返回每个分数。

```rust
priv fn trace(scores: Vec<u64>) -> str {
    let log = ""
    let recorded = scores.map { score =>
        log.push("M$score ")
        score
    }
    log.push("| ")
    let found = recorded.any { score =>
        log.push("A$score ")
        score >= 60
    }
    log.push("=> $found\n")
    log
}
```

和捕获及格线的闭包相比，这两个同步闭包还会修改外层的 `log`。`map` 每调用一次闭包，就记一个 `M`。`any` 每检查一项，就记一个 `A`。用开头那五个分数，可以看到下面的调用顺序。

```text
M55 M60 M85 M90 M100 | A55 A60 => true
```

`Vec.map` 要先生成完整的新向量，因此五次变换都在竖线之前执行了。`any` 确实只检查了两项，却无法省掉已经发生的三次变换。如果查到第一个及格分后，连后面的变换也想一起省掉，就需要换一种遍历方式。[第 13 章](../13-lazy/)会用到这一点。

## 动手练习

用 Blood 0.0.25，从仓库根目录进入 [12-closures/starter](starter/)。

```sh
cd 12-closures/starter
blood check
blood test --list
blood test --tag step1
```

起点能通过静态检查，共有 10 条测试。此时 `step1` 的 3 条测试都失败，因为 `twice` 和 `first_or` 还只返回占位值。

| 位置 | 验收行为 | 命令 |
|---|---|---|
| `TODO(Step 1)` · [main.blood](starter/main.blood) | 加分连续作用两次，后备闭包只在向量为空时运行 | `blood test --tag step1`，3 条 |
| `TODO(Step 2)` · `report` | 用及格线总结成绩，按开头的样式输出五行报告 | `blood test --tag step2`，6 条 |
| `TODO(Step 3)` · [trace.blood](starter/trace.blood) | 先记录所有 `map` 调用，再记录到首个及格分为止的 `any` 调用 | `blood test --tag step3`，1 条 |
| `TODO(Step 4)` · `main` | 对 `[55, 60, 85, 90, 100]` 默认调用 `report(scores, 60)`，第一个参数为 `trace` 时改用 `trace(scores)` | 运行下面的两种模式 |

```sh
blood check
blood run
blood run -- trace
```

默认模式应得到开篇的五行报告。`trace` 模式按正文的顺序打印五次 `M` 和两次 `A`。分步测试用的是三项数据，因此它要求的轨迹是 `M55 M60 M85 | A55 A60 => true`，外加一个换行。

```sh
blood test
blood check
blood lint main.blood
blood lint trace.blood
blood lint closures_tests.blood
blood build
```

应有 10 条测试通过。对照参考实现时，可以分别对 [main.blood](solution/main.blood) 和 [trace.blood](solution/trace.blood) 运行 `diff -u`。参考包归并为 9 条测试，报告结果通过程序输出和对照脚本核对。

### 拿顺序流和迭代器作对照

在 `12-closures/` 运行 [`./compare/run.sh`](compare/run.sh)。需要 JDK 17+ 及支持 Rust 2021 edition 的工具链，比较自己的练习包时传入 `starter`。脚本先核对三份报告，再并排打印调用轨迹。

```text
Blood   M55 M60 M85 M90 M100 | A55 A60 => true
Java    | M55 A55 M60 A60 => true
Rust    | M55 A55 M60 A60 => true
```

这里 Java 用顺序 `Stream`，Rust 用 `Iterator`。它们在 `map` 之后先记下竖线，等 `anyMatch` 或 `any` 开始取数据，才逐项执行变换和判断。第 2 项已经满足条件，所以都只调用了两次变换。轨迹里的打印用来观察求值顺序，实际统计直接用闭包的返回值。

### 换数据再试

- 把报告的及格线提到 85。及格列表以 85 开头，未及格人数变为 2，首个及格分变为 85。加分规则独立于及格线，试算仍得到 89。
- 用 `[58, 59, 100]` 和及格线 60 比较两种「加 2 分后是否有人及格」的写法。先 `map` 再 `any`，以及直接写 `any { score => score + 2 >= pass }`，结果都为 `true`。用计数器检查加法分别执行了几次。
- 排序也能接收闭包。复制 `[70, 90, 80]` 后调用 `sorted.sort_by { a, b => a.cmp(b) }`。箭头前用逗号列出两个参数，比较结果决定它们的先后。检查副本变为 `[70, 80, 90]`，原向量保持原顺序。

[上一章 · 给学生改名](../11-ownership/) · [目录](../README.md#章节目录) · [下一章 · 用迭代器查成绩](../13-lazy/)
