# 04 · 会记住任务的命令行清单

[课程目录](../README.md) · [入口](main.blood) · [任务逻辑](tasks.blood) · [测试](tasks_tests.blood) · [下一章](../05-client/)

## 每条命令都会启动新进程

```sh
blood run -- list
blood run -- add "阅读 Blood 文档"
blood run -- add "写一个测试"
blood run -- done 1
blood run -- list
cat tasks.json
blood test
```

从空目录状态开始，最后能看到 `1. [x] 阅读 Blood 文档` 和 `2. [ ] 写一个测试`。已有清单会继续累积，请按实际编号操作。`--` 后面的参数交给程序，`std.sys.Env.arg(0)` 对应 `add` 等子命令。双引号让带空格的标题成为一个参数。

输入无效编号或错误命令时，程序会打印错误并返回退出码 1。执行成功返回 0。可以在命令结束后立即运行 `echo $?` 查看。

## 一个包里的三个文件

[package.blood](package.blood) 把入口设为 `lesson04.main`。三个源文件都声明 `namespace lesson04`，同一个命名空间可以按职责拆成多个文件。`main.blood` 处理命令行和 JSON，`tasks.blood` 负责修改与显示，`tasks_tests.blood` 只测任务逻辑。

`complete(mut tasks, number)` 独占借用列表并修改原值。用户编号从 1 开始，数组下标从 0 开始，先排除 0 和超出长度的编号，再计算 `number - 1`。`render(tasks)` 只读，调用后仍能使用列表。

## Java 对照

```java
static boolean complete(List<Task> tasks, int number) {
    if (number < 1 || number > tasks.size()) return false;
    tasks.get(number - 1).setDone(true);
    return true;
}
```

Java 调用 `complete(tasks, 1)` 时看不出是否会改列表。Blood 在函数声明和普通函数调用处都写 `mut`。直接调用 `tasks.push(...)` 时，方法接收者的可变借用由编译器补上。

## 课后练习

1. 实现 `undo 1`。依次运行 `done 1`、`undo 1`、`list`，第一行应恢复为 `[ ]`。编号 0 不得改动文件。
2. 新增 `pending` 只显示未完成项。完成第 1 项后，第 2 项仍应显示编号 2。给过滤逻辑写一条独立测试。

这个练习每次重写整个 `tasks.json`。请在一个终端里依次运行，两个进程同时修改可能互相覆盖。
