# 12 · 从 Rust 的双竖线到 Blood 的尾随闭包

[课程目录](../README.md) · [上一章](../11-ownership/) · [成绩报告](main.blood) · [执行顺序](trace.blood) · [九个测试](closures_tests.blood) · [Java](compare/Scores.java) · [Rust](compare/scores.rs) · [下一章](../13-lazy/)

五个分数依次是 55、60、85、90、100。第二个分数已经及格。如果先 `map` 再问“有人及格吗”，后面三个分数还会经过 `map` 吗？

先猜一个答案，再跑下面的程序。这个问题能把闭包、变量捕获和集合的执行顺序串起来。

## 1. 运行成绩报告

在本章目录执行。已设置 `b` 快捷命令时，可以用 `b` 代替 `blood`。

```sh
blood run
blood test
blood run -- trace
```

第一条命令输出成绩报告。最后一条打印闭包的调用顺序，第 7 节会逐步解读。

```text
及格：60 分、85 分、90 分、100 分
有人达到 90 分：true
未及格人数：1
两次加分后：89
首个及格分（缺省 0）：60
```

本章只用 Blood 标准库。若装有 JDK 17+ 和支持 2021 edition 的 Rust 工具链，再运行 `./compare/run.sh`。脚本会编译三版程序，逐行比较成绩报告，再分别输出三条执行记录。Java 和 Rust 源码都能独立阅读。

下文片段按教学顺序摘录。函数声明放在文件顶层，调用示例放在函数或测试体内。完整可运行的版本见 [main.blood](main.blood)。

## 2. 闭包的参数写在哪里？

从一条判断开始。这里的 `score` 是每次调用收到的参数，`pass` 来自外层函数。

```blood
let pass: u64 = 60
let passed = scores.filter { score => score >= pass }
```

`filter` 负责遍历，`{ score => score >= pass }` 负责回答当前分数是否要留下。它能使用定义处的 `pass`，所以换一条及格线就能复用同一段逻辑。把一段可调用的代码连同它用到的外部环境放在一起，就得到了闭包。

| 用途 | Java Lambda | Rust 闭包 | Blood 闭包 |
|---|---|---|---|
| 不接收参数，返回 0 | `() -> 0` | `\|\| 0` | `{ => 0 }` |
| 接收一个分数 | `s -> s + 2` | `\|s\| s + 2` | `{ s => s + 2 }` |
| 接收两个数 | `(a, b) -> a + b` | `\|a, b\| a + b` | `{ a, b => a + b }` |

Rust 的两根竖线围住参数列表，`||` 中间没有参数。Blood 用 `=>` 分隔参数和主体，省略参数就写 `{ => 0 }`。0.0.22 仍能解析一部分旧式竖线写法，本章统一用大括号。

要写多行时，最后的表达式决定这次调用的结果。下面先记录一次访问，再返回布尔值。

```blood
let calls: u64 = 0
let found = scores.any { score =>
    calls += 1
    score >= 60
}
```

读到这里可以先想一想，结束时 `calls` 是 2 还是 5？这个问题与是否提前结束遍历有关。

## 3. 高阶函数决定什么时候调用规则

一个函数如果接收另一个函数作为参数，就属于高阶函数。`filter`、`map`、`any`、`count` 都是现成例子。我们先自己写一个更小的。

```blood
priv fn twice(score: u64, rule: u64 -> u64) -> u64 {
    rule(rule(score))
}

let bonus: u64 = 2
let adjusted = twice(85) { score => score + bonus }
```

把 `twice` 的声明从里往外读。

- `rule: u64 -> u64` 描述传进来的规则。它接收一个分数并返回一个分数。
- 最右边的 `-> u64` 描述 `twice` 自己的返回值。
- `rule(rule(score))` 先算 `85 + 2 = 87`，再把 87 交给同一条规则，得到 89。

换成 `twice(2) { x => x * 3 }` 就得到 18。两次调用的顺序没变，计算规则变了。对照 Java 和 Rust 源码时，可以先找这两个函数。

```java
static int twice(int score, IntUnaryOperator rule) {
    return rule.applyAsInt(rule.applyAsInt(score));
}
```

```rust
fn twice(score: u64, mut rule: impl FnMut(u64) -> u64) -> u64 {
    let first = rule(score);
    rule(first)
}
```

Java 的 `IntUnaryOperator` 表示输入和输出都是 `int`。Rust 这里接受 `FnMut`，可以重复调用，也允许闭包修改捕获的状态。仅保证能调用一次的 `FnOnce` 不足以实现 `twice`。三版用了各语言常见的数值类型，本例只比较这些小整数的运算。

### 速查闭包类型

| Blood 形参类型 | 含义 | Java 中接近的接口 | Rust 中的一种写法 |
|---|---|---|---|
| `u64 -> bool` | 判断分数 | `IntPredicate` | `impl Fn(u64) -> bool` |
| `u64 -> u64` | 转换分数 | `IntUnaryOperator` | `impl FnMut(u64) -> u64` |
| `() -> u64` | 按需产生一个值 | `IntSupplier` | `impl FnOnce() -> u64` |
| `(u64, u64) -> u64` | 合并两个数 | `IntBinaryOperator` | `impl Fn(u64, u64) -> u64` |

