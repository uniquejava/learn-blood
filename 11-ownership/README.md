# 11 · 给学生改名

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../10-option-result/) · [下一章](../12-closures/)

[只读借用和可变借用](#只读借用和可变借用) · [用 move 转移姓名](#用-move-转移姓名) · [六个编译错误](#六个编译错误) · [源码和练习](#源码和练习)

这一章专门攻克 Blood 最核心、也最让 Java 开发者觉得新鲜的规则：**所有权与借用**。我们拿一个“给学生改名、用姓名建成绩索引”的小例子做实验（这个学生成绩的场景最早出现在[第 2 章 · 学生成绩](../02-grades/)，不过这一章代码完全自成一体，直接单看这一篇也没问题），通过把“小夏”改名成“小林”，一次性摸清只读借用、`mut`、`move`、`clone` 和 `view` 各自在管什么。

## 留下原来的姓名

假如给学生改完名后，还想把旧名字打印出来确认一下，最稳妥的办法是用 `clone()` 提前留一份独立副本：

```blood
test "keep the old name" {
    let student = Student { name: "小夏", grade: Grade { points: 90 } }
    let old = student.name.clone()
    rename(mut student, "小林")
    assert old == "小夏"
    assert name_of(student) == "小林"
}
```

不妨试着把 `student.name.clone()` 换成只返回视图的 `name_of(student)`——只要最后还要去读 `old`，编译器就会把中间那次 `rename` 拦下来。因为 `name_of` 返回的视图还死死借用着原来的名字，在它彻底用完之前，谁也不能去改原字段。

## 用姓名查成绩

回想[第 2 章](../02-grades/)用姓名作键建成绩索引的场景。如果我们先把名单索引进旧表，再把“小夏”改名成“小林”，最后重新建一张新表，旧表里还能查到“小夏”吗？在本章目录跑一下 `blood run` 就能看到答案：

```text
改名前：小夏
旧索引：小夏 90
新索引：小林 90
```

之所以两边各查各的互不影响，是因为旧表建索引时专门复制了姓名，而新表是在改名之后建的，并且顺手直接接管了名单里的字符串。下面这张时间线可以帮你看清每一步的数据归属：

| 时刻 | 原名单 `students` | 旧索引 `old` | 新索引 `current` |
|---|---|---|---|
| 创建学生 | 小夏，90 | 尚未建立 | 尚未建立 |
| `index_scores(students)` | 小夏，90 | 小夏 → 90 | 尚未建立 |
| `rename(mut students[0], "小林")` | 小林，90 | 小夏 → 90 | 尚未建立 |
| `into_scores(move students)` | 原变量已移空 | 小夏 → 90 | 小林 → 90 |

## 所有权

```blood
@derive(Copy)
priv struct Grade { points: u64 }
priv struct Student { name: str, grade: Grade }
```

建好 `Vec<Student>` 之后，职责其实很分明：列表拥有每个学生，学生又拥有自己的姓名和分数。对于这类普通值，编译器完全根据所有权来安排什么时候释放资源——临时借去看看的人不用操心释放，也不可能靠攥着一个借用就强行把原数据留下来。

`Map` 需要长期、独立地保管键，所以传进来的姓名必须归它所有：如果原名单之后还要继续用，我们就复制一份姓名给它；要是原名单正好功成身退了，干脆把姓名直接 `move` 给 `Map` 就行。

## 只读借用和可变借用

盯着下面这三行调用，关键全在实参前面带没带关键字：

```blood
let old = index_scores(students)
rename(mut students[0], "小林")
let current = into_scores(move students)
```

| 函数声明写法 | 调用时的写法 | 被调用方拿到的权限 | 调用返回后 |
|---|---|---|---|
| `students: Vec<Student>` | `index_scores(students)` | 只读借用 | 原名单原封不动归调用者 |
| `mut student: Student` | `rename(mut students[0], …)` | 独占的可变借用，允许修改 | 调用者看到改名后的学生 |
| `move students: Vec<Student>` | `into_scores(move students)` | 彻底接管列表，可以拆走元素 | 原变量作废，不能再读（除非重新赋值） |

### 默认只读

看 `index_scores(students: Vec<Student>)` 的签名，表面上好像传了整个 `Vec`，其实 Blood 的普通参数默认都是**只读借用**——并不会一传参就把全班数据拷贝一遍。它相当于 Rust 里的切片借用 `&[Student]`，或者 Java 里传一个只准读的列表引用。

### 独占写入

```blood
priv fn rename(mut student: Student, new_name: str) {
    student.name = new_name.clone()
}
```

第一个参数带了 `mut`，说明允许改动传入的学生；第二个参数 `new_name` 没有修饰，只是借来一瞥。既然 `student` 要在函数返回之后继续留着这个新名字，就得自己留一份独立的所有权，所以这里写了 `new_name.clone()`。

顺带留心一个语法小习惯：调用普通函数时必须显式写 `rename(mut students[0], …)`，这样读代码的人一眼就知道实参可能会被改；而在 `scores.insert(...)` 这种点号方法上，接收者的可变借用会由编译器自动补上，不用多写 `mut`。另外，Blood 的局部变量用 `let` 声明后本来就可以重新赋值，不需要像 Rust 那样写 `let mut`。

### 多个读者与一个写者

好几个人同时读同一个姓名完全没问题；可一旦有人要改名，就必须等旧名字最后一次被读取完毕才行。不妨在本章跑一下 `./lab.sh 4`，直观对比把打印旧名字那一行放在改名前和改名后，编译器会怎么反应。

## 用 move 转移姓名

如果原名单后面再也用不上了，直接让新索引把名字接管过去最干脆：

```blood
priv fn into_scores(move students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in move students {
        scores.insert(move student.name, student.grade)
    }
    scores
}
```

短短几行里发生了三次所有权交接，可以逐个盯一下：

1. `into_scores(move students)` 把整个列表交给函数。这之后，调用方连 `students.len()` 都不能再调。
2. `for student in move students` 会一边遍历一边把列表拆空消费掉，每轮拿到的 `student` 都完全归本轮循环所有（普通 `for student in students` 则只是借用元素）。
3. `move student.name` 把姓名字段单独抽出来交给 `Map`。有意思的是，此时你依然能顺手去读还没被移走的 `student.grade`，但不能再把 `student` 当成完整结构体来用了。

这样做省掉了逐个克隆姓名的开销——当然，`Map` 本身分配桶位、算哈希和插入键值对的动作还是照常要做的，`move` 保证的是所有权层面的零复制交接，别把它理解成“机器执行时一个字节都不会搬”。

在 Rust 里，按值传递 `into_scores(students)` 会悄悄触发移动；Blood 则要求在调用点明明白白写出 `move`。至于 Java，普通方法签名根本拦不住调用方在传完 `List` 后继续使用它。

## 用 clone 复制姓名

如果建完索引之后，名单还要拿去干别的事，那就用[第 2 章](../02-grades/)那套“借用列表、克隆键”的写法：

```blood
priv fn index_scores(students: Vec<Student>) -> Map<str, Grade> {
    let scores: Map<str, Grade> = Map.new()
    for student in students {
        scores.insert(student.name.clone(), student.grade)
    }
    scores
}
```

这里读到的 `student.name` 来自只读借用，而 `Map.insert` 要把键存进表里，不能收一个借来的字符串，所以必须调用 `student.name.clone()` 拷贝一份独立的 `str` 交过去。也正因为这样，后面把学生改名成“小林”时，旧索引里的 `"小夏"` 才依然安然无恙。

想看标准库方法到底要什么权限，直接在本章目录查签名最直观：

```sh
blood show --sig std.Map.insert
blood show --docs std.Map.get_view std.Map.get_cloned
```

重点盯住 `insert` 签名里的 `mut m`、`move k` 和 `move v`：分别对应修改 Map、接管键、接管值。后面的实验 3 会让你亲眼看看，如果把这里的 `.clone()` 删掉，编译器会精准点名哪一个参数不合规矩。

**什么时候值得复制？** 只要新值需要活得比原借用更久，或者复制之后打算各自独立修改，用 `clone()` 就理所当然；如果只是看一眼长度或打印一下，先用借用往往更省事。另外别想当然以为所有类型的 `clone()` 都完全独立——如果某个结构体里本来就装着借用视图，哪怕把它克隆一份，里面指着的可能还是同一份底层数据。

## 复制分数

不同于[第 2 章](../02-grades/)直接拿 `u64` 存分数，这一章特意用只包着一个 `u64` 的 `Grade` 结构体来演示，并挂上 `@derive(Copy)`。拥有 `Copy` 能力的类型赋值时会自动拷贝一份，改新变量不会牵连原变量：

```blood
let original = Grade { points: 90 }
let other = original
other.points = 100
assert original.points == 90
assert other.points == 100
```

分清一对概念：`Copy` 是类型自带的“按位随手可复制”能力，而 `.clone()` 是你在某个地方主动开口要一份副本。哪怕 `Grade` 可以 `Copy`，`Student` 也无法直接派生 `Copy`，因为它肚子里装着 `str`——而且类型规则是一视同仁的，不会因为你只存了两个汉字就网开一面。

| 我想做什么 | 这一章的写法 | 原来的值还能接着用吗 |
|---|---|---|
| 只看一眼姓名 | `name_of(student)` | 可以读，但视图用完之前不能冲突修改 |
| 保留各自独立的两份姓名 | `student.name.clone()` | 可以，两边互不干扰 |
| 把姓名直接让给别人 | `move student.name` | 移出去的字段不能再读 |
| 复制一个分数 | `let other = original`（类型为 `Grade`） | 可以，改副本不影响原分数 |

顺带一提，Rust 写这类简单值类型通常会写 `#[derive(Clone, Copy)]`。而在 Blood 0.0.23 中，只要结构体的字段全都能克隆，普通结构体天然就已经能调 `.clone()` 了，可别照搬 Rust 去写 `@derive(Clone)`（看看实验 6 的修正版，里面直接就能调 `first.clone()`）。

## 返回姓名的只读视图

```blood
priv fn name_of(student: Student) -> view str {
    student.name
}
```

参数不加修饰默认就是借用，而返回值写成 `view str`，则是明确告诉调用方：你拿到的是一份依附于传入学生数据的只读视图。就算 `name_of` 已经返回了，只要调用方还在看这个 `view`，借用就还在持续——好在这里姓名属于调用者手里那位学生，编译器完全追得清它的来龙去脉。

```blood
let name = name_of(students[0])
std.sys.Stdio.write_out("改名前：$name\n")?
rename(mut students[0], "小林")
```

最后一次用到 `name` 是打印那一行，所以打印完紧接着就可以放心改名。如果你试着把打印那句挪到 `rename` 后面去，旧视图就得横跨一次写入操作，编译器立刻会阻止你。要是确实需要同时留着新旧两个名字，像前面那样拿一个独立字符串就行——把视图转成拥有所有权的值可以用 `to_owned()`，对本例的字符串也可以像实验 5 一样直接 `.clone()`。

因为 Blood 会自动追踪视图的来源和最后一次使用位置，这种单输入借用的函数连 Rust 风格的生命周期 `'a` 都不用写（其实 Rust 版的 `fn name_of(student: &Student) -> &str` 在只有一个输入引用时也同样可以省略）。当然，不管哪门语言，都绝对不允许把函数里面局部列表的视图带出函数之外。

### 回到 get_view 和 get_cloned

| 查询方式 | Blood 返回类型 | Rust 中对应的写法 |
|---|---|---|
| `scores.get_view(key)` | `Option<view Grade>` | `scores.get(key)` |
| `scores.get_cloned(key)` | `Option<Grade>` | `scores.get(key).cloned()` |

两种写法都要先处理“万一没查到键”的情况——主程序里跟在后面的 `.get()?` 就是从 `Option` 里拆出值，没找到则传播 `std.NotFound`（这和[第 10 章](../10-option-result/)是一脉相承的）。

把值换成字符串，两者的差异会更刺眼。下面这段测试先保存旧名字，再把同一个键改写成新名字：

```blood
let names: Map<u64, str> = Map.new()
names.insert(1, "小夏")
let saved = names.get_cloned(1).get()?
names.insert(1, "小林")
assert saved == "小夏"
assert names.get_view(1).get()? == "小林"
```

这里的 `saved` 是克隆出来的独立值，所以后续改 `names` 完全不影响它。要是你把第一处查询改成 `get_view`，最后还要去 `assert saved == "小夏"`，中间往 `names` 里写入就会直接撞上借用冲突。记住一个简单原则：只在修改前读一次的，把读取放到修改之前就能省下克隆；需要跨过修改继续留着的，老老实实拿独立副本。

## Java 和 Rust 对照

[Java 17 源码](compare/Grades.java) 和 [Rust 源码](compare/grades.rs) 也实现了完全一样的改名实验。只要你电脑上装了 JDK 17+ 和支持 2021 edition 的 Rust 工具链，在本章目录运行下面这个脚本，它就会把三版程序一起编译跑通并逐行比对输出（生成的临时文件放在系统临时目录里，不会弄脏仓库）：

```sh
./compare/run.sh
```

### 为什么 Java 没有 clone 也能保留旧索引？

```java
scores.put(s.name, s.grade);
var alias = students.get(0);
rename(alias, "小林");
```

Java 传参传递的是引用的值，所以 `alias` 和列表第 0 项指向的是同一个 `Student` 对象。改名动作其实是让该学生的 `name` 字段改指向另一个新的 `String` 对象；而旧 `Map` 里抓着的依然是原来的 `String` 引用，加上 `String` 本身不可变，旧索引自然也就保住了。Java 版的 `Grade` 也一样是个只有基本类型字段的不可变 `record`。

可一旦把 `Grade` 换成带可变字段的普通类，两个 `Map` 里存着同一个对象引用，哪边一改分数，另一边立刻跟着变——想清楚这一点，就能瞬间分清“复制引用”和“复制一份独立成绩”的区别了。Java 的 `final` 只能管住变量本身不再重新赋值，管不住可变对象内部的修改，也替代不了独占借用检查。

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
| 借用的字符串 | 普通引用（对象只要可达就不会回收） | `&str` | `view str` |
| 复制分数 | 基本类型按值复制，`record` 复制引用 | `#[derive(Clone, Copy)]` | `@derive(Copy)` |

特别留意 `str` 这个名字撞车坑！Rust 里的 `&str` 对应的其实是 Blood 里的 `view str`；而在 Blood 的局部变量和结构体字段里，拥有完整所有权的 `str` 反倒更接近 Rust 的 `String`。至于它出现在普通函数形参里时，记得再结合“默认借用”的规则来看。

## 六个编译错误

学所有权光看不练容易一知半解，最好的老师就是编译器报错。挑一题先看错误版源码，心里猜猜编译器会在哪一行亮红灯，再运行 `./lab.sh` 印证一下。比如第 4 题，建视图和最后读视图明明都无辜，编译器真正点名的是夹在中间的那次 `push`：

```sh
cat labs/04-view.bad
./lab.sh 4
diff -u labs/04-view.bad labs/04-view.fixed
```

（`diff` 发现两份文件不一样时会返回退出码 1，属于正常现象。）直接运行 `./lab.sh` 可以把六道题一口气过一遍。[实验脚本](lab.sh)会在临时包里先把错误版拷成 `main.blood`，核对 `blood check` 的诊断名是不是符合预期，接着换成修正版重新检查并跑通，全程不会改动原文件，跑完还会自动清理临时包；如果错误版意外编过了、报了别的错或者修正版挂了，脚本会返回非零状态提醒你。

| 运行命令 | 故意写错的代码 | 编译器诊断 | 怎么修好它 |
|---|---|---|---|
| `./lab.sh 1` | [修改只读参数](labs/01-read.bad) | `cannot_mutate_immutable_borrow` | [声明和调用都加上 `mut`](labs/01-read.fixed) |
| `./lab.sh 2` | [移动之后还想读](labs/02-move.bad) | `use_after_move` | [还要保留原值就传副本](labs/02-move.fixed) |
| `./lab.sh 3` | [把借来的键直接塞进 Map](labs/03-key.bad) | `convention_mismatch` | [克隆一份键给 Map 保管](labs/03-key.fixed) |
| `./lab.sh 4` | [旧视图横跨一次写入](labs/04-view.bad) | `live_view` | [赶在 `push` 之前完成读取](labs/04-view.fixed) |
| `./lab.sh 5` | [把局部列表的视图带出函数](labs/05-escape.bad) | `view_escapes` | [改回拥有所有权的字符串](labs/05-escape.fixed) |
| `./lab.sh 6` | [给带 `str` 的类型派生 `Copy`](labs/06-copy.bad) | `invalid_copy` | [需要副本时显式 `.clone()`](labs/06-copy.fixed) |

如果想亲手改代码玩一玩，可以照下面这样把其中一题拷贝到临时练习包里（用相同的 `package.blood` 保留 `lesson11` 命名空间和入口），随改随测：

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

## 源码和练习

[Blood 源码](main.blood) · [六个测试](ownership_tests.blood) · [Java](compare/Grades.java) · [Rust](compare/grades.rs)

1. **改用只读视图查新表**：把主程序里的 `current.get_cloned` 换成 `current.get_view`，此时终端输出应该分毫不差。接着故意在读取 `after.points` 之前往 `current` 里插一条新记录，看看编译器是不是如约报出 `live_view`；再把插入挪到打印之后重新检查一遍。
2. **接管新名字**：另写一个 `rename_owned(mut student: Student, move new_name: str)`，直接把传入的新姓名移进字段里。用一个局部字符串调用它并验证改名成功，然后再试着在调用后读取那个旧变量——先猜一下会触发什么诊断，再用 `blood check` 验证。
3. **给毕业班建两份索引**：造两个学生，依次用 `index_scores` 和 `into_scores` 建索引，断言两边都能查到同样的分数。接着把两次调用颠倒顺序试试，用自己的话解释为什么先消费掉名单会导致后面那次编不过。

最后留两个在日常写代码时随时用得上的问题（在[第 2 章](../02-grades/)建索引时其实就埋下了伏笔）：**原名单之后还要不要继续用？查出来的结果要不要在 Map 改动之后继续独立活着？** 前一个问题决定了建索引时是该借用再克隆还是直接移动，后一个问题则决定了查表时该拿 `view` 还是 `cloned`。
