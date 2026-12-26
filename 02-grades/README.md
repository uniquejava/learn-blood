# 02 · 学生成绩

[目录](../README.md#章节目录) · [上一章](../01-guess/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../03-config/)

这一章我们用一份简单的学生成绩单，带你上手 Blood 最常用的两个集合：`Vec`（动态列表）和 `Map`（键值对字典），同时用 `Option` 把“考了 0 分”和“根本没参加考试”清清楚楚地区分开。

## 先看成品效果

程序会先整理一份包含“小林（85 分）”和“小夏（90 分）”的成绩单，算出全班整数平均分并按姓名建好索引，然后打印出平均分和指定同学的成绩：

```text
平均分（取整） 87
小夏 90
```

想先看最终跑起来的样子？可以在 `solution/` 里直接运行一遍：

```sh
cd 02-grades/solution
blood run
```

看完效果后回到 `02-grades/`，我们从 `starter/` 出发，分 3 步亲手把程序补全。

---

## 准备工作：进入 `starter/` 确认起点

打开 [starter/](starter/) 目录，里面已经准备好了两个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson02`、入口 `lesson02.main` 和工具链版本 `0.0.23`。
- [starter/main.blood](starter/main.blood)：源码骨架，已经定义好 `priv struct Student { name: str, score: u64 }`，并为 `average`、`index_scores` 和 `main` 留好了 `TODO(Step N)` 占位与分步测试。

先进入 `starter/` 检查初始环境并列出所有测试：

```sh
cd 02-grades/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 4 条测试：

- `@tag("step1")`：`empty classroom has no average`、`average divides total by student count`
- `@tag("step2")`：`zero is a grade, missing is not`、`later student with same name overwrites earlier score`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关**！如果中途卡壳，随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `average`——安全计算全班平均分

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `average` 函数。

### 写什么

把 `average` 补全成下面这样：

```rust
priv fn average(classroom: Vec<Student>) -> Option<u64> {
    if classroom.is_empty() { return .None }
    let total: u64 = 0
    for student in classroom { total += student.score }
    .Some(total / classroom.len())
}
```

### 为什么这样写

1. **为什么返回值是 `Option<u64>` 而不是 `u64`**：在[第 01 章](../01-guess/)我们见过 `Option<T>`——它用来显式表达“要么有值（`.Some(...)`），要么空缺（`.None`）”。一个空班级根本谈不上“平均分”，如果硬返回 `0`，调用方就分不清是“大家全考了 0 分”还是“班里根本没人”。用 `classroom.is_empty()` 提前返回 `.None`，既符合业务语义，也顺便躲开了除以 `0` 的运行时崩溃。
2. **用 `for ... in` 遍历集合**：`for student in classroom` 会按录入顺序依次取出每位 `Student`，把 `student.score` 累加到 `total` 里。注意 `let total: u64 = 0` 标明了无符号 64 位整数类型，和 `student.score` 以及 `classroom.len()` 的类型一致。
3. **整数除法会自动截断小数**：比如小林 `85` 分加上小夏 `90` 分，总分 `total` 是 `175`。在 Blood 里两个 `u64` 相除不会变成小数，而是直接舍去小数部分，`175 / 2` 得到 `87`。
4. **函数末尾没有分号**：最后一行 `.Some(total / classroom.len())` 是整个函数的返回值表达式，不加分号也不写 `return`。

### 怎么验证

在 `02-grades/starter` 目录下运行第 1 步测试：

```sh
blood test --tag step1
```

预期会看到 2 条测试全部通过（`passed=2 failed=0`），分别覆盖空班级返回 `.None` 以及非空班级的整数取整平均分。

> **常见小坑**
> - 如果忘记写 `if classroom.is_empty() { return .None }`，测试 `empty classroom has no average` 会因为 `0 / 0` 触发除零错误而失败。
> - 如果在最后一行 `.Some(...)` 后面多加了一个 `;`，编译器会提示返回值类型不匹配（期望 `Option<u64>`，实际得到 `()`）。

---

## Step 2：实现 `index_scores`——用 `Map` 区分 0 分与缺考

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `index_scores` 函数。

### 写什么

把 `index_scores` 补全如下：

```rust
priv fn index_scores(classroom: Vec<Student>) -> Map<str, u64> {
    let scores: Map<str, u64> = Map.new()
    for student in classroom {
        scores.insert(student.name.clone(), student.score)
    }
    scores
}
```

### 为什么这样写

1. **为什么建索引要用 `Map<str, u64>`**：在 `Vec<Student>` 里按名字找人，得从头挨个翻；放进 `Map<str, u64>` 后，就能通过姓名直接查出分数。
2. **为什么要写 `student.name.clone()`**：在 Blood 里，把字符串直接塞进 `Map` 会转走它的所有权（详细规则会在[第 11 章](../11-ownership/)展开）。这里用 `.clone()` 复制一份姓名交给 `Map` 保管，这样传入的 `classroom` 不会在建索引时被拆散，后面还能继续用来算平均分。
3. **同名覆盖与 0 分区分**：
   - 当名单里先后出现两个同名的学生时，`scores.insert(...)` 会用后插入的分数覆盖前一个，但原名单 `classroom` 依然保留着所有人；
   - 查询时调用 `scores.get_cloned("A")` 会返回 `Option<u64>`：考了 `0` 分得到 `.Some(0)`，名单里压根没有的 `"C"` 则得到 `.None`。
   - 还记得[第 01 章](../01-guess/)学过的 `??` 运算符吗（当左边是 `.None` 或出错时，用右边的值兜底）？在这里可**千万别**图省事写 `scores.get_cloned(name) ?? 0`，否则缺考同学也会被平白算成 0 分！

### 怎么验证

运行第 2 步测试：

```sh
blood test --tag step2
```

预期 2 条测试全部通过：一条验证 `0` 分返回 `.Some(0)` 而未录入的姓名返回 `.None`，另一条验证同名学生后录入的分数会覆盖前者。

> **常见小坑**
> - 如果省略 `Map.new()` 左边的 `: Map<str, u64>` 类型标注，而后面又没有足够上下文，编译器可能无法推断出 `Map` 的键值类型；按函数返回类型写清楚最稳妥。

---

## Step 3：实现 `main`——串联成绩统计与输出

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `main` 函数。

### 写什么

把 `main` 补全如下：

```rust
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    let classroom: Vec<Student> = [Student { name: "小林", score: 85 }, Student { name: "小夏", score: 90 }]
    let scores = index_scores(classroom)
    if average(classroom) is .Some(mean) {
        std.sys.Stdio.write_out("平均分（取整） $mean\n")?
    }
    if scores.get_cloned("小夏") is .Some(score) {
        std.sys.Stdio.write_out("小夏 $score\n")?
    }
}
```

### 为什么这样写

1. **为什么要显式写 `: Vec<Student>`**：Blood 里的 `[a, b]` 字面量既可以当定长数组，也可以当动态列表 `Vec`。在 `let classroom: Vec<Student> = [...]` 处标明类型后，编译器就知道要按 `Vec<Student>` 来构造，正好匹配 `average` 和 `index_scores` 的参数类型。
2. **用 `if ... is .Some(...)` 解包 `Option`**：这比直接把 `.Some(87)` 打印出来更自然——只有确实算出了平均分或查到了小夏的分数，才把内部的值绑给 `mean` 或 `score` 并打印；如果班级为空或查无此人，对应的 `if` 分支就会安静跳过。
3. **字符串插值与错误传播 `?`**：`"平均分（取整） $mean\n"` 中的 `$mean` 会把数字直接拼进字符串；行尾的 `?`（在[第 01 章](../01-guess/)也用过）表示如果标准输出发生 `std.sys.IoError`，就把它沿着 `main` 签名上的 `fails { std.sys.IoError }` 交给运行时处理。

### 怎么验证

先检查编译和签名，再运行程序看实际输出：

```sh
blood check
blood run
```

预期终端输出：

```text
平均分（取整） 87
小夏 90
```

> **常见小坑**
> - 如果漏掉了 `let classroom: Vec<Student>` 的类型标注，编译器会把方括号字面量推断成定长数组 `[Student; 2]`，从而在传给 `index_scores(classroom)` 时报错。

---

## 最终验收

在 `02-grades/starter` 目录下跑完四项门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood build
```

全部通过后，可以用 `diff` 对照一下自己和参考答案的差异：

```sh
diff -u main.blood ../solution/main.blood
```

---

## Java / Rust 对照

把建索引和按名查分数的核心逻辑放在三种语言里对照一下：

```java
// Java
record Student(String name, long score) {}
Map<String, Long> scores = new HashMap<>();
for (Student s : classroom) scores.put(s.name(), s.score());
Optional<Long> score = Optional.ofNullable(scores.get("小夏"));
```

```rust
// Rust
struct Student { name: String, score: u64 }
let mut scores = HashMap::new();
for s in &classroom {
    scores.insert(s.name.clone(), s.score);
}
let score: Option<u64> = scores.get("小夏").copied();
```

- **区分 0 分与缺席**：Java 的 `Map.get` 在键不存在时返回 `null`，需要再用 `Optional.ofNullable` 包一层才能防止空指针；Blood 的 `get_cloned` 和 Rust 一样直接返回 `Option<u64>`，`.Some(0)` 和 `.None` 天生泾渭分明。
- **集合可变性**：Java 调用 `scores.put(...)` 时不需要在变量声明处写 `mut`；Rust 要求写 `let mut scores`；Blood 里对 `scores.insert(...)` 这类点号方法调用会由编译器自动完成可变借用，只有把集合传给普通函数改写时才需要在调用点写 `mut`。

---

## 课后挑战

做完主流程后，试着直接在 `starter/main.blood` 上完成下面两个小练习：

1. **统计及格人数**：写一个 `priv fn passing_count(classroom: Vec<Student>) -> u64`，统计分数 `>= 60` 的人数。
   - **自测**：在 `starter/main.blood` 末尾新增一条测试，传入分数 `59`、`60`、`100` 时断言返回 `2`，传入空列表 `[]` 时断言返回 `0`，然后运行 `blood test`。
2. **用学号建索引**：给 `Student` 增加一个 `id: str`（或 `u64`）字段，写一个按学号作为键的索引函数 `index_by_id`。创建两个同名（比如都叫 `"小夏"`）但学号不同的学生，分数分别为 `70` 和 `95`。
   - **自测**：写一条测试验证两个学号能分别查出 `.Some(70)` 和 `.Some(95)`，同时 `average` 算出的全班平均分依然是 `.Some(82)`，运行 `blood test` 验收。
