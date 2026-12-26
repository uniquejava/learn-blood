# 11 · 给学生改名

[目录](../README.md#章节目录) · [上一章](../10-option-result/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../12-closures/)

这一章专门攻克 Blood 最核心、也最让 Java 开发者觉得新鲜的规则：**所有权与借用**。我们拿一个“给学生改名、用姓名建成绩索引”的小例子做实验（这个学生成绩的场景最早出现在[第 02 章 · 学生成绩](../02-grades/)，不过这一章代码完全自成一体，直接单看这一篇也没问题），通过把“小夏”改名成“小林”，一次性摸清只读借用、`mut`、`move`、`clone` 和 `view` 各自在管什么。

## 先看成品效果

如果我们先把名单索引进旧表 `old`，再打印一次原姓名，接着把“小夏”改名成“小林”，最后把名单移交给新表 `current`，旧表里还能查到“小夏”吗？成品程序运行后会打出：

```text
改名前：小夏
旧索引：小夏 90
新索引：小林 90
```

之所以两边各查各的互不影响，是因为旧表建索引时专门复制了姓名，而新表是在改名之后建的，并且直接接管了名单里的字符串。下面这张时间线可以帮你看清每一步的数据归属：

| 时刻 | 原名单 `students` | 旧索引 `old` | 新索引 `current` |
|---|---|---|---|
| 创建学生 | 小夏，90 | 尚未建立 | 尚未建立 |
| `index_scores(students)` | 小夏，90 | 小夏 → 90 | 尚未建立 |
| `rename(mut students[0], "小林")` | 小林，90 | 小夏 → 90 | 尚未建立 |
| `into_scores(move students)` | 原变量已移空 | 小夏 → 90 | 小林 → 90 |

想提前运行成品？可以在 `solution/` 里试一把：

```sh
cd 11-ownership/solution
blood run
```

看完记得回到 `11-ownership/`，我们从 `starter/` 起步，先写通代码，再通过六个刻意设计好的编译错误把所有权规则彻底摸透。

---

## 准备工作：认识目录结构并确认起点

打开 [11-ownership/](.)，除了 [starter/](starter/) 和 [solution/](solution/)，这一章还多了一套编译错误实验和跨语言对照目录：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson11`、入口 `lesson11.main` 和工具链版本 `0.0.23`。
- [starter/main.blood](starter/main.blood)：源码骨架，**已经提前保留好了 `@derive(Copy) priv struct Grade { points: u64 }` 和 `priv struct Student { name: str, grade: Grade }`**，以及 `TODO(Step 1)` ~ `TODO(Step 3)`。
- [starter/ownership_tests.blood](starter/ownership_tests.blood)：独立测试文件，包含 6 条分步单元测试（涵盖视图结束时机、`Copy` 独立性、`clone` 编辑、新旧索引互不干扰、`get_cloned` 跨越修改、空班级）。
- [lab.sh](lab.sh) 与 [labs/](labs/)：六个“故意写错 + 对应修正”的所有权编译错误实验（位于章根目录）。
- [compare/](compare/)：[Grades.java](compare/Grades.java)、[grades.rs](compare/grades.rs) 与对照脚本 [compare/run.sh](compare/run.sh)。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 11-ownership/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 6 条分步测试：

- `@tag("step1")`：`a view ends before rename`、`copying a grade keeps the original independent`、`clone a name before editing it`
- `@tag("step2")`：`old and new maps keep different keys`、`a cloned string survives replacing the map value`、`both routes accept an empty class`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `name_of` 和 `rename`——理解只读视图、可变借用与 `Copy`

先看一下 [starter/main.blood](starter/main.blood) 顶部已经为你准备好的两个结构体：

```rust
// 只包含可直接复制的分数。姓名单独由 Student 持有。
@derive(Copy)
priv struct Grade { points: u64 }
priv struct Student { name: str, grade: Grade }
```

建好 `Vec<Student>` 之后，列表拥有每个学生，学生又拥有自己的姓名和分数。`Grade` 挂上了 `@derive(Copy)`，赋值时会自动按位拷贝一份，改新变量不会牵连原变量；而 `Student` 里面装着 `str`，不能派生 `Copy`（也不需要手动写 `@derive(Clone)`，在 Blood 0.0.23 中只要字段都可克隆，普通结构体天然支持 `.clone()`）。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `name_of` 和 `rename` 函数。

### 写什么

补全 `name_of` 和 `rename`：

```rust
// 一次只读借用，返回的视图仍借用传入的学生。
priv fn name_of(student: Student) -> view str {
    student.name
}

priv fn rename(mut student: Student, new_name: str) {
    student.name = new_name.clone()
}
```

### 为什么这样写

1. **普通参数默认就是只读借用**：`name_of(student: Student)` 表面上写着 `Student`，实际上并不会在传参时把整个结构体拷贝一遍——Blood 的普通形参默认都是只读借用。
2. **返回 `view str` 追踪借用终点**：`-> view str` 告诉编译器：返回的视图依附于传入的 `student`。只要调用方还在使用这个视图，谁也不能修改 `student`；一旦最后一次读取视图结束，紧接着就能调用 `rename(mut student, ...)`！而且因为只有一个输入借用，Blood 会自动追踪来源，连 Rust 风格的生命周期 `'a` 都不用写。
3. **显式可变借用 `mut`**：我们在[第 04 章](../04-todo/)见过，修改入参时不仅函数签名要写 `mut student: Student`，调用处也必须显式写出 `rename(mut student, "小林")`（只有点号方法调用如 `label.push("同学")` 由编译器自动处理可变借用）。同时注意，`new_name` 只是只读借用，而 `student` 在函数返回后还要长期持有新姓名，所以必须写 `new_name.clone()`。

### 怎么验证

在 `11-ownership/starter` 目录下运行第 1 步的 3 条测试：

```sh
blood test --tag step1
```

预期 3 条测试全部通过（分别验证：视图读取完才能 `rename`、`Grade` 赋值后互相独立、`.clone()` 之后再 `.push()` 不影响原字符串）。

> **常见小坑**
> - 如果在 `rename` 里漏掉 `.clone()` 直接写 `student.name = new_name`，编译器会拒绝把借来的 `new_name` 直接塞进拥有所有权的字段里。

---

## Step 2：实现 `index_scores` 和 `into_scores`——对比 `clone` 与 `move` 两条建表路线

当我们要把全班成绩建进 `Map<str, Grade>` 时，`Map` 需要长期、独立地保管键。这时就有两条路线可选：原名单之后还要用的，用路线 A（借用 + `clone`）；原名单功成身退不再用的，用路线 B（`move` 彻底接管）。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `index_scores` 和 `into_scores` 函数。

### 写什么

补全这两个建索引函数：

```rust
// 路线 A：原名单还要用，因此复制姓名，让 Map 拥有自己的键。
priv fn index_scores(students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in students {
        scores.insert(student.name.clone(), student.grade)
    }
    scores
}

// 路线 B：接管名单，逐个取走学生，不再复制姓名。
priv fn into_scores(move students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in move students {
        scores.insert(move student.name, student.grade)
    }
    scores
}
```

### 为什么这样写

1. **路线 A（借用列表 + 复制键）**：这和我们在[第 02 章](../02-grades/)用过的写法完全一样。遍历只读借来的 `students` 时，`student.name` 也是借用，而 `Map.insert` 要求接管键的所有权（运行 `blood show --sig std.Map.insert` 可以看到签名里的 `mut m`、`move k`、`move v`），所以必须写 `student.name.clone()`。`student.grade` 因为 `Grade` 实现了 `Copy`，直接按值复制即可。
2. **路线 B（三次 `move` 接管列表）**：
   - `into_scores(move students)` 把整个列表的所有权交给函数；调用后原来的 `students` 变量作废，连 `students.len()` 都不能再调。
   - `for student in move students` 一边遍历一边拆空列表，每轮拿到的 `student` 完全归本轮循环所有。
   - `move student.name` 把姓名字段单独抽出来移进 `Map`——此时你依然能去读还没被移走的 `student.grade`，但不能再把 `student` 当成完整结构体来用。
3. **如何记住两条路线**：`move` 保证的是所有权层面的零复制交接（当然 `Map` 分配桶位、算哈希的动作照常要做）。以后遇到建索引场景，只需问自己一句：**“原名单之后还要不要继续用？”** 要用就借用加 `clone`，不用就 `move`。

### 怎么验证

运行第 2 步的 3 条测试：

```sh
blood test --tag step2
```

预期 3 条测试全部通过（`"old and new maps keep different keys"`、`"a cloned string survives replacing the map value"`、`"both routes accept an empty class"`）。

> **常见小坑**
> - 在 `index_scores` 里如果忘了 `.clone()`，会触发 `convention_mismatch` 诊断（第 3 号实验专门演示的就是它）。
> - 在 `into_scores` 的 `for` 循环里如果漏写了 `move`（写成 `for student in students`），`move student.name` 就无法从只读借用里移出字段。

---

## Step 3：实现 `main`——串联视图、`rename`、`get_view` 与 `get_cloned`

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

```rust
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError, std.NotFound } {
    let students: Vec<Student> = [Student { name: "小夏", grade: Grade { points: 90 } }]
    let old = index_scores(students)
    let name = name_of(students[0])
    std.sys.Stdio.write_out("改名前：$name\n")?

    // name 的最后一次使用已结束，可以修改原名单了。
    rename(mut students[0], "小林")
    let current = into_scores(move students)

    let before = old.get_view("小夏").get()?
    let after = current.get_cloned("小林").get()?
    std.sys.Stdio.write_out("旧索引：小夏 ${before.points}\n")?
    std.sys.Stdio.write_out("新索引：小林 ${after.points}\n")?
}
```

### 为什么这样写

1. **三段权限一览**：

   | 代码行 | 被调用方拿到的权限 | 调用返回后 |
   |---|---|---|
   | `index_scores(students)` | 只读借用 | `students` 原封不动归调用者 |
   | `rename(mut students[0], "小林")` | 独占可变借用 | `students[0]` 变成改名后的学生 |
   | `into_scores(move students)` | 彻底接管列表 | `students` 已移空，不能再读 |

2. **`name` 的生命周期恰好在这里结束**：`name` 在 `write_out("改名前：$name\n")` 之后再也没有被用到，所以紧接着 `rename(mut students[0], "小林")` 可以顺利通过编译。要是你把打印那句挪到 `rename` 后面去，旧视图就会横跨一次写入操作，立刻被编译器拦住。
3. **`get_view` vs `get_cloned`**：`old.get_view("小夏")` 返回 `Option<view Grade>`（不复制值，依附于 `old`），`current.get_cloned("小林")` 返回 `Option<Grade>`（克隆出独立的值）。我们在[第 10 章](../10-option-result/)用过 `?` 处理可选或失败值；这里 `.get()?` 把 `Option` 拆开，如果键不存在就向上传播 `std.NotFound`。记住第二个日常法则：**“查出来的结果要不要在 Map 改动之后继续独立活着？”** 只看一眼的用 `get_view`，需要跨过后续修改继续保留的用 `get_cloned`。

### 怎么验证

```sh
blood check
blood run
```

预期终端输出：

```text
改名前：小夏
旧索引：小夏 90
新索引：小林 90
```

---

## 动手实验：用 `./lab.sh` 看懂六个编译错误

学所有权光看成功的代码容易一知半解，最好的老师就是编译器报错。回到章根目录 `11-ownership/`，挑一题先看错误版源码，心里猜猜编译器会在哪一行亮红灯，再运行 `./lab.sh` 印证一下：

```sh
cd /Users/cyper/code/blood-projects/learn-blood/11-ownership
# （或者从 starter/ 执行 cd .. 回到 11-ownership/）
cat labs/04-view.bad
./lab.sh 4
diff -u labs/04-view.bad labs/04-view.fixed
```

（`diff` 发现两份文件不一样时会返回退出码 1，属于正常现象。）直接运行 `./lab.sh` 可以把六道题一口气过一遍。[lab.sh](lab.sh) 会在临时目录里先把错误版拷成 `main.blood`，核对 `blood check` 的诊断名是不是符合预期，接着换成修正版重新检查并跑通，全程不会改动原文件，跑完还会自动清理临时目录。

| 运行命令 | 故意写错的代码 | 编译器诊断 | 怎么修好它 |
|---|---|---|---|
| `./lab.sh 1` | [修改只读参数](labs/01-read.bad) | `cannot_mutate_immutable_borrow` | [声明和调用都加上 `mut`](labs/01-read.fixed) |
| `./lab.sh 2` | [移动之后还想读](labs/02-move.bad) | `use_after_move` | [还要保留原值就传副本](labs/02-move.fixed) |
| `./lab.sh 3` | [把借来的键直接塞进 Map](labs/03-key.bad) | `convention_mismatch` | [克隆一份键给 Map 保管](labs/03-key.fixed) |
| `./lab.sh 4` | [旧视图横跨一次写入](labs/04-view.bad) | `live_view` | [赶在 `push` 之前完成读取](labs/04-view.fixed) |
| `./lab.sh 5` | [把局部列表的视图带出函数](labs/05-escape.bad) | `view_escapes` | [改回拥有所有权的字符串](labs/05-escape.fixed) |
| `./lab.sh 6` | [给带 `str` 的类型派生 `Copy`](labs/06-copy.bad) | `invalid_copy` | [需要副本时显式 `.clone()`](labs/06-copy.fixed) |

如果你想亲手改其中一题的报错代码玩一玩，可以拷贝到临时练习包里随改随测：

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

---

## 最终验收

回到 `11-ownership/starter/` 目录下跑完所有门禁检查：

```sh
cd starter
blood test
blood check
blood lint main.blood
blood lint ownership_tests.blood
blood build
```

6 条测试全部通过、所有静态检查和构建都绿灯后，回到 `11-ownership/` 对比 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru starter solution
```

---

## Java / Rust 对照

[Grades.java](compare/Grades.java) 和 [grades.rs](compare/grades.rs) 实现了与本章完全一样的改名实验。只要电脑上装了 JDK 17+ 和 Rust 2021+ 工具链，在 `11-ownership/` 根目录运行对照脚本，就会把三门语言一起编译运行并逐行比对输出：

```sh
# 用参考答案 solution/ 与 Java、Rust 对照
./compare/run.sh

# 用你自己写好的 starter/ 代码与 Java、Rust 对照
./compare/run.sh starter
```

### 为什么 Java 没有 `clone` 也能保留旧索引？

```java
scores.put(s.name, s.grade);
var alias = students.get(0);
rename(alias, "小林");
```

Java 传参传递的是引用的值，所以 `alias` 和列表第 0 项指向同一个 `Student` 对象。改名动作让该学生的 `name` 字段改指向另一个新 `String`；而旧 `Map` 里抓着的依然是原来的 `String` 引用，加上 `String` 本身不可变，旧索引自然保住了。Java 版的 `Grade` 也是只带基本类型字段的不可变 `record`。可一旦把 `Grade` 换成带可变字段的普通类，两个 `Map` 里存着同一个对象引用，哪边一改分数，另一边立刻跟着变——Java 的 `final` 管不住可变对象内部修改，也替代不了独占借用检查。

### Rust 同样区分借用和移动

```rust
let old = index_scores(&students);
let name = name_of(&students[0]);
println!("改名前：{name}");
rename(&mut students[0], "小林");
let current = into_scores(students);
```

| 要表达的意思 | Java | Rust | Blood |
|---|---|---|---|
| 只读访问学生 | 传对象引用值，靠 API 约定不乱改 | `&Student` | 普通参数 `student: Student` |
| 修改原学生 | 传可变对象引用 | `&mut Student` | `mut student: Student` |
| 方法接管整个列表 | 普通签名拦不住调用方继续用 | 按值传 `Vec<Student>` | `move students: Vec<Student>` |
| 拥有所有权的字符串 | 持有不可变 `String` 引用 | `String` | `str` |
| 借用的字符串 | 普通引用（对象可达即不回收） | `&str` | `view str` |
| 复制分数 | 基本类型按值复制，`record` 复制引用 | `#[derive(Clone, Copy)]` | `@derive(Copy)` |

特别留意 `str` 这个名字撞车坑！Rust 里的 `&str` 对应的其实是 Blood 里的 `view str`；而在 Blood 的局部变量和结构体字段里，拥有完整所有权的 `str` 反倒更接近 Rust 的 `String`。

---

## 课后挑战

做完主流程与六个实验后，试着直接在 `starter/` 里挑战下面三个练习：

1. **改用只读视图查新表**：把 `starter/main.blood` 里的 `current.get_cloned` 换成 `current.get_view`，跑 `blood run` 确认输出分毫不差。接着故意在读取 `after.points` 之前往 `current` 里插一条新记录，看看编译器是不是如约报出 `live_view`；再把插入挪到打印之后重新跑通 `blood check`。
2. **接管新名字**：在 `starter/main.blood` 另写一个 `rename_owned(mut student: Student, move new_name: str)`，直接把传入的新姓名 `move` 进字段里（不再 `.clone()`）。用一个局部字符串变量调用它并在 `ownership_tests.blood` 验证改名成功；然后再试着在调用后读取那个旧变量，先猜一下会触发什么诊断，再用 `blood check` 验证。
3. **给毕业班建两份索引**：在 `ownership_tests.blood` 造两个学生，依次用 `index_scores` 和 `into_scores` 建索引，断言两边都能查到同样的分数。接着把两次调用颠倒顺序试试，用自己的话解释为什么先消费掉名单会导致后面那次编不过。
