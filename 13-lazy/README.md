# 13 · 用迭代器找第一个达标的分数

[目录](../README.md#已有章节) · [上一章](../12-closures/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../14-threads/)

在[第 12 章](../12-closures/)我们通过 `trace` 实验亲眼看到，Blood 的 `Vec.filter` 和 `Vec.map` 都是“立即求值”——每调一次就会把整份新列表建出来。这一章咱们换个思路，自己从零实现一个**惰性迭代器**：假设要给及格的成绩各加 5 分（不封顶），找出加分后第一个达到 90 的成绩——面对 `[55, 60, 85, 90, 100]` 这组数据，其实看到 `85` 就已经找到答案了，后面的分数根本不用算！顺便我们还会把一百万条成绩放进“链式向量”、“自定义迭代器”、“手写 `for` 循环”和“标准库融合函数”四种写法里，用真实基准测一测耗时和堆内存分配差距。

## 先看成品效果

```text
原始分数    55    60    85    90    100
加分后      跳过  65    90    95    105
```

跑通程序后，默认模式会直接对比“立即求值（`filter` + `map` + `find`）”和“自定义迭代器按需拉取（`Adjusted.next`）”各自检查了多少个原始分数：

```text
立即求值：读了 5 项，首个达标值 90
创建迭代器：读了 0 项
next → 65，已读 2 项
next → 90，已读 3 项
```

这里有两股力量在配合：`find` 或 `break` 一命中就刹车，这叫**短路**；而把筛选和加分拖到调用 `next()` 时才现算，这叫**惰性求值**。

| 术语 | 到底干了什么 |
|---|---|
| 立即求值 | `Vec.map` 刚一返回，输出向量里就已经躺着全部算好的结果 |
| 惰性求值 | 造迭代器时只把规则和游标记下来，等谁要下一项时才现算 |
| 短路 | `find`、`any` 或 `break` 一旦确定答案就立刻收工 |
| 循环融合 | 把筛选、转换、累加塞进同一次遍历里，连中间集合都不用建 |

如果切到百万项对比模式或基准模式（`blood run --release -- compare` / `blood run --release -- bench`），还能看到一百万条成绩的短路读取次数和四种求和写法的实测耗时。想先体验成品，可以在 `solution/` 里运行：

```sh
cd 13-lazy/solution
blood run
blood run --release -- compare
blood run --release -- bench
```

看完记得回到 `13-lazy/`，我们从 `starter/` 起步，分 3 步把迭代器和四种求和写法亲手实现出来。

---

## 准备工作：认识目录结构并确认起点

打开 [starter/](starter/) 目录，里面已经放好了五个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson13`、入口 `lesson13.main` 和工具链版本 `0.0.23`。
- [starter/main.blood](starter/main.blood)：主文件，**已经提前为你保留好了 `Adjusted` 结构体定义和 `main()` 模式分发器（按命令行参数调度 `demo`、`compare`、`bench`）**，留出了 Step 1 和 Step 3 的 `TODO`。
- [starter/sums.blood](starter/sums.blood)：求和算法对比模块，留出了 Step 2 要实现的四个求和函数骨架：`sum_chain`、`sum_cursor`、`sum_loop`、`sum_fused`。
- [starter/benchmark.blood](starter/benchmark.blood)：**已经完整保留好的百万项基准框架**（包含预热、轮换顺序、`std.perf` 计时与堆分配统计），你不用重写它。
- [starter/lazy_tests.blood](starter/lazy_tests.blood)：独立测试文件，包含分步测试（Step 1 测试 `Adjusted` 迭代器行为，Step 2 测试四种求和函数在边界和大周期输入下的一致性）。

此外，章根目录还有 [compare/](compare/) 目录，放着 [Lazy.java](compare/Lazy.java)、[lazy.rs](compare/lazy.rs)、[lazy.mjs](compare/lazy.mjs) 以及四语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 13-lazy/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 `step1` 和 `step2` 分步测试。

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `main.blood` 为 `Adjusted` 实现 `std.Iter<u64>`

在终端跑一遍 `blood show std.Iter`，就能看到标准库迭代器 trait 的定义：

```rust
pub trait std.Iter<T> {
    fn next(mut s: Self) -> Option<T> from {}
}
```

短短一行签名用上了三个关键点：`mut s` 允许在取值时推进游标；返回 `Option<T>`（我们在[第 10 章](../10-option-result/)系统学过）用 `.Some(value)` 吐出下一项、耗尽时返回 `.None`；`from {}` 是返回值的借用来源约束，表示本例产出的是独立的值 `u64`（写在 trait 声明里，具体 `impl` 时不用重复写）。

顺便一提：标准库自带的 `std.iter.range(0, 1000000000)` 也是惰性的，只存了“当前走到哪”和“终点在哪”两个数字，但 Blood 0.0.23 目前尚未给它挂上 `.filter { ... }` / `.map { ... }` 链式适配器方法，所以这一步我们直接为 `Adjusted` 实现定制 `next`。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，在保留的 `Adjusted` 结构体下方找到 `// TODO(Step 1)` 位置。

### 写什么

实现 `std.Iter<u64> for Adjusted`：

```rust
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

### 为什么这样写

1. **游标递增必须在判断之前**：不管当前分数及不及格，`it.pos += 1` 都必须立刻往前挪一格；要是手滑只在及格分支里递增，碰到第一个 `55` 就会死循环！
2. **用 `move scores` 零拷贝进场**：`Adjusted` 构造时写 `Adjusted { scores: move scores, pos: 0 }`（[第 11 章](../11-ownership/)学过的 `move` 语义），把原向量所有权直接交给游标，一百万个数字零拷贝进场。当然，原始输入本身占着的内存还在，省下的是派生出来的中间列表空间。
3. **支持 `while it.next() is .Some(value)` 也支持 `for n in it`**：只要实现了 `std.Iter<u64>`，不仅能手动调用 `it.next()` 拉取并随时 `break`，还能直接用 `for value in it` 遍历（`lazy_tests.blood` 里也测试了这两种用法）。

| 时刻 | 这次扫了谁 | `next()` 返回 | 下次从哪下标接着扫 |
|---|---|---|---:|
| 刚创建 | 谁也没看 | 还没调用 | 0 |
| 第 1 次 `next()` | 55、60 | `.Some(65)` | 2 |
| 第 2 次 `next()` | 85 | `.Some(90)` | 3 |
| 要是再调一次 | 90 | `.Some(95)` | 4 |

### 怎么验证

在 `13-lazy/starter` 目录下运行第 1 步的测试：

```sh
blood test --tag step1
```

预期 `step1` 下的所有测试全部通过（验证跳过不及格分数后正确推进 `pos`、耗尽后持续返回 `.None`，以及 `for n in it` 正常累加）。

---

## Step 2：在 `sums.blood` 实现四种求和写法

把题目换成“所有及格分数加 5 后的总和是多少”。这次没法短路，一百万项都得看；不过既然最后只要一个数字，实在没必要在半路造出占地方的中间向量。我们在 `sums.blood` 里把四种写法全部实现出来，好在下一步用 `bench` 同台比较。

### 改哪里

打开 [starter/sums.blood](starter/sums.blood)，找到带 `// TODO(Step 2)` 注释的四个函数：`sum_chain`、`sum_cursor`、`sum_loop`、`sum_fused`。

### 写什么

补全这四个函数：

```rust
// 题目：将所有及格分数加 5，求和。输入为 0 到 100 的整数。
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

### 为什么这样写

1. **写法 A（`sum_chain` · 先存再算）**：`filter` 扫一百万项造出 `passed`，`map` 扫四十万项造出 `adjusted`，最后 `fold` 从 `0` 起步累加。除非后续真要复用这两份列表，否则会平白申请两笔大内存。
2. **写法 B（`sum_cursor` · 让游标逐项产出）**：复用 Step 1 写好的 `Adjusted`，吐一个加一个，零额外向量分配。注意开头必须写 `it.pos = 0` 重置游标，这样基准测试里每一轮才会从头扫到尾（`compare_million` 里也会利用这一点继续算全量总和）。
3. **写法 C（`sum_loop` · 循环融合）**：把 `filter`、`map`、`fold` 揉进同一个 `for` 循环里——不建中间向量，也不用写迭代器结构体，简单直白往往最稳妥。
4. **写法 D（`sum_fused` · 标准库融合函数）**：`std.iter.filter_map_fold` 的三个类型参数依次是输入元素、转换后元素、累加器。`scores.view_of()` 借来只读切片，三个闭包完成过滤、加分、累加，同样只遍历一遍。小提醒：用 `blood show std.iter.filter_map_fold` 能看到 0.0.23 源码注释里标了它是临时保留函数，写业务代码时如果担心以后版本变动，手写写法 C 更踏实。

### 怎么验证

运行第 2 步的测试：

```sh
blood test --tag step2
```

预期 `step2` 下的全部测试通过（覆盖空输入、全不及格、不封顶加分，以及一个 0..99 周期求和等于 `3380` 的校验）。

---

## Step 3：在 `main.blood` 实现 `demo` 和 `compare_million`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `demo` 和 `compare_million` 函数（`main()` 调度器已经帮你写好）。

### 写什么

补全 `demo` 和 `compare_million`：

```rust
priv fn demo() needs { std.sys.Stdio } fails { std.sys.IoError, std.NotFound } {
    let scores: Vec<u64> = [55, 60, 85, 90, 100]

    let reads: u64 = 0
    let passed = scores.filter { x =>
        reads += 1
        x >= 60
    }
    let adjusted = passed.map { x => x + 5 }
    let eager = adjusted.find { x => x >= 90 }
    std.sys.Stdio.write_out("立即求值：读了 $reads 项，首个达标值 ${eager.get()?}\n")?

    let it = Adjusted { scores: move scores, pos: 0 }
    std.sys.Stdio.write_out("创建迭代器：读了 ${it.pos} 项\n")?
    while it.next() is .Some(value) {
        std.sys.Stdio.write_out("next → $value，已读 ${it.pos} 项\n")?
        if value >= 90 { break }
    }
}
```

以及 `compare_million`：

```rust
// 四种语言用相同的输入核对短路位置与全量求和。此处不计时。
priv fn compare_million() needs { std.sys.Stdio } fails { std.sys.IoError } {
    let it = Adjusted { scores: million(), pos: 0 }
    while it.next() is .Some(value) {
        if value >= 90 { break }
    }
    let reads = it.pos
    let total = sum_cursor(mut it)
    assert reads == 86 && total == 33800000
    std.sys.Stdio.write_out("百万项：首次达标读了 $reads 项，全量求和 $total\n")?
}
```

### 为什么这样写

1. **为什么统计“读了几项”看的是原始分数个数**：在 `demo` 的立即求值路线里，虽然 `find` 只看了 2 个加分后的元素就返回了 `.Some(90)`，但前面 `filter` 早已把 5 个原始分数全部读过一遍（`reads == 5`）；而换成 `Adjusted` 后，创建时 `it.pos == 0`，调第 1 次 `next()` 读了 `55` 和 `60`（`it.pos == 2`），调第 2 次 `next()` 读到 `85` 变成 `90`（`it.pos == 3`）就 `break` 停住了。
2. **为什么百万项首次达标恰好读了 86 项**：`million()` 把 `0` 到 `99` 循环一万遍；原始值 `85` 加 `5` 正好等于 `90`，从 `0` 数到 `85` 不多不少正好 `86` 个！单找第一个达标者，直接跳过了后面 999,914 项；可随后调用 `sum_cursor(mut it)` 算总分，就会把 `pos` 重置为 `0` 并算出全量总和 `33800000`。

### 怎么验证

依次运行默认模式和对比模式：

```sh
blood check
blood run
blood run --release -- compare
```

预期分别看到 5 项演示输出以及：

```text
百万项：首次达标读了 86 项，全量求和 33800000
```

---

## 百万条成绩的耗时和内存

现在在 `13-lazy/starter` 里运行自带的基准模式，对照 [sums.blood](starter/sums.blood) 和 [benchmark.blood](starter/benchmark.blood) 观察实测数据：

```sh
blood run --release -- bench
```

**注意**：跨语言脚本只用来核对结果一致，这里对比的是同一版 Blood 下的四种写法——用同一把堆分配尺子来量，才不会把 JVM、V8 和原生程序的内存账混成一锅粥。

### 先心算一遍标准答案

每 100 项里有 `60` 到 `99` 这 40 项及格，加 5 分后变成 `65` 到 `104`，一组总和是 `(65 + 104) × 40 ÷ 2 = 3380`。乘以一万组，标准答案稳稳是 **33,800,000**。每次跑完 `measure` 都会校验总和，不让任何优化漏算一分钱。

### 本机实测参考

测试环境：macOS 15.7.4、arm64、Blood 0.0.23。对同一个 Release 编译产物连续跑三次，下表耗时都是当次 20 轮测量的中位数（换算成毫秒保留三位小数）；分配列统计的是**每次完整求和**多出来的堆分配：

| 实现 | 第一次 ms | 第二次 ms | 第三次 ms | 堆分配次数 | 累计分配字节 |
|---|---:|---:|---:|---:|---:|
| `chain` 两个中间向量 | 1.096 | 0.877 | 0.902 | 2 | 11,200,016 |
| `cursor` 自定义迭代器 | 0.503 | 0.412 | 0.435 | 0 | 0 |
| `loop` 手写一次循环 | 0.673 | 0.547 | 0.563 | 0 | 0 |
| `fused` 标准库融合函数 | 0.683 | 0.548 | 0.553 | 0 | 0 |

这三次测下来，自定义游标耗时差不多只有链式写法的一半，手写循环和融合函数几乎打成平手。不过换批数据、换个机器负载或编译器优化策略，排名都可能微调；这组数据能实打实证明“省掉了中间向量的堆分配”，但可别武断得出“迭代器永远比手写循环快”。

### 为什么是约 11.2 MB，而不是 6.4 MB？

明明只有 40 万项及格，按每个 `u64` 占 8 字节算，两个向量加起来不该是 6.4 MB 吗？翻一下 `blood show std.Vec.filter std.Vec.map` 就真相大白了：`Vec.filter` 刚起步时根本不知道最后能筛出几项，在 0.0.23 里直接按**原输入长度**预留了容量！

| 向量 | 实际装进去的元素 | 按预留容量算出来的字节数 |
|---|---:|---:|
| `passed` | 400,000 | 1,000,000 × 8 = 8,000,000 |
| `adjusted` | 400,000 | 400,000 × 8 = 3,200,000 |

两笔加一块正好 11,200,000 字节（运行时计数器实测多了 16 字节元数据开销，表里如实保留实测值）。只按有效元素个数估内存的话，很容易把这部分按最大容量申请的空间算漏了。

### 计时范围与局限

1. 百万条 `Vec<u64>` 在计时开始前就造好了，四种方案共用同一份输入。输入本身约占 8 MB，不记在新增分配里——表里的 `0 字节` 指的是“不额外申请”，不是整个程序不占内存。
2. 每个方案先预热 4 轮、正式测 20 轮，每轮轮换出场顺序避免冷热不均；结果丢进 `black_box()` 防止被编译器优化掉，计完时再核对总和。
3. 计时用的是 `std.perf.now_ns()`，中位数除以一百万转成毫秒，编译、造数据、排序和打印都不算在内。
4. `heap_allocs()` 和 `heap_bytes()` 算的是当前线程调用前后的累计增量（哪怕中途释放了也算），不能拿它当成进程峰值内存或操作系统驻留集大小。
5. 固定周期的测试数据最适合复现实验；放到真实业务里时，把 `million()` 换成你自己的数据就行（别忘了同步改掉总和断言和首次命中位置）。

---

## 最终验收

在 `13-lazy/starter` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood lint sums.blood
blood lint benchmark.blood
blood lint lazy_tests.blood
blood build
```

所有测试通过、四个 `.blood` 文件 lint 和构建全绿之后，回到 `13-lazy/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java、Rust 和 JavaScript 对照

在 `13-lazy/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 17+、Rust 2021+ 和 Node.js），它会把四版程序一起跑起来并逐行比对输出：

```sh
# 用参考答案 solution/ 与 Java、Rust、JavaScript 对照
./compare/run.sh

# 用你自己写好的 starter/ 代码与 Java、Rust、JavaScript 对照
./compare/run.sh starter
```

来看看四门语言在查找“加分后第一个达到 90 的成绩”以及 JavaScript `function*` 生成器上的核心差异：

1. **Rust · `Iterator` 适配器**：
   ```rust
   let first = scores.iter().copied()
       .filter(|&x| x >= 60)
       .map(|x| x + 5)
       .find(|&x| x >= 90);
   ```
   `filter` 和 `map` 都只是搭好惰性管道，直到 `find` 上场才逐项拉数据；只要别在半路插一个 `collect::<Vec<_>>()`，后面的元素就不会白算。
2. **Java · 顺序 `IntStream`**：
   ```java
   var first = Arrays.stream(scores)
       .filter(x -> x >= 60)
       .map(x -> x + 5)
       .filter(x -> x >= 90)
       .findFirst();
   ```
   `findFirst()` 一声令下，顺序流才往前拉，没有 `sorted` 这类全局屏障操作就能及时刹车（若先 `.toArray()` 就退化成全量计算了）；流用完一次就作废。
3. **JavaScript · `Array` 方法 vs `function*` 生成器**：
   ```javascript
   // 立即求值：一路建了两个中间数组
   const first = scores.filter(x => x >= 60)
                       .map(x => x + 5)
                       .find(x => x >= 90);

   // 惰性生成器：遇到 yield 暂停，break 时触发 return() 停止
   function* adjusted(scores) {
     for (const score of scores) {
       if (score >= 60) yield score + 5;
     }
   }
   ```

| JavaScript 生成器 | 这一章的 Blood 迭代器 |
|---|---|
| `function*` 和生成器对象 | `struct Adjusted` 配合 `impl std.Iter<u64>` |
| 运行时替你保存暂停位置和局部变量 | 自己在结构体里记下 `pos` 和输入 |
| `yield value` 交出值并暂停 | 更新游标，然后从 `next` 返回 `.Some(value)` |
| 耗尽后返回 `done: true` | 耗尽后返回 `.None` |

一句话总结：**迭代器约定“调用方怎么要下一项”，生成器则是让“实现方用顺序代码写暂停和恢复”的语法糖。**（Blood 0.0.23 目前还没有 `yield` 语法，所以自己维护 `pos` 就行。）

### 常见写法速查

| 你的目标 | 顺手优先选什么 |
|---|---|
| 确实要把新列表留下来后面用 | `Vec.filter` 或 `Vec.map` |
| 只想知道“有没有”或“第一个在哪” | `any`、`find` 或带 `break` 的 `for` 循环，尽量把转换塞进同一次遍历 |
| 汇总成单个数字或结果 | 一个干脆的 `for` 循环 |
| 多个调用方要按自己节奏拉数据、需要暂停恢复 | 自己存游标状态，实现 `std.Iter` |

---

## 课后挑战

做完主流程后，继续在 `starter/` 里挑战下面四个练习：

1. **只改停止条件**：把 `starter/main.blood` 里 `demo` 的两处达标线从 `90` 改成 `105`，再跑 `blood run`。这回两条路线都得看满 5 项——想一想，在这种情况下按需读取还帮你省下了什么？
2. **自己当一次生成器**：用 Node 跑一段脚本对 `adjusted([55, 60, 85, 90, 100])` 手动调用四次 `it.next()`，确认依次吐出 `65`、`90`、`95`、`105` 且第五次 `done` 为 `true`；然后再去 `starter/lazy_tests.blood` 核对并补充对应的耗尽测试。
3. **零中间分配的查找**：在 `starter/sums.blood` 或 `starter/main.blood` 写一个单次循环的 `first_adjusted(scores: Vec<u64>) -> Option<u64>`，在 `lazy_tests.blood` 测试输入 `[55, 60, 85, 100]` 应得 `.Some(90)`、输入 `[55, 60]` 应得 `.None`，跑 `blood test` 验证。
4. **换一换数据分布**：把 `benchmark.blood` 里 `million()` 生成每组分数的顺序颠倒一下，改成 `99 - (i % 100)`（从 `99` 倒数到 `0`）。总和依然不变，但第一项就会直接命中！把 `compare_million` 的预期读取次数改成 `1`，分别跑 `blood run --release -- compare` 和 `blood run --release -- bench` 看看短路位置和全量耗时有什么变化。（如果要跑 `./compare/run.sh starter`，记得同步改对应三门语言的输入。）