这里按用途类比。Rust 用哪个闭包特征，还要看调用次数与如何使用捕获值。Blood 闭包的普通参数默认只读借用，`(mut T) -> R` 和 `(move T) -> R` 还可以表达对传入参数的不同要求。这些标记修饰的是参数，别与捕获外部变量混淆。

## 4. 尾随闭包怎么写？

当最后一个实参是闭包，可以把它移到右括号外面，和调用放在同一行。这两行会得到相同的结果。

```blood
let a = twice(85, { score => score + 2 })
let b = twice(85) { score => score + 2 }
```

当只有一个带参数名的闭包实参时，连空括号也能省掉。

```blood
let a = scores.filter({ score => score >= 60 })
let b = scores.filter { score => score >= 60 }
```

### 零参数闭包和普通代码块

第 10 章的 `??` 会在左边缺失时才计算右侧。用它写一个只在空列表上调用默认规则的函数。

```blood
priv fn first_or(scores: Vec<u64>, fallback: () -> u64) -> u64 {
    scores.get_cloned(0) ?? fallback()
}

let a = first_or(scores, { => 0 })
let b = first_or(scores) { 0 }
```

把闭包放在括号里时，`{ => 0 }` 表示一个待调用的规则；`{ 0 }` 是普通代码块，求值后得到数字。使用尾随写法 `first_or(scores) { 0 }` 时，调用形式提供了上下文。Java 对应 `firstOr(scores, () -> 0)`，Rust 对应 `first_or(&scores, || 0)`。

想验证它真的按需调用，可以读测试 `fallback runs only on empty input`。首个分数是 0 时，程序应该返回这个 0，默认规则的执行次数也应该是 0。

### 两个容易写错的地方

1. **条件中的括号**。在 `if`、`while`、`match`、`for` 的头部，将闭包放回调用括号内，或把整个调用括起来，否则编译器容易把大括号当成控制流的主体。下面的两个条件都在问“有人达到 90 分吗”。
2. **局部变量**。Blood 0.0.22 要求把闭包字面量直接传给调用方。不能像 Rust 或 Java 那样写 `let add = { x => x + 2 }` 再传递这个变量。遇到 `unsupported closure` 时，先试试 `twice(85) { x => x + 2 }`。多处共用的逻辑也可以提取为具名函数。

```blood
if scores.any({ x => x >= 90 }) { assert scores.len() > 0 }
if (scores.any { x => x >= 90 }) { assert scores.len() > 0 }
```

## 5. 变量捕获 · 闭包从哪里得到额外的数据？

```blood
let pass: u64 = 60
let passed = scores.filter { score => score >= pass }
```

`score` 是调用者 `filter` 每轮提供的参数。`pass` 在闭包外面已经存在，闭包直接读取它，这就是捕获。`filter` 无需知道“及格线”这个业务概念，只需要知道回调能返回布尔值。

再回到第 2 节的 `calls += 1`。在本例同步执行的 `Vec.any` 中，闭包会修改外部计数器，调用结束后能直接观察到修改。对照第 11 章，这里要同时考虑两个不同的问题：闭包如何访问传进来的元素，闭包如何使用外部变量。

| 场景 | Blood 0.0.22 | Java Lambda | Rust 闭包 |
|---|---|---|---|
| 读取外部及格线 | 直接引用 `pass` | 捕获的局部变量要是 `final` 或事实不可变 | 通常推断为共享借用 |
| 统计访问次数 | 本例的同步闭包可以修改 `calls` | 不能直接对捕获的局部 `int` 写 `calls++`，可以对捕获对象调用方法 | 可以可变借用计数器，需要调用者接受这种闭包 |
| 稍后再调用 | 闭包字面量直接作参数，不可存入局部变量或字段 | 可存为函数式接口实例 | 可绑定到局部变量，返回时可用 `impl Fn…` 等类型 |

不要把计数器当成完成业务统计的必要手段。这里用它观察回调执行次数。真正要算及格人数，直接写 `scores.count { score => score >= pass }` 更清楚。

## 6. 四个集合操作，四种不同的问题

| 问题 | Blood | Java Stream | Rust Iterator |
|---|---|---|---|
| 每个分数变成什么？ | `map { … }` | `map(…)` | `map(…)` |
| 哪些分数要保留？ | `filter { … }` | `filter(…)` | `filter(…)` |
| 有一个符合吗？ | `any { … }` | `anyMatch(…)` | `any(…)` |
| 有几个符合？ | `count { … }` | `filter(…).count()` | `filter(…).count()` |

### filter 保留元素，map 改变元素

```blood
let passed = scores.filter { score => score >= pass }
let labels = passed.map { score => "$score 分" }
```

