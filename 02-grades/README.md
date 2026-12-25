# 02 · 学生成绩

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../01-guess/) · [源码](main.blood) · [下一章](../03-config/)

这一章用一份简单的学生成绩单，带你上手 Blood 最常用的两个集合：`Vec`（列表）和 `Map`（字典），顺便看看怎么用 `Option` 把“考了 0 分”和“根本没参加考试”清清楚楚地区分开。

## 按姓名查分数

假设小夏考了 0 分，而小林根本没来参加考试。用 `Map` 来查成绩，就能把这两种情况分得明明白白：

```blood
test "look up a score" {
    let scores: Map<str, u64> = Map.new()
    scores.insert("小夏", 0)
    assert scores.get_cloned("小夏") == .Some(0)
    assert scores.get_cloned("小林") == .None
}
```

查到小夏时返回 `.Some(0)`，表示成绩单上有这个人、分数是 0；查小林时返回 `.None`，表示压根没这条记录。要是图省事给两次查询都直接套上 `?? 0`，那缺考的人在统计表里就平白无故多出一个零分了。

## 算平均分

全班成绩按录入顺序存在 `Vec` 里，每个 `Student` 结构体带上姓名和分数两个字段：

```blood
priv struct Student { name: str, score: u64 }
```

`main` 里准备了两条示例数据来算平均分：

```blood
let classroom: Vec<Student> = [
    Student { name: "小林", score: 85 },
    Student { name: "小夏", score: 90 },
]
```

这里顺手标明了类型 `Vec<Student>`——如果不写，Blood 会把这种方括号字面量推断成定长数组。

```blood
priv fn average(classroom: Vec<Student>) -> Option<u64> {
    if classroom.is_empty() { return .None }
    let total: u64 = 0
    for student in classroom { total += student.score }
    .Some(total / classroom.len())
}
```

循环跑完后 `total` 是 `175`。两个无符号整数相除会直接截断小数部分，`175 / 2` 得到 `87`。另外，空班级谈不上“平均分”，所以开头判断空列表直接返回 `.None`——既在业务上说得通，又顺便躲开了除以零的运行时错误。

## 从名单建索引

```blood
priv fn index_scores(classroom: Vec<Student>) -> Map<str, u64> {
    let scores: Map<str, u64> = Map.new()
    for student in classroom {
        scores.insert(student.name.clone(), student.score)
    }
    scores
}
```

遍历学生名单时，我们把姓名和分数逐一插进 `Map`。注意这里用了 `student.name.clone()` 复制一份姓名交给 `Map` 保管，这样[原本的名单后面还能继续使用](../11-ownership/)。

顺带一提：如果你把例子里两个学生都改成叫“小夏”，`Map` 里最终只会留下一个键，后插进去的 `90` 会覆盖掉前面的 `85`；但原名单里依然是两个人，算出来的平均分也还是 `87`。

在本章目录运行 `blood run`，原始名单会打印出：

```text
平均分（取整） 87
小夏 90
```

## Java 对照

```java
record Student(String name, long score) {}
Map<String, Long> scores = new HashMap<>();
for (Student s : classroom) scores.put(s.name(), s.score());
Optional<Long> score = Optional.ofNullable(scores.get("小夏"));
```

Java 里的 `Optional.empty()` 和 Blood 的 `.None` 非常接近。Blood 这里调用 `scores.get_cloned("小夏")` 会直接返回一个带独立所有权的可选值，查无此人和考了零分天然就是两个不同的结果。执行 `blood test`，就能看到测试用例是如何守住这条边界的。

## 练习

1. **统计及格人数**：写一个 `passing_count` 函数。传入分数 `59`、`60`、`100` 时应返回 `2`，传入空列表时应返回 `0`。
2. **用学号建索引**：给 `Student` 增加一个 `id` 字段，改用学号作为 `Map` 的键。创建两个同名学生，验证两个不同的学号能分别查出 `70` 和 `95`，且全班平均分依然是 `82`。
