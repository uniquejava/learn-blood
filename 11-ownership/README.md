# 11 · 改名之后，谁还拥有原来的姓名？

[课程目录](../README.md) · [上一章](../10-option-result/) · [Blood 源码](main.blood) · [六个测试](ownership_tests.blood) · [Java](compare/Grades.java) · [Rust](compare/grades.rs) · [下一章](../12-closures/)

读[第二章](../02-grades/main.blood)时，你可能注意到，往 Map 里放成绩要写 `student.name.clone()`，查成绩又用了 `get_cloned("小夏")`。一份成绩真的要复制两次吗？

**第一次复制的是姓名，作为键。第二次取出的是分数，作为值。** 如果还要保留原名单，建索引时复制姓名很合理。如果只想打印成绩，查询时也可以借用。下面用一次改名实验把这两个决定分开。

## 先跑一次，再看代码

进入 `11-ownership`，先想想把“小夏”改成“小林”之后，旧索引里会查到谁。

```sh
blood run
blood test
./lab.sh 4
```

本机已配置 `b` 时可以用 `b run` 和 `b test`。前两个命令运行示例与单元测试。第三个命令故意让编译器报错，再检查和运行修正版，看到 `live_view` 正是实验目标。全部只需要 Blood 0.0.22 及其构建环境。

```text
改名前：小夏
旧索引：小夏 90
新索引：小林 90
```

| 时刻 | 原名单 `students` | 旧索引 `old` | 新索引 `current` |
|---|---|---|---|
| 创建学生 | 小夏，90 | 尚未建立 | 尚未建立 |
| `index_scores(students)` | 小夏，90 | 小夏 → 90 | 尚未建立 |
| `rename(mut students[0], "小林")` | 小林，90 | 小夏 → 90 | 尚未建立 |
| `into_scores(move students)` | 原变量已移出 | 小夏 → 90 | 小林 → 90 |

建议先看 [main.blood](main.blood) 最下面的 `main`，再回到文件开头读四个辅助函数。下面每节都能在这段程序里找到对应的一行。

## 1. Ownership · 谁负责保管数据？

```blood
@derive(Copy)
priv struct Grade { points: u64 }
priv struct Student { name: str, grade: Grade }
```

创建 `Vec<Student>` 后，列表拥有学生，每个学生拥有自己的姓名和分数。对于这类普通值，编译器根据所有权安排资源释放。借用者无需释放数据，也不能仅靠保留借用让原数据一直存在。

把学生姓名放入 `Map<str, Grade>` 时，Map 要能独立保存键。假如列表明天被销毁，仍然要能查今天的成绩。我们可以给 Map 一份姓名副本，也可以把已有姓名交给它。这正是两条建索引路线的区别。

**拥有某个值与能读到它是两回事。** 函数能查看学生的名字，不代表它可以把这个名字从学生身上取走。

## 2. Borrow · 函数在调用期间能做什么？

看下面三个调用，重点是实参前面的关键字。

```blood
let old = index_scores(students)
rename(mut students[0], "小林")
let current = into_scores(move students)
```

| Blood 声明 | 调用形式 | 被调用方的权限 | 调用结束后 |
|---|---|---|---|
| `students: Vec<Student>` | `index_scores(students)` | 只读借用 | 调用者保留原名单 |
| `mut student: Student` | `rename(mut students[0], …)` | 独占借用这个学生，可修改 | 调用者看到修改后的学生 |
| `move students: Vec<Student>` | `into_scores(move students)` | 接管列表，可以消费其中的学生 | 原绑定不能再读，除非重新赋值 |

### 默认只读

`index_scores` 的形参看上去写的是整个 `Vec<Student>`，实际上普通参数默认借用。没有因为传参就复制整班学生。Rust 对照片段用 `&[Student]` 传入只读切片，Java 传入一个 List 引用的副本。

### 独占写入

```blood
priv fn rename(mut student: Student, new_name: str) {
    student.name = new_name.clone()
}
```

第一个参数允许修改原学生。第二个参数只是借来的名字。如果学生要把新名字保存到函数返回之后，必须给它一份能自己持有的值。这里选择 `clone()`。