第一行从 `Vec<u64>` 得到另一个 `Vec<u64>`，结果是 `[60, 85, 90, 100]`。第二行得到 `Vec<str>`，每一项都变成了带单位的文本。两种操作都保留顺序，重复分数仍会出现。

Blood 0.0.22 的 `Vec.filter` 会把命中的元素克隆到新向量里，原列表还可以继续使用。如果元素是第 11 章带姓名的 Student，复制成本就值得留意。`Vec.map` 也创建新向量，其中保存每次调用的返回值。下面写成一行仍会先构造中间向量。

```blood
let labels = scores.filter { s => s >= pass }.map { s => "$s 分" }
```

Java 顺序流和 Rust 迭代器可以把这两步放在同一条处理链上，最后收集结果。

```java
var labels = scores.stream()
    .filter(s -> s >= pass)
    .map(s -> s + " 分")
    .toList();
```

```rust
let labels: Vec<String> = scores.iter().copied()
    .filter(|&s| s >= pass)
    .map(|s| format!("{s} 分"))
    .collect();
```

Rust 里的 `|&s|` 为什么多了一个 `&`？`iter()` 产生 `&u64`，`copied()` 将迭代项变为 `u64`。`filter` 要借用当前项来判断是否保留，谓词拿到 `&u64`，所以用 `|&s|` 解构。紧随其后的 `map` 直接接收通过筛选的 `u64`，写 `|s|` 就够了。

### any 找到一个就停，count 需要知道总数

```blood
let excellent = scores.any { score => score >= 90 }
let failed = scores.count { score => score < pass }
```

对 `[55, 60, 85, 90, 100]` 而言，`any` 在第 4 个分数 90 处就能回答 `true`。若条件改成 `>= 60`，它只看两项。`count` 为了知道未及格人数，需要检查全部五项，最后返回 `u64` 类型的 1。空集合上 `any` 得到 `false`，`count` 得到 0。

如果只要人数，优先选 `count`。写 `scores.filter { … }.len()` 也能算出答案，却先复制了一批可能立刻丢弃的元素。Java 和 Rust 的 `count()` 没有谓词参数，所以先写 `filter`，再统计剩余元素。

## 7. 动手观察 · 为什么三版程序做的工作量不同？

打开 [trace.blood](trace.blood)。`map` 原样返回分数，并记下 `M` 和当前分数。然后程序记下一个竖线 `|`，最后用 `any` 检查是否及格，每次判断记下 `A` 和当前分数。这里的竖线只标记两个语句之间的位置。

运行 `./compare/run.sh` 时，三版成绩报告应完全相同，执行记录则能看出差异。本机使用顺序流得到以下输出。

```text
Blood   M55 M60 M85 M90 M100 | A55 A60 => true
Java    | M55 A55 M60 A60 => true
Rust    | M55 A55 M60 A60 => true
```

- **Blood** 的 `Vec.map` 返回时，五个元素已经全部计算完毕。`any` 确实只读了两项，但它无法省下前一步已经做完的工作。
- **Java** 在竖线之前只建立了流。终止操作 `anyMatch` 启动遍历，第二个元素匹配后就可以停止。本例用顺序流观察执行顺序，不要依赖流中间操作的副作用来实现业务逻辑。
- **Rust** 的 `map` 返回惰性迭代器。`any` 按需拉取元素，得到 60 后停止。若先 `collect` 成向量，就会提前做完映射。

如果映射只是为判断服务，可以把计算放进 Blood 的 `any` 里。例如“每人加 2 分后是否有人及格”可以写作 `scores.any { score => score + 2 >= pass }`，这样命中之后就不会再做加分计算。这里的分数范围为 0 到 100。

要核对标准库实际做了什么，可以在本章执行以下命令。重点找 `map` 的 `push`、`filter` 的 `clone`、`any` 的 `break true` 和 `count` 的累加。

```sh
blood show std.Vec.map std.Vec.filter
blood show std.Vec.any std.Vec.count
blood guide language
```

## 8. 课后练习

1. **分清参数与捕获**。把 `pass` 改为 85。预测成绩报告里哪些行会改变。及格名单应从 85 开始，未及格人数为 2，两次加分仍得到 89。再给 `twice` 换一条“每次乘 2”的规则，输入 3 应得到 12。
2. **比较调用次数**。将 `trace` 的条件改成 `score >= 101`。预测这次会出现几个 M 和几个 A，然后运行 `blood run -- trace`。补一条全部未命中的测试，并同步更新原有的顺序断言。
3. **省掉一个中间向量**。先用 `map` 再用 `any` 判断“加 2 分后是否有人及格”，再改成只用一次 `any`。对 `[58, 59, 100]` 和及格线 60，两种写法都应得到 `true`，加分计算应分别执行 3 次和 1 次。
4. **双参数闭包**。参照测试文件中的排序例子，用 `sorted.sort_by { a, b => a.cmp(b) }` 将成绩副本升序排列。输入 `[70, 90, 80]`，检查结果是 `[70, 80, 90]`，原列表仍从 70、90 开始。
