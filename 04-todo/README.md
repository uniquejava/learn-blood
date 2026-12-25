# 04 · 命令行待办清单

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../03-config/) · [入口](main.blood) · [任务逻辑](tasks.blood) · [测试](tasks_tests.blood) · [下一章](../05-client/)

前三章都是单文件小程序。从这一章开始，我们把代码拆成入口、任务逻辑和测试三个文件，搭一个能把清单持久化到 `tasks.json` 的命令行待办工具。

## 完成第二项任务

用 `push` 可以把新任务追加到列表末尾，调用 `complete(mut tasks, 2)` 会给第二项打上对勾，而 `render` 则负责把整份清单排版成易读的文本：

```blood
test "finish the second task" {
    let tasks: Vec<Task> = []
    tasks.push(Task { title: "买书", done: false })
    tasks.push(Task { title: "还书", done: false })
    assert complete(mut tasks, 2)
    assert render(tasks) == "1. [ ] 买书\n2. [x] 还书\n"
}
```

`render` 拼出来的文本打印到终端上是这样：

```text
1. [ ] 买书
2. [x] 还书
```

来看看给第二项打勾的 `complete` 是怎么实现的，它只改了对应任务的 `done` 字段：

```blood
pub fn complete(mut tasks: Vec<Task>, number: u64) -> bool {
    if number == 0 || number > tasks.len() { return false }
    tasks[number - 1].done = true
    true
}
```

为了符合人的习惯，任务编号从 `1` 开始，而 `Vec` 的下标从 `0` 开始，所以第 2 项其实就是 `tasks[1]`。这里故意先检查 `number == 0` 再去做 `number - 1`——万一用户传入 `0`，无符号数减 1 就会下溢报错，先挡一下就安全多了。签名里的 `mut` 表示函数有权修改你传进来的这组任务。

## 从命令行添加任务

现在来试试在终端里操作这个待办工具：

```sh
blood run -- list
blood run -- add "阅读 Blood 文档"
blood run -- add "写一个测试"
```

注意 `--` 后面的参数才会真正传给我们的程序。比如第二条命令里，`arg(0)` 拿到的是 `"add"`，`arg(1)` 拿到的是带空格的完整字符串 `"阅读 Blood 文档"`。每加一条，都会按顺序排在清单末尾。

```blood
let command = std.sys.Env.arg(0) ?? "list"
let value = (std.sys.Env.arg(1) ?? "").trim()
```

如果你偷懒只敲了 `blood run` 不带任何参数，`arg(0)` 返回 `.None`，`?? "list"` 就会让程序默认列出所有任务。

## 下次启动时读回清单

```blood
let path = "tasks.json"
let tasks: Vec<Task> = if std.sys.Fs.exists(path)? {
    std.json.decode<Vec<Task>>(std.sys.Fs.read_text(path)?)?
} else { [] }
```

每次启动程序，都会先去看看当前目录下有没有 `tasks.json`。第一次运行还没建文件时，就从空列表起步；之后每次执行 `add` 或 `done` 并成功后，都会把更新后的整个列表写回文件，而 `list` 只读不写。

如果你已经按上面的命令加过两条任务，现在可以试着完成第 1 项并检查文件（如果你刚加的任务排在别的编号上，就把 `1` 换成对应编号）：

```sh
blood run -- done 1
blood run -- list
cat tasks.json
```

如果是从空清单开始的，现在第一行就会变成 `1. [x] 阅读 Blood 文档`。也可以试试输入一个不存在的编号，比如 `blood run -- done 0`，再跑一下 `echo $?`——你会看到退出码是 `1`，同时 `tasks.json` 原封不动。

顺便看看多文件项目是怎么组织起来的：[package.blood](package.blood) 指定了程序入口是 `lesson04.main`，而[命令行入口](main.blood)、[任务逻辑](tasks.blood)和[测试文件](tasks_tests.blood)开头都写了同一句 `namespace lesson04`。处于同一个命名空间下，它们不需要额外导入就能直接互相调用公开函数。

## Java 对照

```java
static boolean complete(List<Task> tasks, int number) {
    if (number < 1 || number > tasks.size()) return false;
    tasks.get(number - 1).setDone(true);
    return true;
}
```

在 Java 里看到 `complete(tasks, 1)` 时，单看调用处其实猜不出这个方法会不会顺手改掉 `tasks`。Blood 要求在函数声明和普通函数调用处都明确写出 `mut`，一眼就能看出谁有修改权限；至于 `tasks.push(...)` 这种点号方法，接收者的可变借用则由编译器自动补上，写起来更省心。

## 练习

1. **支持取消完成 `undo 1`**：试着顺次执行 `done 1`、`undo 1`、`list`，第一行应该变回 `[ ]`。同样注意，传编号 `0` 时不能改写 `tasks.json`。
2. **只看未完成 `pending`**：新增一个 `pending` 命令，只打印还没勾选的任务。注意保留原编号——比如第 1 项完成后，第 2 项显示出来的编号依然应该是 `2`。再为这套过滤逻辑补一条独立的单元测试。

小提示：这个练习每次都会整份重写 `tasks.json`，所以在一个终端里一条条顺序运行就好，别让两个进程同时去写它。