调用普通函数时要写 `rename(mut students[0], …)`。点号方法会为接收者自动处理可变借用，所以 `scores.insert(...)` 前面没有额外的 `mut`。Blood 的局部变量用 `let` 声明后可以修改，这与 Rust 的 `let mut` 写法不同。

### 多个读者与一个写者

对同一块数据，可以同时有多个只读借用。要做与这些借用冲突的写入时，先确保旧借用已使用完毕。这个规则针对被访问的数据，不能简单理解为整个函数里有一次借用，后面就都不能改了。第 4 个实验专门验证这一点。

## 3. Move · 让 Map 接管原来的姓名

如果名单已经用完，就让索引接手。

```blood
priv fn into_scores(move students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in move students {
        scores.insert(move student.name, student.grade)
    }
    scores
}
```

这段代码里有三次需要注意的所有权交接。

1. `into_scores(move students)` 把整个列表交给函数。调用者不能再执行 `students.len()`。
2. `for student in move students` 消费列表，每轮拿到一个归本轮所有的学生。普通的 `for student in students` 只会借用元素。
3. `move student.name` 把姓名交给 Map。此时仍能读尚未移出的 `student.grade`，但不能再把原学生当作完整值使用。

这里省下了逐个克隆姓名的工作。Map 本身仍要分配存储、计算哈希并插入键。`move` 保证的是所有权转移，不能据此断言机器执行时一个字节都不搬。

在 Rust 中，将 `Vec<Student>` 按值传给 `into_scores(students)` 就会移动它。Blood 在这个调用点显式写出 `move`。Java 的普通方法签名无法强制调用者在传入 List 后放弃它。

## 4. Clone · 两个数据结构都需要自己的姓名

如果建完索引还要改名，就走第二章熟悉的路线。

```blood
priv fn index_scores(students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in students {
        scores.insert(student.name.clone(), student.grade)
    }
    scores
}
```

这里读到的 `student.name` 来自借用。`Map.insert` 要保存键，不能接管只读借来的字符串。`student.name.clone()` 给 Map 一个独立的 `str`，名字改掉后旧键仍然有效。

可以在本章目录里直接查方法签名。

```sh
blood show --sig std.Map.insert
blood show --docs std.Map.get_view std.Map.get_cloned
```

重点看 `insert` 的 `mut m`、`move k` 和 `move v`。分别表示修改 Map、接收键、接收值。实验 3 会让你看到去掉 `clone()` 时编译器指出的是哪一个参数。

**什么时候值得复制？** 如果新值要比借用活得久，或者复制后需要独立修改，复制有清楚的用途。若只是读长度或打印内容，可以先尝试借用。不要把本例中 `str.clone()` 的行为推到所有类型上，含有视图的结构体即使克隆，也可能仍然借用同一份底层数据。

## 5. Copy · 为什么分数不用显式 clone？

第二章的 `score` 是 `u64`。本章用只有一个 `u64` 字段的 `Grade` 包住它，显式派生 `Copy`。修改副本不会改变原分数。

```blood
let original = Grade { points: 90 }
let other = original
other.points = 100
assert original.points == 90
assert other.points == 100
```

`Copy` 是类型具备的能力，`clone()` 是在某处主动请求一份副本。即使 `Grade` 支持直接复制，`Student` 也不能直接派生 `Copy`，因为它还持有 `str`。即便刚好只存了两个汉字，类型规则也不会随字符串长度改变。

| 需求 | 本章写法 | 原值能否继续用 |
|---|---|---|
| 只读姓名 | `name_of(student)` | 可以读，视图使用完之前要避免冲突写入 |
| 保留两份姓名 | `student.name.clone()` | 可以，两个字符串可独立使用 |
| 把姓名交出去 | `move student.name` | 不能再读移出的字段 |
| 复制分数 | `let other = original`，类型为 `Grade` | 可以，修改副本不会影响原值 |

