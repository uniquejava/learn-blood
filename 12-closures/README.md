# 12 · 用闭包统计成绩

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../11-ownership/) · [下一章](../13-lazy/)

[尾随闭包](#尾随闭包) · [捕获外部变量](#捕获外部变量) · [跟踪 map 和 any 的调用顺序](#跟踪-map-和-any-的调用顺序) · [源码和练习](#源码和练习)

这一章借着打印一份成绩报告，带你认识 Blood 的闭包、尾随闭包写法和高阶函数——顺便做个小实验，看看为什么同样是 `map` 接 `any`，Blood、Java 和 Rust 跑出来的执行顺序不太一样。

## 改及格线

调用 `count` 时，它会把列表里的每个分数依次交给大括号里的判断逻辑；只要条件成立，计数就加 1：

```blood
test "change the pass mark" {
    let scores: Vec<u64> = [55, 60, 85]
    let pass: u64 = 60
    assert scores.count({ x => x >= pass }) == 2
    pass = 80
    assert scores.count({ x => x >= pass }) == 1
}
```

这里 `x` 是每次送进来的分数，而 `pass` 来自外层函数。闭包能顺手把外部变量带进来用，这就是**捕获**。及格线设成 60 时，60 和 85 都算数；等把 `pass` 改成 80，再跑一次就只剩 85 达标了。

## 打印成绩报告

在本章目录运行 `blood run`，程序会拿 `[55, 60, 85, 90, 100]` 这五个分数生成一份报告；如果加上 `trace` 参数（`blood run -- trace`），还能把每个分数经过了哪些步骤打印出来：

```text
及格：60 分、85 分、90 分、100 分
有人达到 90 分：true
未及格人数：1
两次加分后：89
首个及格分（缺省 0）：60
```

## 闭包参数

从最常见的一句筛选开始。`score` 是每轮收到的分数，`pass` 则是从外面捕获进来的及格线：

```blood
let pass: u64 = 60
let passed = scores.filter { score => score >= pass }
```

`filter` 只管遍历集合，而 `{ score => score >= pass }` 负责回答“这个分数留不留”。正因为能直接用上定义处的 `pass`，换一条及格线时同一套筛选逻辑完全不用重写。把一段可调用的代码连同它捕获的外部环境打包在一起，就是闭包。

三种语言的闭包写法放在一起对比一下：

| 我想写的回调 | Java Lambda | Rust 闭包 | Blood 闭包 |
|---|---|---|---|
| 不接参数，直接返回 0 | `() -> 0` | `\|\| 0` | `{ => 0 }` |
| 接收一个分数 | `s -> s + 2` | `\|s\| s + 2` | `{ s => s + 2 }` |
| 接收两个数 | `(a, b) -> a + b` | `\|a, b\| a + b` | `{ a, b => a + b }` |

Rust 用两根竖线包住参数（无参就是 `||`），而 Blood 用大括号配合 `=>` 分隔参数和函数体（无参写 `{ => 0 }`）。Blood 0.0.23 虽然还兼容部分旧式竖线写法，不过这一章统一采用更地道的大括号语法。

如果闭包里面要写好几行，最后那个表达式的值就是这次调用的返回值。下面一边统计检查次数，一边判断有没有及格：

```blood
let calls: u64 = 0
let found = scores.any { score =>
    calls += 1
    score >= 60
}
```

跑完后 `calls` 等于 2——因为 `any` 查到第二个分数 `60` 就立刻返回 `true` 收工了，后面三个分数连闭包的大门都没进。

## 把函数传给另一个函数

能把函数当参数收进来的函数，就是高阶函数。`filter`、`map`、`any`、`count` 都是现成的例子，我们自己也可以动手写一个迷你版：

```blood
priv fn twice(score: u64, rule: u64 -> u64) -> u64 {
    rule(rule(score))
}

let bonus: u64 = 2
let adjusted = twice(85) { score => score + bonus }
```

把 `twice` 的签名从里往外拆开看：

- `rule: u64 -> u64` 描述传进来的那条规则——收一个 `u64` 分数，还一个 `u64` 分数；
- 最外层右边的 `-> u64` 才是 `twice` 自己的返回类型；
- 函数体里 `rule(rule(score))` 先算 `85 + 2 = 87`，再把 `87` 喂给同一条规则，最终得出 `89`。

换成 `twice(2) { x => x * 3 }` 就会算成 `18`——两次调用的套路不变，变得只是传进去的算法。对照着看看 Java 和 Rust 的同款写法：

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

Java 用 `IntUnaryOperator` 表示“接收 `int` 返回 `int`”。Rust 这里要写 `FnMut`，因为 `rule` 得连续调用两次，而且闭包还可能顺手改外部状态；如果写成只能调一次的 `FnOnce`，编译器可就不让调第二遍了。（三版各自用了自己语言最顺手的整数类型，这里只对比小整数运算本身。）

### 速查闭包类型

| Blood 形参类型 | 常见用途 | Java 里最接近的接口 | Rust 里的一种写法 |
|---|---|---|---|
| `u64 -> bool` | 判断条件是否成立 | `IntPredicate` | `impl Fn(u64) -> bool` |
| `u64 -> u64` | 转换单个分数 | `IntUnaryOperator` | `impl FnMut(u64) -> u64` |
| `() -> u64` | 按需延迟生成一个值 | `IntSupplier` | `impl FnOnce() -> u64` |
| `(u64, u64) -> u64` | 合并或比较两个数 | `IntBinaryOperator` | `impl Fn(u64, u64) -> u64` |

这里按用途做个类比（Rust 具体选哪个 `Fn*` 特征，还得看调用次数和捕获方式）。另外别搞混一件事：Blood 闭包参数默认也是只读借用，如果要对传入参数做修改或移交，可以写成 `(mut T) -> R` 或 `(move T) -> R`——这是在修饰“参数”，跟闭包如何“捕获外部变量”是两码事。

## 尾随闭包

只要函数的**最后一个参数**是闭包，就可以把它大大方方请到圆括号外头去，写起来跟控制流语句一样顺眼。下面两行完全等价：

```blood
let a = twice(85, { score => score + 2 })
let b = twice(85) { score => score + 2 }
```

如果函数总共就这一个带参数的闭包实参，甚至连那对空圆括号 `()` 都能一并省掉：

```blood
let a = scores.filter({ score => score >= 60 })
let b = scores.filter { score => score >= 60 }
```

### 零参数闭包和普通代码块

空值合并运算符 `??` 只会在左边是 `.None` 时才去算右边（详见[第 10 章](../10-option-result/)）。配合零参数闭包，我们自己也能写出一个“只有列表为空时才去算默认值”的函数：

```blood
priv fn first_or(scores: Vec<u64>, fallback: () -> u64) -> u64 {
    scores.get_cloned(0) ?? fallback()
}

let a = first_or(scores, { => 0 })
let b = first_or(scores) { 0 }
```

如果把闭包塞在圆括号里面，就必须写 `{ => 0 }` 才代表一个待调用的闭包——因为光写 `{ 0 }` 是个立刻求值的普通代码块。但换成尾随写法 `first_or(scores) { 0 }` 时，调用形式本身已经提供了闭包上下文，就可以省掉 `=>` 了。这在 Java 里对应 `firstOr(scores, () -> 0)`，Rust 里则是 `first_or(&scores, || 0)`。

想确认 `fallback` 真的只会在缺省时才跑，可以去[测试文件](closures_tests.blood)里看看 `fallback runs only on empty input`：当首元素是 `0` 时，函数直接返还这个 `0`，默认规则的调用次数稳稳地停在 `0`。

### 两个容易写错的地方

1. **条件语句里的括号**：在 `if`、`while`、`match`、`for` 的条件头部调用带尾随闭包的方法时，记得把闭包放回括号里面，或者用外括号把整个调用包起来——不然编译器看到大括号，会以为那是 `if` 的代码块！下面两种写法都在问“有没有人考到 90 分以上”：
2. **别把闭包存进局部变量**：Blood 0.0.23 要求闭包字面量直接写进函数调用里，还不能像 Rust 或 Java 那样先写 `let add = { x => x + 2 }` 存进变量再传来传去。要是撞见 `unsupported closure` 报错，试着改成直接内联 `twice(85) { x => x + 2 }`；如果一段逻辑要多处复用，直接抽成普通具名函数最省心。

```blood
if scores.any({ x => x >= 90 }) { assert scores.len() > 0 }
if (scores.any { x => x >= 90 }) { assert scores.len() > 0 }
```

## 捕获外部变量

```blood
let pass: u64 = 60
let passed = scores.filter { score => score >= pass }
```

再对照一下：`score` 是 `filter` 每轮喂进来的参数，而 `pass` 是定义在闭包外面的局部变量。`filter` 本身根本不用懂什么是“及格线”，它只需要调用回调拿到布尔值就行。

除了只读，闭包也能顺手改外面的变量——比如前面在 `any` 里顺手给 `calls += 1`。

| 常见场景 | Blood 0.0.23 | Java Lambda | Rust 闭包 |
|---|---|---|---|
| 读取外面的及格线 | 直接引用 `pass` | 要求外部局部变量是 `final` 或事实不可变 | 通常推断为共享借用 |
| 在回调里累加计数器 | 本例这类同步闭包可以直接改 `calls` | 不能直接写 `calls++` 改局部 `int`，只能调捕获对象的方法 | 可以可变借用计数器（前提是调用方接受 `FnMut`） |
| 存起来稍后再调 | 目前需直接作为调用参数，不能存进变量或结构体字段 | 可以存成函数式接口对象 | 可以绑定到局部变量，也能用 `impl Fn...` 返回 |

顺带提醒：`calls` 统计的是“闭包被调了几次”；真想数“有几个人及格”，直接写 `scores.count { score => score >= pass }` 更直白。

## 筛选和转换成绩

| 我想干什么 | Blood | Java Stream | Rust Iterator |
|---|---|---|---|
| 把每个分数换成另一种结果 | `map { … }` | `map(…)` | `map(…)` |
| 挑出符合条件的分数 | `filter { … }` | `filter(…)` | `filter(…)` |
| 看看有没有至少一个达标 | `any { … }` | `anyMatch(…)` | `any(…)` |
| 数一数有几个达标 | `count { … }` | `filter(…).count()` | `filter(…).count()` |

### filter 保留元素，map 改变元素

```blood
let passed = scores.filter { score => score >= pass }
let labels = passed.map { score => "$score 分" }
```

第一行从 `Vec<u64>` 筛出新的 `Vec<u64>`（`[60, 85, 90, 100]`），第二行再把每个数字变成带单位的字符串，得到 `Vec<str>`。两步都会保留原有顺序，重复元素也都会老实留着。

注意看一个底层细节：Blood 0.0.23 的 `Vec.filter` 会把命中的元素克隆进一条新向量，原来的 `scores` 照样能用（所以如果元素是[第 11 章](../11-ownership/)那种带姓名的 `Student`，复制成本就得放在心上了）；`Vec.map` 同样会新开一条向量装转换结果。哪怕把两步链式连写成下面这一行，中间那条向量也照建不误：

```blood
let labels = scores.filter { s => s >= pass }.map { s => "$s 分" }
```

相比之下，Java 的顺序流和 Rust 的迭代器可以把这两步串成一条流水线，等最后收网时才真正生成列表：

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

顺便解个小疑惑：Rust 里为啥 `filter` 参数写 `|&s|` 多了个 `&`，而紧接着的 `map` 只写 `|s|`？因为 `iter()` 吐出 `&u64`，`copied()` 把它拷贝成了 `u64`；但 `filter` 只借用元素做判断，给谓词传的是 `&u64`，于是用 `|&s|` 模式匹配解构一下；通过筛选后，`map` 拿回的又是拥有值的 `u64`，直接写 `|s|` 就够了。

### any 找到一个就停，count 需要知道总数

```blood
let excellent = scores.any { score => score >= 90 }
let failed = scores.count { score => score < pass }
```

面对 `[55, 60, 85, 90, 100]`，`any` 看到第 4 个数 `90` 就痛快返回 `true` 了；要是条件改成 `>= 60`，它只看前两个数就能收手。而 `count` 要数清不及格人数，必须老老实实把五项全看一遍，最终返回 `1`。空集合上 `any` 得 `false`，`count` 得 `0`。

所以记住这个小习惯：只想知道人数时，直接用 `count`；别写成 `scores.filter { … }.len()`——结果虽然一样，却白白建了一个转瞬即逝的新列表。Java 和 Rust 的 `count()` 没带谓词参数，才需要先接在 `filter` 后面。

## 跟踪 map 和 any 的调用顺序

打开 [trace.blood](trace.blood) 瞧瞧：我们在 `map` 里每处理一个分数就记一笔 `M分数`，紧接着在两个语句之间记一个竖线 `|`，最后再用 `any` 检查及格并记一笔 `A分数`。

跑一下 `./compare/run.sh`，三门语言打出来的成绩报告一模一样，但底下的执行轨迹却直接暴露了各自的性格（本机 Java 使用顺序流）：

```text
Blood   M55 M60 M85 M90 M100 | A55 A60 => true
Java    | M55 A55 M60 A60 => true
Rust    | M55 A55 M60 A60 => true
```

- **Blood** 的 `Vec.map` 雷厉风行——还没走到竖线，五个元素就已经全部算完放进新向量了。后面的 `any` 虽然只查了两项就停，却救不回前面多算的那三次。
- **Java** 在竖线前面只是把流水线搭好，一个元素都没动；直到终止操作 `anyMatch` 发令，才一个一个拉过去算，凑够 `60` 立刻停工。（当然，这里只是借副作用偷窥顺序，写正经业务千万别在 Stream 中间操作里改外部状态。）
- **Rust** 的 `map` 返回惰性迭代器，同样等到 `any` 拉取时才按需计算，读完 `60` 马上刹车；只有先 `collect` 成向量，它才会像 Blood 那样提前把活全干完。

因此，如果做转换只是为了后面接着判断，在 Blood 里直接把计算塞进 `any` 反而更划算——比如“每人加 2 分后有没有人及格”，写成 `scores.any { score => score + 2 >= pass }` 就行，一旦命中，后面的人连这 2 分都不用加了（示例分数都在 0 到 100 之间）。

想眼见为实，可以在本章目录直接翻开 Blood 标准库源码，重点找 `map` 里的 `push`、`filter` 里的 `clone`、`any` 里的 `break true` 和 `count` 里的累加：

```sh
blood show std.Vec.map std.Vec.filter
blood show std.Vec.any std.Vec.count
blood guide language
```

本章只依赖 Blood 标准库。如果你刚好有 JDK 17+ 和 Rust 2021 工具链，跑一遍 `./compare/run.sh` 就能亲眼看到三版输出并排比对的结果（当然，直接读 Java 和 Rust 源码也完全没问题）。

## 源码和练习

[成绩报告](main.blood) · [执行顺序](trace.blood) · [九个测试](closures_tests.blood) · [Java](compare/Scores.java) · [Rust](compare/scores.rs)

1. **分清参数和捕获**：把 `pass` 改成 `85`，先闭眼猜猜报告里哪几行会跟着变——及格名单应该从 `85` 起跳，未及格人数变成 `2`，而“两次加分后”依然是 `89`。接着再给 `twice` 换一条“每次乘 2”的规则，确认输入 `3` 时算出来是 `12`。
2. **对比调用次数**：把 `trace` 里的判断条件改成 `score >= 101`。猜一猜这次会打出来几个 `M` 和几个 `A`，再跑 `blood run -- trace` 验证。最后补一条全部未命中的测试，并同步更新原有的顺序断言。
3. **省掉一个中间向量**：先用 `map` 接 `any` 判断“加 2 分后是否有人及格”，再改成单用一次 `any`。拿 `[58, 59, 100]` 和及格线 `60` 去测，两种写法都应返回 `true`，但加分计算应该分别只跑了 3 次和 1 次。
4. **双参数闭包实战**：参考测试文件里的排序写法，用 `sorted.sort_by { a, b => a.cmp(b) }` 把成绩副本按升序排好。输入 `[70, 90, 80]` 时，排完应是 `[70, 80, 90]`，而原列表开头依然是 `70`、`90`。
