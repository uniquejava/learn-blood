# 12 · 用闭包统计成绩

[目录](../README.md#章节目录) · [上一章](../11-ownership/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../13-lazy/)

这一章借着打印一份成绩报告，带你认识 Blood 的闭包、尾随闭包写法和高阶函数——顺便在 `trace.blood` 里做个小实验，看看为什么同样是 `map` 接 `any`，Blood、Java 和 Rust 跑出来的执行顺序不太一样。

## 先看成品效果

在成绩报告模式下，程序会拿 `[55, 60, 85, 90, 100]` 这五个分数统计及格名单、高分存在性、未及格人数、加分结果和首个及格分：

```text
及格：60 分、85 分、90 分、100 分
有人达到 90 分：true
未及格人数：1
两次加分后：89
首个及格分（缺省 0）：60
```

如果加上 `trace` 参数（`blood run -- trace`），程序还会把 `map` 和 `any` 的每一步调用轨迹打印出来（`M` 对应 `map`，`A` 对应 `any`）：

```text
M55 M60 M85 M90 M100 | A55 A60 => true
```

想提前体验成品？可以先到 `solution/` 里跑一遍：

```sh
cd 12-closures/solution
blood run
blood run -- trace
```

看完记得回到 `12-closures/`，我们从 `starter/` 起步，分 4 步把它写出来。

---

## 准备工作：认识多文件包并确认起点

打开 [starter/](starter/) 目录，里面放好了四个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson12`、入口 `lesson12.main` 和工具链版本 `0.0.25`。
- [starter/main.blood](starter/main.blood)：主模块，包含 `twice`、`first_or`、`report` 和 `main` 四个骨架函数（对应 Step 1、Step 2、Step 4）。
- [starter/trace.blood](starter/trace.blood)：调用顺序观察模块，包含 `trace` 函数骨架（对应 Step 3）。
- [starter/closures_tests.blood](starter/closures_tests.blood)：独立测试文件，包含 10 条按步骤打好 `@tag` 的单元测试。

此外，章根目录还有 [compare/](compare/) 目录，里面放着 [Scores.java](compare/Scores.java)、[scores.rs](compare/scores.rs) 和三语言对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 12-closures/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 10 条分步测试：

- `@tag("step1")`：`parenthesized and trailing closures agree`、`the second call uses the first result`、`fallback runs only on empty input`
- `@tag("step2")`：`filter preserves order and duplicates and map changes the type`、`any stops while count keeps going`、`empty input never matches`、`a sorted copy can take two callback parameters`、`chain calls and disambiguate a closure in an if condition`、`report summarizes passing scores and bonuses`
- `@tag("step3")`：`map finishes before any begins`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/](solution/)。

---

## Step 1：在 `main.blood` 实现 `twice` 和 `first_or`——高阶函数与尾随闭包

能把函数当参数收进来的函数，就是高阶函数。这一步我们自己动手写两个高阶函数：`twice` 连续把一条规则套用两次，`first_or` 则演示如何用零参数闭包实现“列表为空时才计算默认值”。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `twice` 和 `first_or` 函数。

### 写什么

把 `twice` 和 `first_or` 补全为：

```rust
// 规则由调用者提供。这里负责调用两次，把第一次的结果传给第二次。
priv fn twice(score: u64, rule: u64 -> u64) -> u64 {
    rule(rule(score))
}

// 不传参数给闭包。需要默认值时才调用它。
priv fn first_or(scores: Vec<u64>, fallback: () -> u64) -> u64 {
    scores.get_cloned(0) ?? fallback()
}
```

### 为什么这样写

1. **拆解高阶函数签名**：
   - `rule: u64 -> u64` 描述传进来的那条规则——收一个 `u64` 分数，还一个 `u64` 分数；最外层右边的 `-> u64` 才是 `twice` 自己的返回类型。
   - `fallback: () -> u64` 描述不接收参数、按需延迟生成一个 `u64` 的闭包。
   - 记住：Blood 闭包参数默认也是只读借用（我们在[第 11 章](../11-ownership/)学过默认借用规则），如果需要修改或移交闭包参数，要写成 `(mut T) -> R` 或 `(move T) -> R`——这是修饰“参数”，跟闭包如何“捕获外部变量”是两码事。
2. **尾随闭包（Trailing Closure）**：只要函数的**最后一个参数**是闭包，就可以把它请到圆括号外头去，下面两行完全等价：
   ```rust
   let a = twice(85, { score => score + 2 })
   let b = twice(85) { score => score + 2 }
   ```
   如果函数总共就这一个带参数的闭包实参，甚至连空圆括号 `()` 都能一并省掉（比如 `scores.filter { score => score >= 60 }`）。
3. **零参数闭包和普通代码块**：在[第 10 章](../10-option-result/)我们学过 `??` 只在左边是 `.None` 时才求值右边。当把零参数闭包写进圆括号里时，必须写 `{ => 0 }` 才代表待调用的闭包（光写 `{ 0 }` 是立刻求值的普通代码块）；但换成尾随写法 `first_or(scores) { 0 }` 时，调用形式本身已经提供了闭包上下文，就可以直接省掉 `=>` 了！
4. **把闭包存进局部变量**时，Blood 0.0.25 要求闭包不捕获外部变量，并显式标注函数类型。例如 `let add: fn(u64) -> u64 = { x => x + 2 }` 可以保存后再调用 `add(1)`。省略类型写成 `let add = { x => x + 2 }` 会报 `unsupported closure`。需要捕获外部变量时，直接把闭包传给调用它的函数。

### 怎么验证

在 `12-closures/starter` 目录下运行第 1 步的 3 条测试：

```sh
blood test --tag step1
```

预期 3 条测试全部通过：`"parenthesized and trailing closures agree"`、`"the second call uses the first result"`、`"fallback runs only on empty input"`（当输入为 `[0]` 时直接返回 `0`，`fallback` 的调用计数 `calls` 保持为 `0`）。

---

## Step 2：在 `main.blood` 实现 `report`——用 `filter`、`map`、`any`、`count` 汇总成绩

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `report` 函数。

### 写什么

把 `report` 补全为：

```rust
priv fn report(scores: Vec<u64>, pass: u64) -> str {
    let passed = scores.filter { score => score >= pass }
    let labels = passed.map { score => "$score 分" }
    let excellent = scores.any { score => score >= 90 }
    let failed = scores.count { score => score < pass }

    let bonus: u64 = 2
    let adjusted = twice(85) { score => score + bonus }
    let first = first_or(passed) { 0 }

    let text = "及格：${std.text.join(labels, "、")}\n"
    text.push("有人达到 90 分：$excellent\n")
    text.push("未及格人数：$failed\n")
    text.push("两次加分后：$adjusted\n")
    text.push("首个及格分（缺省 0）：$first\n")
    text
}
```

### 为什么这样写

1. **捕获外部变量**：在 `{ score => score >= pass }` 和 `{ score => score + bonus }` 里，`score` 是外层方法每轮传进来的参数，而 `pass` 和 `bonus` 来自外层函数作用域——闭包把外部变量带进来一起用，这就叫**捕获**。除了只读外，本例这类同步闭包也能顺手修改外部计数器（如测试里的 `calls += 1`）。
2. **`filter` 保留元素，`map` 改变元素类型**：`filter` 从 `Vec<u64>` 筛出保留原顺序和重复元素的 `Vec<u64>`；`map` 把每个分数转换成 `"$score 分"`，得到 `Vec<str>`。注意 Blood 0.0.25 的 `Vec.filter` 会把命中元素克隆进一条新向量、`Vec.map` 也会新开一条向量，原来的 `scores` 依然完好（所以如果元素是[第 11 章](../11-ownership/)那种带姓名的 `Student`，要留心复制成本）。
3. **`any` 找到一个就停，`count` 需要知道总数**：遇到 `[55, 60, 85, 90, 100]` 时，`any { score => score >= 90 }` 看到第 4 个数 `90` 就立刻短路返回 `true`；而 `count` 必须把五项全看一遍。只想知道人数时直接用 `count`，别写成 `scores.filter { … }.len()` 白建一条临时列表。空集合上 `any` 得 `false`，`count` 得 `0`。
4. **条件头部写闭包记得加括号**：在 `if`、`while`、`match`、`for` 的条件头部调用带尾随闭包的方法时，必须把闭包放回圆括号里，或用外括号把整个调用包住——否则编译器看到 `{` 会以为那是 `if` 的分支代码块！比如测试里的写法：
   ```rust
   if adjusted.any({ x => x == 82 }) { ... }
   // 或者：if (scores.any { x => x >= 90 }) { ... }
   ```
5. **双参数闭包排序**：打开 `starter/closures_tests.blood` 还能看到 `sorted.sort_by { a, b => b.cmp(a) }`——多参数闭包只需要在 `=>` 前面用逗号列出参数名即可。

### 怎么验证

运行第 2 步的 6 条测试：

```sh
blood test --tag step2
```

预期 6 条测试全部通过：`"filter preserves order and duplicates and map changes the type"`、`"any stops while count keeps going"`、`"empty input never matches"`、`"a sorted copy can take two callback parameters"`、`"chain calls and disambiguate a closure in an if condition"`、`"report summarizes passing scores and bonuses"`。

---

## Step 3：在 `trace.blood` 实现 `trace`——观察 `map` 与 `any` 的真实执行顺序

### 改哪里

打开 [starter/trace.blood](starter/trace.blood)，找到带 `// TODO(Step 3)` 注释的 `trace` 函数。

### 写什么

把 `trace` 补全为：

```rust
// 这里只为观察调用顺序而记录副作用。M 对应 map，A 对应 any。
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

### 为什么这样写

我们在 `map` 里每处理一个分数就往 `log` 追加 `"M$score "`，接着在两个语句之间追加 `"| "`，最后在 `any` 里每检查一个分数就追加 `"A$score "`。因为在 Blood 里 `Vec.map` 是**立即求值**的，还没走到竖线 `"| "`，所有元素的 `M` 日志就已经全部记完并生成了新向量 `recorded`；随后 `any` 才开始查，读完 `60` 就短路返回 `true`（所以对于 `[55, 60, 85]`，输出一定是 `"M55 M60 M85 | A55 A60 => true\n"`）。

这也引出一个实用经验：在 Blood 里如果转换只是为了紧接着做判断（例如“每人加 2 分后有没有人及格”），直接写成 `scores.any { score => score + 2 >= pass }` 反而更划算——既省掉中间向量，命中后连后面元素的加法也不用做了（下一章[第 13 章](../13-lazy/)会进一步学习如何自己写惰性迭代器）。

### 怎么验证

运行第 3 步的专属测试：

```sh
blood test --tag step3
```

预期 1 条测试（`"map finishes before any begins"`）通过。

---

## Step 4：在 `main.blood` 实现 `main`——按命令行参数切换报告和轨迹模式

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 4)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

```rust
pub fn main() needs { std.sys.Stdio, std.sys.Env } fails { std.sys.IoError } {
    let scores: Vec<u64> = [55, 60, 85, 90, 100]
    if std.sys.Env.arg(0) == .Some("trace") {
        std.sys.Stdio.write_out(trace(scores))?
    } else {
        std.sys.Stdio.write_out(report(scores, 60))?
    }
}
```

### 为什么这样写

`std.sys.Env.arg(0)` 返回 `Option<str>`（[第 10 章](../10-option-result/)详细讲过它）：当用户通过 `blood run -- trace` 传入 `"trace"` 时，调用 `trace(scores)` 打印求值轨迹；否则默认传入 `60` 作为及格线，调用 `report(scores, 60)` 打印完整成绩报告。

### 怎么验证

依次运行默认模式和 `trace` 模式：

```sh
blood check
blood run
blood run -- trace
```

预期输出分别为：

```text
及格：60 分、85 分、90 分、100 分
有人达到 90 分：true
未及格人数：1
两次加分后：89
首个及格分（缺省 0）：60
```

和：

```text
M55 M60 M85 M90 M100 | A55 A60 => true
```

---

## 最终验收

在 `12-closures/starter` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood lint trace.blood
blood lint closures_tests.blood
blood build
```

10 条测试全部通过、三个 `.blood` 文件 lint 和构建全绿后，回到 `12-closures/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java / Rust 对照

在 `12-closures/` 章根目录运行 [compare/run.sh](compare/run.sh)（需要 JDK 17+ 和 Rust 2021+），它会把 Blood、Java 和 Rust 三版一起编译运行，先核对成绩报告完全一致，再并排打印 `trace` 轨迹：

```sh
# 用参考答案 solution/ 与 Java、Rust 对照
./compare/run.sh

# 用你自己写好的 starter/ 代码与 Java、Rust 对照
./compare/run.sh starter
```

你会看到三版成绩报告完全相同，而轨迹输出直接暴露了各自对 `map` / `any` 的求值策略（本机 Java 使用顺序流）：

```text
Blood   M55 M60 M85 M90 M100 | A55 A60 => true
Java    | M55 A55 M60 A60 => true
Rust    | M55 A55 M60 A60 => true
```

- **Blood** 的 `Vec.map` 立即算完五项，再把新向量交给 `any` 短路。
- **Java** 在 `anyMatch` 终止操作发令前一条都不拉取，拉到 `60` 立刻停工（当然，正经业务别在 Stream 中间操作里改外部状态）。
- **Rust** 的 `Iterator::map` 返回惰性迭代器，同样等到 `any` 拉取时按需算到 `60` 刹车；只有先 `.collect::<Vec<_>>()` 才会像 Blood 那样提前算完。

### 三语言闭包语法、类型与捕获对照

| 我想写的回调 | Java Lambda | Rust 闭包 | Blood 闭包 |
|---|---|---|---|
| 不接参数，直接返回 0 | `() -> 0` | `\|\| 0` | `{ => 0 }` |
| 接收一个分数 | `s -> s + 2` | `\|s\| s + 2` | `{ s => s + 2 }` |
| 接收两个数 | `(a, b) -> a + b` | `\|a, b\| a + b` | `{ a, b => a + b }` |
| 筛选后转换写法 | `scores.stream().filter(...).map(...).toList()` | `scores.iter().copied().filter(...).map(...).collect()` | `scores.filter { ... }.map { ... }` |
| 在回调里累加计数器 | 不能直接改局部 `int`，只能调捕获对象的方法 | 可变借用计数器（`impl FnMut`） | 同步闭包可直接写 `calls += 1` |
| 存进局部变量稍后用 | 可存为函数式接口对象 | 可绑定到变量 | 无捕获闭包可存入显式标注的 `fn` 变量 |

想查看标准库 `Vec` 高阶方法的底层源码（重点找 `map` 里的 `push`、`filter` 里的 `clone`、`any` 里的 `break true` 和 `count` 里的累加），可以在 `starter/` 目录运行：

```sh
blood show std.Vec.map std.Vec.filter
blood show std.Vec.any std.Vec.count
blood guide language
```

---

## 课后挑战

做完主流程后，继续在 `starter/` 里挑战下面四个练习：

1. **分清参数和捕获**：把 `starter/main.blood` 里 `report(scores, 60)` 的及格线改成 `85`，先闭眼猜猜报告里哪几行会跟着变——及格名单应该从 `85` 起跳，未及格人数变成 `2`，而“两次加分后”依然是 `89`。接着再给 `twice` 换一条“每次乘 2”的规则，确认输入 `3` 时算出来是 `12`。
2. **对比调用次数**：把 `starter/trace.blood` 里的判断条件改成 `score >= 101`。猜一猜这次会打出来几个 `M` 和几个 `A`，再跑 `blood run -- trace` 验证；最后在 `closures_tests.blood` 补一条全部未命中的测试，并同步更新原有的顺序断言。
3. **省掉一个中间向量**：先用 `map` 接 `any` 判断“加 2 分后是否有人及格”，再改成单用一次 `any { score => score + 2 >= pass }`。拿 `[58, 59, 100]` 和及格线 `60` 在测试里计数比较，两种写法都应返回 `true`，但加分计算应该分别跑了 3 次和 1 次。
4. **双参数闭包实战**：参考 `closures_tests.blood` 里的排序写法，用 `sorted.sort_by { a, b => a.cmp(b) }` 把成绩副本按升序排好。输入 `[70, 90, 80]` 时，排完应是 `[70, 80, 90]`，而原列表开头依然是 `70`、`90`。