Rust 中的 `Grade` 写成 `#[derive(Clone, Copy)]`。Blood 0.0.22 对本例这种字段都可克隆的普通结构体已经提供了克隆能力，不要照搬 Rust 写成 `@derive(Clone)`。实验 6 的修正版可以直接调用 `first.clone()`。

## 6. View · 借用返回以后还能用多久？

```blood
priv fn name_of(student: Student) -> view str {
    student.name
}
```

`Borrow` 描述借用这个动作，`view str` 说明调用者拿到的是依赖原数据的只读视图。函数返回了，借用仍可能持续。这里姓名属于调用者提供的学生，编译器可以追踪它的来源。

```blood
let name = name_of(students[0])
std.sys.Stdio.write_out("改名前：$name\n")?
rename(mut students[0], "小林")
```

最后一次使用 `name` 是打印，所以之后可以改名。试着把打印挪到改名之后，旧视图就必须跨过写入。需要同时保留改名前后的名字时，可以先取得一个独立字符串。想把视图变成拥有的值，可以用 `to_owned()`；对本例的字符串也可以像实验 5 一样调用 `clone()`。

Blood 会追踪视图的来源和最后一次使用，常见的借用返回不必写 Rust 风格的 `'a`。Rust 版的 `fn name_of(student: &Student) -> &str` 在这里只有一个输入引用，也能省略生命周期标注。两种写法都不能把局部列表内部的借用带出函数。

### 回到 get_view 和 get_cloned

| 查询 | Blood 返回类型 | Rust 对应写法 |
|---|---|---|
| `scores.get_view(key)` | `Option<view Grade>` | `scores.get(key)` |
| `scores.get_cloned(key)` | `Option<Grade>` | `scores.get(key).cloned()` |

两者都要处理查不到键的情况。主程序中的 `.get()?` 从 Option 取出内部值，缺失时传播 `std.NotFound`。这一步可以结合[第 10 章](../10-option-result/)理解。

用字符串作值更容易看出差别。下面的测试先保存名字，再覆盖 Map 里的值。

```blood
let names: Map<u64, str> = Map.new()
names.insert(1, "小夏")
let saved = names.get_cloned(1).get()?
names.insert(1, "小林")
assert saved == "小夏"
assert names.get_view(1).get()? == "小林"
```

`saved` 是独立值。若第一次查询改成 `get_view`，最后仍要读它，写入时就会遇到借用冲突。只需要在修改前读一次时，可以把读取放到修改前，避免复制。

## 7. 把三种语言放在一起跑

[Java 17 源码](compare/Grades.java) 和 [Rust 源码](compare/grades.rs) 实现了同一个改名实验。装有 JDK 17+ 和支持 2021 edition 的 Rust 编译器时，在本章运行下面的脚本。它会编译三版程序并逐行比较输出，生成的 Java、Rust 文件位于临时目录。

```sh
./compare/run.sh
```

### 为什么 Java 没有 clone 也能保留旧索引？

```java
scores.put(s.name, s.grade);
var alias = students.get(0);
rename(alias, "小林");
```

Java 按值传参，这里复制的是引用值。`alias` 和列表里的元素指向同一个 Student。改名让学生的 `name` 字段指向另一个 String。旧 Map 仍持有原 String 的引用，而 String 本身不可变。Java 版的 Grade 也是只含一个基本类型字段的不可变 record。

如果 Grade 改成带可变字段的普通类，两个 Map 中保存同一对象的引用，再修改它的分数，两个 Map 都可能看到新分数。可以由此分清“复制引用”和“复制一份独立的成绩”。Java 的 `final` 约束变量重新赋值，不能替代独占借用检查。

### Rust 同样区分借用和移动

```rust
let old = index_scores(&students);
let name = name_of(&students[0]);
println!("改名前：{name}");
rename(&mut students[0], "小林");
let current = into_scores(students);
```

