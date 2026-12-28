# 02 · 学生成绩

[目录](../README.md#章节目录) · [上一章](../01-guess/) · [动手练习](#动手练习) · [下一章](../03-config/)

小林考了 85 分，小夏考了 90 分。我们把两条成绩录入程序，先算出平均分，再按姓名查小夏的分数。

```text
平均分（取整） 87
小夏 90
```

## 先算全班平均分

一条成绩由姓名和分数组成。在 Java 里，可以把这条记录声明为 `record Student(String name, long score)`。在 Blood 里用 `struct` 声明这两个字段，再用 `Student { ... }` 构造每条记录。字段的名字直接写在值旁边。

```rust
priv struct Student { name: str, score: u64 }
```

```rust
let classroom: Vec<Student> = [
    Student { name: "小林", score: 85 },
    Student { name: "小夏", score: 90 },
]
```

`Vec<Student>` 是可以增长的列表，大致相当于 Java 的 `ArrayList<Student>`。Blood 的方括号字面量可以构造定长数组，也可以构造 `Vec`。这里由左侧的类型标注选定 `Vec<Student>`。

只要表里有成绩，把分数累加后除以人数就够了。两条记录的总分是 175，两个 `u64` 相除舍掉余数，结果为 87。

假如成绩还没录入，人数是 0，照算就会除零。返回 0 也说不清楚，因为全班都考 0 分时，平均分确实是 0。上一章把无法解析的数字暂记为 0，利用的是猜测范围从 1 开始。成绩表里，0 已经有了含义。用 `Option<u64>` 就能把「没有平均分」和「平均分为 0」分开。

```rust
priv fn average(classroom: Vec<Student>) -> Option<u64> {
    if classroom.is_empty() { return .None }
    let total: u64 = 0
    for student in classroom { total += student.score }
    .Some(total / classroom.len())
}
```

空表返回 `.None`，两个零分返回 `.Some(0)`，开头那张表返回 `.Some(87)`。`let` 声明的局部变量可以重新赋值，所以循环里可以累加 `total`。

算完平均分，还要拿同一张表去查小夏的成绩。这里的 `classroom: Vec<Student>` 默认让函数只读借用列表。`average` 在调用期间能遍历它，调用结束后，原列表仍由调用方使用。

## 从顺序查找到按姓名建索引

如果只查一次小夏的成绩，遍历名单，返回第一条匹配记录的分数就够了。这里的 `==` 直接比较两个 `str` 的内容，相当于 Java 字符串的 `equals`。

```rust
priv fn find_score(classroom: Vec<Student>, name: str) -> Option<u64> {
    for student in classroom {
        if student.name == name { return .Some(student.score) }
    }
    .None
}
```

这份名单只有两个人。如果程序会反复按姓名查分，每次从头找就要反复比较同一批姓名。可以提前遍历一遍，用 `Map<str, u64>` 建一份索引，查询时直接传姓名。代价是索引也要占空间，每次改动成绩表时还得让索引跟着更新。

```rust
priv fn index_scores(classroom: Vec<Student>) -> Map<str, u64> {
    let scores: Map<str, u64> = Map.new()
    for student in classroom {
        scores.insert(student.name.clone(), student.score)
    }
    scores
}
```

`Map.new()` 构造空表。这一行由左侧类型指定键是 `str`，值是 `u64`。调用 `scores.insert(...)` 时，编译器会把 `scores` 可变地借给方法。上一章把缓冲区传给普通函数，需要在参数前写 `mut`。用点号调用方法时，接收者的这次借用由编译器处理。

Java 的 `map.put(student.name(), student.score())` 可以把同一个 `String` 对象的引用交给 Map。Blood 的 `insert` 会取得键的所有权，而 `index_scores` 只读借用了原名单，不能把里面的姓名移走。`student.name.clone()` 给索引一份独立的键，原成绩表仍然完整。分数是可以直接复制的 `u64`，所以照常传 `student.score`。[第 11 章](../11-ownership/)会接着讨论，原名单用完以后能不能省掉这次复制。

索引建好后，`scores.get_cloned("小夏")` 查到键就返回 `.Some(90)`，其中的分数是独立的值。查一个没录入的名字则返回 `.None`。如果小林考的是 0 分，查小林仍会得到 `.Some(0)`。

这里也能写 `scores.get_cloned(name) ?? 0`。上一章的 `??` 在解析失败时选用默认值，这次左边是 `Option`，只有遇到 `.None` 才取默认值。一旦这样写，报表里的「查不到」和「零分」就都成了 0。

### 两位学生同名时会查到谁

把小林也改叫小夏，分数仍是先录 85，再录 90。顺序查找在第一条记录处就返回 85。建索引时，第二次 `insert` 更新同一个键，查到的是 90。原来的两条成绩都还在 `Vec` 中，平均分依然是 87。

| 操作 | 原名单 | 两人都叫小夏 |
|---|---:|---:|
| 计算平均分 | 87 | 87 |
| 遍历名单，匹配到小夏就返回 | 90 | 85 |
| 先建姓名索引，再查小夏 | 90 | 90 |

只有姓名唯一时，这两个查询才会指向同一条成绩。实际的成绩系统通常会用学号这样的唯一标识做索引。这里保留姓名作为键，以便观察一张 Map 怎样处理重复插入。

## 打印查到的值

回到开头那份不同名的成绩表。程序分别读取平均分和小夏的成绩，只有拿到值才打印相应的一行。

```rust
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    let classroom: Vec<Student> = [
        Student { name: "小林", score: 85 },
        Student { name: "小夏", score: 90 },
    ]
    let scores = index_scores(classroom)
    if average(classroom) is .Some(mean) {
        std.sys.Stdio.write_out("平均分（取整） $mean\n")?
    }
    if scores.get_cloned("小夏") is .Some(score) {
        std.sys.Stdio.write_out("小夏 $score\n")?
    }
}
```

`if average(classroom) is .Some(mean)` 一次完成检验和取值。结果是 `.Some(87)` 时，分支里的 `mean` 就是 87。结果是 `.None` 时，这个分支不执行。第二个 `if` 同样处理查询结果。如果删掉小夏的记录，第一行会变成「平均分（取整） 85」，第二行消失。如果把她的分数改成 0，第二行依旧会打印「小夏 0」。

统计和查询到这里都只读内存。只有打印的两行用到第一章见过的 `std.sys.Stdio`，所以 `main` 才声明这个服务，并用 `?` 传播写入错误。

## 动手练习

用 [Blood 0.0.25](../README.md#快速上手)，从仓库根目录进入[练习包](starter/)。三个待完成的函数和四条测试都在 [starter/main.blood](starter/main.blood)。

```sh
cd 02-grades/starter
blood check
blood test --list
blood test --tag step1
```

初始代码能通过静态检查，列出 4 条测试。`average` 暂时始终返回 `.None`，所以最后一条命令选中的两条测试中，空成绩表那条已经通过，有成绩那条会失败。

| 位置 | 完成后的行为 | 验证 |
|---|---|---|
| `TODO(Step 1)` · `average` | 空表返回 `.None`，85 分和 90 分的平均值返回 `.Some(87)` | `blood test --tag step1`，2 条通过 |
| `TODO(Step 2)` · `index_scores` | 零分查出 `.Some(0)`，未录入的姓名查出 `.None`。同名时可查到后录入的分数 | `blood test --tag step2`，2 条通过 |
| `TODO(Step 3)` · `main` | 创建开头那两条成绩，打印「平均分（取整） 87」和「小夏 90」 | `blood run` |

第二组测试同时检查平均分，先完成 `average` 再跑这一组。第三步用程序输出验收，前两组测试都能在 `main` 还是空的时候通过。

```sh
blood test
blood check
blood lint main.blood
blood build
```

完成后应有 4 条测试通过，其余三条命令也应成功。可用 `diff -u main.blood ../solution/main.blood` 对照[参考实现](solution/main.blood)中的三个函数。练习包包含专门验证平均分取整和同名覆盖的测试，参考包共有 2 条测试，也没有分步标签。

### 用学号区分同名学生

给 `Student` 增加 `id: str`，改用学号建索引，并把原来按姓名查询的调用和断言一起改掉。从测试里的两条小夏记录出发，保留姓名和分数，分别给 85 分和 90 分的记录分配学号 `"01"`、`"02"`。写一条测试，验证能分别查出 `.Some(85)` 和 `.Some(90)`，平均分还是 `.Some(87)`。修改结构体时，也要给其他构造 `Student` 的地方补上 `id`。

### 统计及格人数

写一个 `passing_count(classroom: Vec<Student>) -> u64`，统计成绩达到 60 分的人数。用 59、60、100 三条成绩检查门槛，预期返回 2。给它空列表，预期返回 0。平均分要用 `.None` 表示空表，但在这里，空表的及格人数有明确的值。

[上一章 · 猜数字](../01-guess/) · [目录](../README.md#章节目录) · [下一章 · 读写 JSON 配置](../03-config/)
