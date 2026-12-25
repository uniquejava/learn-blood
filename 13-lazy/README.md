# 13 · 只找第一个 90 分，为什么还要算完整个班？

[课程目录](../README.md) · [上一章](../12-closures/) · [Blood 示例](main.blood) · [四种求和写法](sums.blood) · [百万条基准](benchmark.blood) · [七个测试](lazy_tests.blood) · [下一章：原生线程](../14-threads/)

你在第 12 章看到了一个现象。明明 `any` 第二次判断就停了，前面的 `map` 却做了五次。那如果数据有一百万条呢？能不能像 JavaScript 的 `yield` 一样，需要一个就只算一个？

**可以。** 在 Blood 0.0.23 里，`Vec.filter` 和 `Vec.map` 会立刻建新集合。想按需取值，可以实现 `std.Iter`。如果最后只需要一个总数，还可以把几个操作放进同一遍循环。

先跑实验，再决定这三种写法各适合什么场景。

```sh
cd 13-lazy                  # 从仓库根目录进入
blood run                   # 五条数据，观察 next 的行为
blood run --release -- bench # 一百万条数据，比耗时和堆分配
blood test
```

已配置快捷命令时，`blood` 可以换成 `b`。上面只需 Blood 和本机构建环境。想一起跑 Rust、Java 和 JavaScript，直接看[第 5 节](#5-同一道题四种语言各怎么写)。

## 1. 五个分数，算到第几个可以停？

```text
原始分数    55    60    85    90    100
```

老师定了一条规则。原始成绩至少 60 分，才有资格加 5 分。我们想找**加分后第一个达到 90 分的成绩**。本章不封顶，100 分加完是 105。

- 55 不及格，跳过。
- 60 加到 65，还不够。
- 85 加到 90，找到了！

人算到第三项就停。先看看这段很自然的代码会怎么做。

```blood
let passed = scores.filter { x => x >= 60 }
let adjusted = passed.map { x => x + 5 }
let first = adjusted.find { x => x >= 90 }
```

| 调用 | 输入看了几项 | 得到什么 |
|---|---:|---|
| `filter` | 5 | `[60, 85, 90, 100]` |
| `map` | 4 | `[65, 90, 95, 105]` |
| `find` | 2 | `.Some(90)` |

`find` 很早就停了。问题在于调用它的时候，两个向量都已经构建完了。把三行连写成一行，`Vec.filter` 和 `Vec.map` 的返回类型依然是 `Vec`。

运行 `blood run`，看两种解法各自读了多少项。这里的“读了几项”指检查过的**原始分数**，同一个分数在后续阶段被处理时不会重复计数。

```text
立即求值：读了 5 项，首个达标值 90
创建迭代器：读了 0 项
next → 65，已读 2 项
next → 90，已读 3 项
```

## 2. 惰性求值和短路有什么区别？

**惰性求值决定什么时候开始计算。短路决定什么时候可以停止。**

想象一下，你问老师要一份成绩单。老师可以先把所有人算完，再让你找第一个 90 分；也可以在你每次说“下一位”时才往下算。两种情况下你都能提前停止查找，但只有第二种情况下，老师也能省下后面的计算。

| 操作 | 发生了什么 |
|---|---|
| 立即求值 | `Vec.map` 返回时，输出向量已有全部结果 |
| 惰性求值 | 创建迭代器时先记住处理规则，消费时再取值 |
| 短路 | `find`、`any` 或 `break` 在答案确定时停止 |
| 循环融合 | 把筛选、转换、累加放进同一次遍历，省去中间集合 |

这几件事可以独立发生。一个手写循环可以立即开始、处理完全部一百万项，同时完全不需要中间集合。第 6 节就有这样的例子。

## 3. Blood 有没有 Rust 的 Iterator？

有，叫 `std.Iter<T>`。在本章目录执行 `blood show std.Iter`，就能看到它要求实现的操作。

```blood
pub trait std.Iter<T> {
    fn next(mut s: Self) -> Option<T> from {}
}
```

这里用到了前几章的三个知识点。

1. `mut s` 允许修改游标。否则每次调用都会从同一个位置开始。
2. `Option<T>` 用 `.Some(value)` 返回下一项，用 `.None` 表示这次没有下一项。
3. `from {}` 是返回值的借用来源约束。本例产出独立的 `u64`。它写在 trait 声明里，具体 `impl` 不再重复写。

先试最简单的游标。下面的片段可以放在一个 `test` 块里。

```blood
let it = std.iter.range(0, 1000000000)
assert it.next() == .Some(0)
assert it.next() == .Some(1)
```

十亿是终点，`std.Range` 只需保存当前位置和终点。它不需要先把十亿个数字放进一个 Vec。可以用 `blood show std.Range` 确认字段。

不过，给这个 `it` 直接接 `.filter { ... }`，0.0.23 会报 `no method .filter on std.Range`。Blood 已提供逐项取值的协议，常见的 Rust 式通用适配器链还不齐全。要定制规则，可以自己实现 `next`。

### 把筛选和加分写进 next

以下摘自 [main.blood](main.blood)。

```blood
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

最容易写错的是 `pos += 1` 的位置。无论当前分数是否及格，都要向前走。若只在及格时推进，第一条 55 就会让循环一直停在原地。

```blood
let it = Adjusted { scores: move scores, pos: 0 }
while it.next() is .Some(value) {
    if value >= 90 { break }
}
```

| 时刻 | 这次检查了谁 | 返回值 | 下一次从下标几开始 |
|---|---|---|---:|
| 创建 | 无 | 尚未调用 | 0 |
| 第一次 `next()` | 55、60 | `.Some(65)` | 2 |
| 第二次 `next()` | 85 | `.Some(90)` | 3 |
| 如果继续调用 | 90 | `.Some(95)` | 4 |

**一次 next 只承诺尝试产出一项，可能需要读取多项输入。** 如果整班都没及格，第一次调用就会扫描完整个班，然后返回 `.None`。

这里用 `move scores` 把原向量交给游标，没有克隆一百万个分数。原始输入仍然占用内存，省下的是派生结果的存储。如果输入本身也希望按需产生，可以像 `std.Range` 那样只保存必要状态。

## 4. JavaScript 的 yield 帮我们省掉了什么？

先把刚才的 Blood 代码翻译成 JavaScript。省略计数器后，生成器只需几行。

```javascript
function* adjusted(scores) {
  for (const score of scores) {
    if (score >= 60) yield score + 5;
  }
}

const it = adjusted([55, 60, 85, 90, 100]);
console.log(it.next()); // { value: 65, done: false }
console.log(it.next()); // { value: 90, done: false }
```

调用 `adjusted(...)` 得到生成器对象。第一次 `next()` 开始执行函数体，跳过 55，遇到 `yield 65` 暂停。第二次 `next()` 从上一次暂停处继续，不会重新从 55 开始。

| JavaScript 生成器 | 本章的 Blood 迭代器 |
|---|---|
| `function*` 和生成器对象 | `struct Adjusted` 加 `impl std.Iter<u64>` |
| 运行时保留暂停位置和局部状态 | 自己在结构体中保存 `pos` 和输入 |
| `yield value` 暂停本次执行 | 更新游标后从 `next` 返回 `.Some(value)` |
| 正常耗尽后 `done: true` | 本例返回 `.None` |

这就是生成器和迭代器的关系。**迭代器规定调用者怎样要下一项，生成器让实现者用顺序代码写出暂停和恢复。** 在 Blood 0.0.23 中不能直接写 JavaScript 风格的 `yield score + 5`。

有一个细节值得动手试。用手动的 `it.next()` 取两次后，你还能取第三次。JavaScript 的 `for...of` 若用 `break` 提前退出，通常会调用生成器的 `return()` 关闭它。需要从头再算一遍时，重新调用生成器函数即可。

## 5. 同一道题，四种语言各怎么写？

先把题目缩短成一句话。筛掉未及格的，加 5 分，找到第一个至少 90 分的结果。以下片段只展示查询的核心，完整程序还会记录每次读取。

### Blood · 用 next 拉取

```blood
let it = Adjusted { scores: move scores, pos: 0 }
while it.next() is .Some(value) {
    if value >= 90 { break }
}
```

`Adjusted` 的实现同时负责筛选与转换。也可以写成 `for value in it`，见[测试](lazy_tests.blood)。如果全程序只有这一处短路查询，直接写一个带 `break` 的循环通常更短。

### Rust · Iterator 适配器

```rust
let first = scores.iter().copied()
    .filter(|&x| x >= 60)
    .map(|x| x + 5)
    .find(|&x| x >= 90);
```

`filter` 和 `map` 在这里返回新的迭代器，`find` 才逐项请求结果。`copied()` 逐项取出可复制的分数。若先用 `collect::<Vec<_>>()` 收集所有调整后的分数，再调用 `into_iter().find(...)`，查找就无法省去前面的计算。对照程序用 `inspect` 记录原始输入被读取了几次。

### Java · 顺序 IntStream

```java
var first = Arrays.stream(scores)
    .filter(x -> x >= 60)
    .map(x -> x + 5)
    .filter(x -> x >= 90)
    .findFirst();
```

`findFirst()` 启动遍历，返回 `OptionalInt`。这个顺序流没有排序等需要缓存输入的操作。换成 `toArray()` 收集全量结果，再查找就不能省掉后面的计算。流被终止操作消费后，再次查询需要新建流。

### JavaScript · Array 和 Generator 都试一次

```javascript
const first = scores.filter(x => x >= 60)
                    .map(x => x + 5)
                    .find(x => x >= 90);

for (const x of adjusted(scores)) {
  if (x >= 90) break;
}
```

上面的普通 Array 方法会产生两个新数组。下面的生成器可以在第二次产出后停止。能否按需求值取决于所用 API，光看方法名 `map` 或 `filter` 判断不出来。

### 四版一起跑

[Blood](main.blood) · [Rust](compare/lazy.rs) · [Java](compare/Lazy.java) · [JavaScript](compare/lazy.mjs)

```sh
./compare/run.sh
```

需要 JDK 17+、支持 2021 edition 的 Rust，以及 Node.js（本机用 Node 24 验证）。脚本会在临时目录编译，逐行对比四版输出。只想跑 Blood 可以执行 `blood run --release -- compare`。

四版都做两项检查。先对比五条数据的立即求值与按需读取，再用一百万条数据核对首次命中位置和总和。

```text
百万项：首次达标读了 86 项，全量求和 33800000
```

为什么是 86？输入是 0 到 99 重复一万次。原始 85 加上 5 正好是 90，从 0 数到 85 一共 86 个数。找第一个答案就能跳过剩下的 999,914 项。如果要总分，后面的分数就不能省了。

## 6. 所有数据都得读，循环融合还有什么用？

把问题换成“所有及格分数加 5 后，总和是多少”。这次不能短路。我们只需要一个数字，没必要为中间结果准备两个向量。

### 写法 A · 先存再算

```blood
let passed = scores.filter { x => x >= 60 }
let adjusted = passed.map { x => x + 5 }
let total = adjusted.fold(0, { acc, x => acc + x })
```

`fold` 从 0 开始，把每个新分数加到累计值里。`filter` 检查一百万项，`map` 和 `fold` 各处理四十万项。若后面还要展示这两张列表，保留中间结果可能有用。

### 写法 B · 让游标逐项产出

```blood
let total: u64 = 0
while it.next() is .Some(value) { total += value }
```

和查找任务复用相同的 `Adjusted`。只把当前结果交给累加器。基准里的 `sum_cursor` 每次先把 `pos` 设回 0，保证每轮都从头算到尾。

### 写法 C · 把三个操作放进一个 for

```blood
let total: u64 = 0
for x in scores {
    if x >= 60 { total += x + 5 }
}
```

手写循环里已经能看见 `filter`、`map`、`fold` 的分工。判断、加分和累加在一次遍历中完成，这就是**循环融合**。它既不需要创建迭代器对象，也不要求生成器语法。

### 写法 D · 标准库的融合函数

```blood
let total = std.iter.filter_map_fold<u64, u64, u64>(
    scores.view_of(), 0,
    { x => x >= 60 },
    { x => x + 5 },
    { move acc, move x => acc + x },
)
```

三个类型参数依次对应输入、转换结果和累加器。`view_of()` 借用原向量的切片。三个闭包分别筛选、转换、累加，内部仍然只遍历一遍。

在 0.0.23 的 `blood show std.iter.filter_map_fold` 源码注释中，这个函数被标记为临时保留。适合拿来理解原理。若希望代码容易随版本迁移，手写循环也是很好的选择。

## 7. 一百万条，究竟多花了多少时间和内存？

```sh
blood run --release -- bench
```

这里的 `bench` 是本章程序接收的参数。对照[四种实现](sums.blood)和[测量代码](benchmark.blood)一起读。**四种语言用于核对行为，下面测量的是同一版本 Blood 的四种写法。** 这样能使用同一套分配计数器，避免把 JVM、Node 和原生程序各自的内存统计混为一谈。

### 先验算

每 100 项中有 40 项及格，原始成绩从 60 到 99。加分后是 65 到 104。每组总和为 `(65 + 104) × 40 ÷ 2 = 3380`。一万组应得 **33,800,000**。每次调用都会检查总和，防止某个方案少算了一部分。

### 本机实测

macOS 15.7.4、arm64、Blood 0.0.23。对同一个 Release 可执行文件连续运行三次。下表每个耗时都是当次运行中 20 次测量的中位数，换算成毫秒后保留三位小数。分配列是**每次完整求和**的新增值。

| 实现 | 第一次 ms | 第二次 ms | 第三次 ms | 堆分配次数 | 累计分配字节 |
|---|---:|---:|---:|---:|---:|
| `chain` 两个中间向量 | 1.096 | 0.877 | 0.902 | 2 | 11,200,016 |
| `cursor` 自定义迭代器 | 0.503 | 0.412 | 0.435 | 0 | 0 |
| `loop` 手写一次循环 | 0.673 | 0.547 | 0.563 | 0 | 0 |
| `fused` 标准库融合函数 | 0.683 | 0.548 | 0.553 | 0 | 0 |

这三次里，游标用时约为链式写法的一半，手写循环和融合函数非常接近。数据分布、编译器优化、机器负载都可能改变排名。这组实验可以证明本次运行省掉了中间向量的堆分配，不能推出任意场景下迭代器一定更快。

### 为什么是约 11.2 MB，而非 6.4 MB？

虽然只有四十万项及格，但 `Vec.filter` 在开始时还不知道最终会留下多少项。0.0.23 的实现按**原输入长度**预留容量。

| 向量 | 实际元素数 | 预留的元素容量对应的字节数 |
|---|---:|---:|
| `passed` | 400,000 | 1,000,000 × 8 = 8,000,000 |
| `adjusted` | 400,000 | 400,000 × 8 = 3,200,000 |

两个请求合计 11,200,000 字节，运行时计数器实测比这多 16 字节。表中保留实测值。若按两个向量的有效长度相加，就会低估按容量申请的空间。可以执行 `blood show std.Vec.filter std.Vec.map`，查看两个 `with_capacity` 调用。

### 计时范围与局限

1. 同一个 `Vec<u64>` 在计时前生成一次，四个方案读取相同数据。输入元素本身约占 8 MB，不计入新增分配。输出 0 字节也不代表程序完全不占内存。
2. 每个方案先预热 4 次，再测 20 次。每轮轮换起始方案，避免某种写法总排在第一位。结果用 `black_box()` 消费，计时结束后再校验总和。
3. `std.perf.now_ns()` 测经过时间。`median_ns` 除以一百万得到毫秒。编译、生成数据、排序统计和打印都不计入这段时间。
4. `heap_allocs()` 和 `heap_bytes()` 取当前线程调用前后的差值，测量本次新增堆分配次数和累计字节。已释放的分配也算在内。它们不能告诉你进程峰值内存或操作系统实际驻留了多少页。
5. 分数按固定周期重复，适合复现实验。真实业务可以把 `million()` 换成自己的输入，记得同时调整总和断言和首次命中位置。

## 8. 下一次写代码，怎么选？

| 你要什么 | 可以先试 |
|---|---|
| 最终确实要保存新列表 | `Vec.filter` 或 `Vec.map` |
| 只想知道有没有、第一条在哪 | `any`、`find` 或带 `break` 的循环，尽量把判断放进同一次遍历 |
| 汇总成一个数字 | 一次 `for` 循环 |
| 多个调用者按不同速度取值，需要暂停后继续 | 保存游标状态，实现 `std.Iter` |

### 课后练习

1. **只改停止条件。** 在 `demo` 里把两处达标线从 90 改成 105。运行 `blood run`，两条路线都应读五项。思考此时按需读取还节省了什么。
2. **自己当一次生成器。** 在 JavaScript 里手动调用四次 `next()`。依次应得到 65、90、95、105。第五次检查 `done`。再给 Blood 补一条相同的耗尽测试。
3. **不分配中间集合。** 写一个只用一次循环的 `first_adjusted`，返回 `Option<u64>`。输入 `[55, 60, 85, 100]` 应得到 `.Some(90)`，输入 `[55, 60]` 应得到 `.None`。
4. **改一下数据分布。** 只调换 `million()` 生成每组分数的顺序，从 99 倒数到 0。总和不变，首项就会命中。把 `compare_million` 里预期读取次数改成 1，用 `blood run --release -- compare` 和 `blood run --release -- bench` 分别观察短路位置与全量耗时。要跑跨语言脚本，还需同步修改另外三版的输入。

最后用一句话回答开头的问题。只找第一项时，把判断放到按需读取的路径上；必须处理全部数据时，看看中间结果有没有必要保存。
