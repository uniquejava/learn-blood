# 02 · 学生成绩

[课程目录](../README.md) · [源码](main.blood) · [下一章](../03-config/)

运行 `blood run`，会看到平均分 87 和小夏的成绩 90。为什么平均分没有小数？85 加 90 等于 175，两个 `u64` 相除会舍弃小数部分。

## 同一份数据，两种访问方式

`Vec<Student>` 保留学生顺序，适合遍历。`let classroom: Vec<Student> = [...]` 里的类型标注很重要，省略后这组字面量会被推断成定长数组。`average` 遇到空班级就返回 `.None`，避免除以零。调用方通过 `if ... is .Some(mean)` 解出平均分。

按姓名查询时，`index_scores` 建立 `Map<str, u64>`。普通参数默认借用，所以建立索引之后还能用原列表算平均分。Map 要持有自己的键，代码用 `student.name.clone()` 复制名字。重名时后写入的分数覆盖同名键，原始列表仍保留两条记录。

想知道为什么建索引要 `clone()`，查分数时又用 `get_cloned()`？[第 11 章](../11-ownership/)用同一份名单演示保留原数据和转移所有权两种做法。

## Java 对照

```java
record Student(String name, long score) {}
Map<String, Long> scores = new HashMap<>();
for (Student s : classroom) scores.put(s.name(), s.score());
Optional<Long> score = Optional.ofNullable(scores.get("小夏"));
```

Java 的 `Optional.empty()` 接近 `.None`。Blood 的 `scores.get_cloned("小夏")` 返回可选的独立值，找不到学生与考了零分是两个结果。执行 `blood test` 看这一区别如何被测试保护。

## 课后练习

1. 写 `passing_count` 统计及格人数。给分数 59、60、100，期望 2，空列表期望 0。
2. 给 Student 加 `id`，用学号作索引。创建两个同名学生，确认两个学号能分别查到 70 和 95，平均分仍为 82。
