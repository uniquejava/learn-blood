# 11 · 给学生改名

[目录](../README.md#章节目录) · [上一章 · 给命令行端口设默认值](../10-option-result/) · [动手练习](#动手练习) · [下一章 · 用闭包统计成绩](../12-closures/)

小林考了 90 分，录入成绩时，姓名被误写成了小夏。为了对照这次更正，程序从修改前后的名单各建一份姓名索引。用旧姓名查旧表，用新姓名查新表，两次都能找到同一位学生的成绩。

```text
改名前：小夏
旧索引：小夏 90
新索引：小林 90
```

[第 02 章](../02-grades/)也按姓名给成绩建过索引，当时插入键用的是 `student.name.clone()`。这次同一份名单要先建表、再改名、最后再建一次。做完每一步后还要用到什么数据，决定了这次要复制姓名，还是可以直接把姓名交给索引。

## 名单还要改，先复制一份姓名

如果让旧索引一直借用名单里的姓名，接下来要改的恰好就是它借走的字段。`index_scores` 只需要在建表期间借用名单，为索引复制一份姓名。参数 `students: Vec<Student>` 默认就是只读借用，执行完 `index_scores(students)`，名单依然归调用方所有。

```rust
@derive(Copy)
priv struct Grade { points: u64 }

priv struct Student { name: str, grade: Grade }

priv fn index_scores(students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in students {
        scores.insert(student.name.clone(), student.grade)
    }
    scores
}
```

循环每次借用一条学生记录。`Map.insert` 需要接管键和值，而借来的 `student.name` 仍归学生所有，所以先用 `.clone()` 得到一份由索引独立拥有的字符串。成绩只有一个 `u64` 字段，`@derive(Copy)` 允许 `Grade` 按值复制，插入 `student.grade` 时直接复制这一小份数据。拥有字符串的 `Student` 无法用这种方式隐式复制。要保留两份独立的学生记录，显式调用 `.clone()`。

用 Java 的 `HashMap<String, Grade>` 时，`scores.put(s.name, s.grade)` 会复制两个引用的值。这里的 `String` 不可变，改名只会让学生的 `name` 字段指向另一个字符串，旧索引仍引用原来的字符串。配套的 Java 实现也把 `Grade` 写成只含基本类型字段的不可变 `record`。如果改用可变的成绩对象，两个索引会共享它，一次改分也会改掉旧表查到的结果。

## 改名要等到最后一次读取之后

程序要先打印更正前的姓名。打印时只需读取已有的姓名，所以 `name_of` 返回 `view str`。这个视图借用原字符串，赋给局部变量也不会复制字符串。

```rust
priv fn name_of(student: Student) -> view str {
    student.name
}

priv fn rename(mut student: Student, new_name: str) {
    student.name = new_name.clone()
}
```

`rename` 要写入原记录，所以把学生参数声明为 `mut`，给函数一段独占的可变借用。新姓名用普通参数传入，仍是只读借用。函数把它克隆成学生自己持有的字符串，调用结束后新姓名的来源便与学生记录无关。

在 `main` 里，先建一份保留原名的索引 `old`。打印只需要临时看一眼姓名，调用 `name_of` 就够了。

```rust
let students: Vec<Student> = [Student { name: "小夏", grade: Grade { points: 90 } }]
let old = index_scores(students)
let name = name_of(students[0])
std.sys.Stdio.write_out("改名前：$name\n")?
rename(mut students[0], "小林")
```

调用处的 `mut students[0]` 也标出了可能被修改的位置。`name` 的最后一次使用在 `write_out`，所以即使这三个语句在同一个作用域里，打印之后也可以可变借用学生。把打印挪到 `rename` 后面，视图就得跨过一次写入才能再被读取，编译器会报 `live_view`。如果业务上需要留着旧姓名继续用，可以在改名之前用 `name_of(students[0]).to_owned()` 取得独立的字符串。

## 名单用完了，把姓名移入新表

更正完姓名后，程序只查询两份索引，再也不用原名单。第二次建表可以直接接管名单。

```rust
priv fn into_scores(move students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in move students {
        scores.insert(move student.name, student.grade)
    }
    scores
}
```

调用 `into_scores(move students)` 时，调用方把整个 `Vec` 的所有权交过去。`for student in move students` 逐个取出归函数所有的学生记录，于是每个名字可以直接 `move` 到表中，只有成绩照常复制。这里省的是姓名的复制，查找表仍然要插入每一项。调用之后再读 `students` 会触发 `use_after_move`，因为名单已经交给了 `into_scores`。

Rust 版也在同一处作决定。第一次建表传 `&students`，更正姓名传 `&mut students[0]`，第二次建表把整个 `Vec<Student>` 按值传入。Blood 在调用处把后两种分别写成 `mut` 和 `move`。Rust 的 `String` 对应这里由学生持有的 `str`，而 `&str` 对应 `name_of` 返回的 `view str`。

## 查旧表和新表

紧接着 `rename`，`main` 把更正后的名单交给 `into_scores`，得到新索引 `current`。此时名单已经不能再用了，旧表 `old` 里还保留着它自己那份「小夏」。

```rust
let current = into_scores(move students)
let before = old.get_view("小夏").get()?
let after = current.get_cloned("小林").get()?
std.sys.Stdio.write_out("旧索引：小夏 ${before.points}\n")?
std.sys.Stdio.write_out("新索引：小林 ${after.points}\n")?
```

`get_view` 返回 `Option<view Grade>`，取出的成绩在使用期间仍借用旧表。`get_cloned` 返回 `Option<Grade>`，取出的成绩由调用方持有。这里已知两张表应该各有一条记录，查不到就说明程序出了问题。于是两处都用 `.get()` 把 `.None` 变成 `std.NotFound`，再用 `?` 传播给调用方。这也解释了为什么 `main` 的 `fails` 里除了打印可能产生的 `std.sys.IoError`，还有 `std.NotFound`。

这两张表都不会再修改，所以两次查询用 `get_view` 也能打印开头的结果。要是查完还要往新表里插入另一位同学，然后才打印查到的成绩，独立的值可以跨过那次修改。对于只含一个整数的 `Grade`，复制成本很低。是否还要使用原表，和查到的值是否要继续借用它，是两个不同的问题。

## 动手练习

从仓库根目录进入[练习包](starter/)。只需修改 [main.blood](starter/main.blood)，测试放在 [ownership_tests.blood](starter/ownership_tests.blood)。

```sh
cd 11-ownership/starter
blood check
blood test --list
blood test --tag step1
```

起点可以通过静态检查，共有 6 条测试。`step1` 中验证成绩复制和姓名克隆的两条已经通过，改名那条会失败，因为 `name_of` 还只返回空视图，`rename` 也尚未实现。

| 位置 | 验收行为 | 命令 |
|---|---|---|
| `TODO(Step 1)` · `name_of`、`rename` | 先读到「小夏」，更正后读到「小林」，原成绩保持不变 | `blood test --tag step1`，3 条 |
| `TODO(Step 2)` · 两个索引函数 | 旧表只能用「小夏」查到 90，新表只能用「小林」查到 90，空名单生成空表 | `blood test --tag step2`，3 条 |
| `TODO(Step 3)` · `main` | 先建旧表并打印原姓名，再改名和移交名单，最后打印两份查询结果 | `blood check` 后 `blood run`，核对开头三行 |

从练习包运行整体验收。

```sh
blood test
blood check
blood lint main.blood
blood lint ownership_tests.blood
blood build
```

预期 6 条测试通过。需要对照时，运行 `diff -u main.blood ../solution/main.blood`。参考包也有 6 条测试，练习标签只在 `starter/`。

### 看编译器在哪一步拒绝程序

在 `11-ownership/` 运行 `./lab.sh` 检查全部实验，或传入 1 到 7 只看其中一题。[脚本](lab.sh)每次都在临时包里核对错误版的诊断，再运行修正版。

| 题号 | 错误版 | 诊断 | 修正版 |
|---|---|---|---|
| 1 | [经由只读参数修改字符串](labs/01-read.bad) | `cannot_mutate_immutable_borrow` | [声明和调用都加上 `mut`](labs/01-read.fixed) |
| 2 | [移交字符串之后继续使用变量](labs/02-move.bad) | `use_after_move` | [传一份副本，保留原字符串](labs/02-move.fixed) |
| 3 | [把借来的字符串交给 Map 作键](labs/03-key.bad) | `convention_mismatch` | [克隆出归 Map 所有的键](labs/03-key.fixed) |
| 4 | [修改列表后仍想读之前的视图](labs/04-view.bad) | `live_view` | [在修改前完成最后一次读取](labs/04-view.fixed) |
| 5 | [返回局部列表持有的姓名视图](labs/05-escape.bad) | `view_escapes` | [返回拥有所有权的字符串](labs/05-escape.fixed) |
| 6 | [给持有字符串的学生派生 Copy](labs/06-copy.bad) | `invalid_copy` | [需要保留两个值时显式克隆](labs/06-copy.fixed) |
| 7 | [换掉名单后再读旧姓名](labs/07-rebind.bad) | `live_view` | [换名单前取得独立的姓名](labs/07-rebind.fixed) |

题 4 中，`push` 可能改变底层缓冲区。编译器在这里报错，因为后面的断言仍在用 `first` 访问原数据。对照错误版和修正版，两份代码只有读与写的顺序不同。也可以回到主程序，把「改名前」的打印挪到改名之后，再用 `blood check` 观察同一类诊断。

题 7 换了一种写法。`first` 返回 `view str`，指向名单里的第一个名字。现在想换掉整份名单，再打印上次排在第一位的学生。下面的赋值能通过吗？

```rust
let names: Vec<str> = ["小夏", "小林"]
let saved = first(names)
names = ["小赵"]
assert saved == "小夏"
```

在 Java 里，把变量指向另一个列表，手里的旧字符串引用仍然有效。在这里，`saved` 借用的字符串归原名单所有，替换名单会让这份借用失去来源。若必须在替换后读取旧姓名，就把第二行改成 `let saved = first(names).to_owned()`。这和题 4 的取舍不同。题 4 能提前读完，这里得把旧值带到下一步。

### 用 Java 和 Rust 跑同一份名单

在 `11-ownership/` 运行 `./compare/run.sh`，脚本会编译 [Java 版](compare/Grades.java)和 [Rust 版](compare/grades.rs)，再与 Blood 参考实现逐行比对输出。需要 JDK 17+ 和支持 Rust 2021 edition 的工具链。要比较自己完成的练习包，运行 `./compare/run.sh starter`。

### 再改一次所有权

- 把 `current.get_cloned` 换成 `current.get_view`。跑一遍确认输出未变，再在打印 `after.points` 前执行 `current.insert("小赵", Grade { points: 88 })`。预计哪次操作会被编译器拒绝？把插入挪到打印之后，重新检查。
- 增加 `rename_owned(mut student: Student, move new_name: str)`，直接把新姓名赋给字段。用一个局部字符串变量调用它，确认改名成功，再试着在调用之后使用这个变量。
- 对同一份双人名单先调用 `index_scores`，再调用 `into_scores`。确认两份索引中的成绩一致后，交换两次调用顺序。预测哪一处调用会报错。

[上一章 · 给命令行端口设默认值](../10-option-result/) · [目录](../README.md#章节目录) · [下一章 · 用闭包统计成绩](../12-closures/)