| 问题 | Java | Rust | Blood |
|---|---|---|---|
| 只读访问学生 | 传对象引用值，靠 API 约束修改 | `&Student` | 普通参数 `student: Student` |
| 修改原学生 | 持有可变对象的引用 | `&mut Student` | `mut student: Student` |
| 方法接管整个列表 | 普通类型签名不限制调用者后续使用 | 按值传入 `Vec<Student>` | `move students: Vec<Student>` |
| 拥有的字符串 | 持有不可变 String 引用 | `String` | `str` |
| 借用字符串 | 普通引用可使对象保持可达 | `&str` | `view str` |
| 复制分数 | 基本类型按值复制，record 变量复制引用 | `#[derive(Clone, Copy)]` | `@derive(Copy)` |

特别留意 `str` 这个名字。Rust 的 `&str` 对应此处的 `view str`。在 Blood 的局部变量和字段中，拥有字符串的 `str` 更接近 Rust 的 `String`。当它出现在普通形参里时，还要结合参数的借用方式来读。

## 8. 六个故意编译失败的实验

先打开错误版，预测编译器会标出哪一行，再运行相应命令。举例来说，第 4 题里创建视图和最后读视图都没问题，编译器标出的是夹在中间的 `push`。

```sh
cat labs/04-view.bad
./lab.sh 4
diff -u labs/04-view.bad labs/04-view.fixed
```

`diff` 找到差异会返回 1，这是正常行为。运行 `./lab.sh` 可以一次做完六题。[实验脚本](lab.sh) 在临时包内把错误版复制成 `main.blood`，确认 `blood check` 的诊断名称符合预期，再用修正版替换它，重新检查并实际运行。原题不会被改写，临时包退出后删除。若错误版意外通过、报了另一种错或修正版失败，脚本会返回非零状态。

| 运行 | 错误版 | 编译器诊断 | 修复要点 |
|---|---|---|---|
| `./lab.sh 1` | [修改只读参数](labs/01-read.bad) | `cannot_mutate_immutable_borrow` | [声明和调用都写 mut](labs/01-read.fixed) |
| `./lab.sh 2` | [移动后再读](labs/02-move.bad) | `use_after_move` | [要保留原值时传入副本](labs/02-move.fixed) |
| `./lab.sh 3` | [把借来的键存入 Map](labs/03-key.bad) | `convention_mismatch` | [克隆键供 Map 保存](labs/03-key.fixed) |
| `./lab.sh 4` | [旧视图跨过写入](labs/04-view.bad) | `live_view` | [在 push 前完成读取](labs/04-view.fixed) |
| `./lab.sh 5` | [返回局部列表的视图](labs/05-escape.bad) | `view_escapes` | [返回拥有的字符串](labs/05-escape.fixed) |
| `./lab.sh 6` | [给含 str 的类型派生 Copy](labs/06-copy.bad) | `invalid_copy` | [按需显式克隆](labs/06-copy.fixed) |

想亲手改错时，把一道题放进自己的练习包。下面的命令在本章目录执行，新建的练习包位于系统临时目录，方便你编辑和反复检查。这里保留 `lesson11` 命名空间与匹配的入口。

```sh
practice=$(mktemp -d)
cp package.blood "$practice/"
cp labs/04-view.bad "$practice/main.blood"
cd "$practice"
blood check
# 编辑当前目录的 main.blood，把最后一次读取移到 push 之前
blood check
blood run
```

## 9. 课后练习

1. **只读查询**。把主程序中的 `current.get_cloned` 改为 `current.get_view`。输出应完全相同。再试着在读取 `after.points` 之前向 `current` 插入新记录，应得到 `live_view`。把插入操作挪到打印之后，再检查一次。
2. **接管新名字**。另写一个 `rename_owned(mut student: Student, move new_name: str)`。把姓名移入字段。用一个本地字符串调用它，确认新名字正确；再在调用后读取旧变量，预测诊断并用 `blood check` 验证。
3. **为毕业班建立索引**。创建两名学生，分别给 `index_scores` 和 `into_scores` 建索引。断言两份索引都能读到相同分数。把两次调用调换顺序，解释为什么先消费名单会导致后一次调用失败。

最后试着回答第二章的问题。**原名单还要不要用？查询结果要不要在 Map 修改后继续独立存在？** 前一个问题决定建索引时该借用再克隆还是直接移动，后一个问题决定读值时选视图还是副本。
