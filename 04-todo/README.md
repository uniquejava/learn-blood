# 04 · 命令行待办清单

[目录](../README.md#章节目录) · [上一章](../03-config/) · [动手练习](#动手练习) · [下一章](../05-client/)

我们来写一个管理待办事项的命令行工具。从一张空清单开始，用 `add` 依次记下买书和还书。还完书后，执行 `done 2` 把第二项标为已完成。下次运行 `list` 时，程序还得记得这次修改。

```text
$ ./lesson04 add 买书
1. [ ] 买书
$ ./lesson04 add 还书
1. [ ] 买书
2. [ ] 还书
$ ./lesson04 done 2
1. [ ] 买书
2. [x] 还书
$ ./lesson04 list
1. [ ] 买书
2. [x] 还书
```

最后两次运行的输出完全一样，做的事却不同。`done 2` 必须把新的完成状态保存下来，`list` 只需要读。如果把保存文件写成每次退出前的例行操作，连查看清单都需要写权限。

## 先在内存里改一项

一项任务有标题和完成状态。把它们按添加顺序放进 `Vec<Task>`，显示时用位置给任务编号。`@derive(std.Json)` 沿用上章的做法，稍后可以直接把整张清单编码成一个 JSON 数组。

```rust
@derive(std.Json)
pub struct Task { title: str, done: bool }

pub fn complete(mut tasks: Vec<Task>, number: u64) -> bool {
    if number == 0 || number > tasks.len() { return false }
    tasks[number - 1].done = true
    true
}
```

用户看到的第二项在向量里的下标是 1。这里有两个理由在减一之前检查编号。`number` 是无符号整数，0 减 1 会下溢。编号超过清单长度，得到的下标又会落在向量之外。提前返回 `false`，这两种错误都不会改变任何一项任务。

`complete` 通过 `mut tasks` 直接修改调用方的清单。调用时也要写 `complete(mut tasks, 2)`。如果传入的任务本来就完成了，再赋一次 `true`，返回值仍然为真。这个返回值表示编号有效，不能用来判断数据是否发生了变化。

显示清单时，`render` 只读这份列表，参数前就不用写 `mut`。它把下标加一，换回用户看到的编号。

```rust
pub fn render(tasks: Vec<Task>) -> str {
    if tasks.is_empty() { return "还没有任务\n" }
    let output = ""
    for i in 0..tasks.len() {
        let mark = if tasks[i].done { "x" } else { " " }
        output.push("${i + 1}. [$mark] ${tasks[i].title}\n")
    }
    output
}
```

`0..tasks.len()` 不包括右端点，恰好遍历所有有效下标。`output.push` 把每一行追加到同一个字符串。这里能看到两种不同的可变借用写法。给普通函数传可变参数时要写 `mut`，通过点号调用方法时，编译器会根据方法签名借用接收者 `output`。

现在只用一张内存里的清单就可以检查编号和显示是否一致。

```rust
test "render formats pending and completed tasks" {
    let tasks: Vec<Task> = [
        Task { title: "买书", done: false },
        Task { title: "还书", done: false }
    ]
    assert render(tasks) == "1. [ ] 买书\n2. [ ] 还书\n"
    assert complete(mut tasks, 2)
    assert render(tasks) == "1. [ ] 买书\n2. [x] 还书\n"
}
```

## 为什么每次启动都要读文件

开头每执行一条命令，程序都会启动一次，打印清单后就退出。第二次启动时只有第一项，第三次启动时两项都没完成。`done 2` 成功后，`tasks.json` 里才会有下面的内容。

```json
[{"title":"买书","done":false},{"title":"还书","done":true}]
```

第一次运行还没有文件，给它一张空表就好。可是已有的文件读不出来，或者内容损坏，能不能也从空表开始？

如果下一条命令是 `add 买书`，程序会用一条新任务覆盖整份旧清单。为了避免这种后果，我们只在文件不存在时使用空表。

```rust
let path = "tasks.json"
let tasks: Vec<Task> = if std.sys.Fs.exists(path)? {
    std.json.decode<Vec<Task>>(std.sys.Fs.read_text(path)?)?
} else { [] }
```

`if` 的两个分支在这里都产生 `Vec<Task>`。`decode<Vec<Task>>` 里的外层尖括号指定解码目标，内层指定向量的元素类型。文件存在时，读取和解码的失败都用 `?` 交给入口的调用方，程序不会带着一份虚构的空清单继续执行。

## 哪些命令会写回清单？

读取清单、解析命令和保存结果都在 `main` 里完成。这里让 `main` 返回一个 `u8` 作为进程退出码，0 表示成功，1 表示命令有误。

在 Java 的 `main(String[] args)` 里，`args[0]` 是程序名之后的第一个参数。Blood 的 `std.sys.Env.arg(0)` 也是这个位置，缺少参数时返回 `.None`。执行 `./lesson04 done 2` 时，`arg(0)` 和 `arg(1)` 分别给出 `.Some("done")` 和 `.Some("2")`。如果一个参数都没给，`?? "list"` 就把查询作为默认操作。

```rust
let command = std.sys.Env.arg(0) ?? "list"
let value = (std.sys.Env.arg(1) ?? "").trim()
if command == "add" && !value.is_empty() {
    tasks.push(Task { title: value, done: false })
} else if command == "done" {
    let number = std.num.parse_u64(value) ?? 0
    if !complete(mut tasks, number) {
        std.sys.Stdio.eprintln("找不到这个任务编号")
        return 1
    }
} else if command != "list" {
    std.sys.Stdio.eprintln("用法：add \"任务内容\" | done 编号 | list")
    return 1
}
```

`add` 要求去掉首尾空白后仍有标题，否则会落入最后的用法提示。`done` 把解析不出的编号当作 0。前面的 `complete` 已经知道该拒绝 0，缺少编号、输入文字和输入 0 都能得到同一句「找不到这个任务编号」。

两个错误分支都先用 `eprintln` 把提示写到标准错误，再返回 1。能走到下面这段代码的只剩三类命令，新增成功、标记成功和查询。

```rust
if command != "list" {
    std.sys.write_text(path, std.json.encode(tasks))?
}
std.sys.Stdio.write_out(render(tasks))?
0
```

`list` 跳过写入。其他两个分支把任务向量编码成 JSON，写回原路径。三种命令最后都调用 `render`。这样就能解释开头相同的两份输出为什么来自不同的文件操作。

整个入口的签名如下。

```rust
pub fn main() -> u8 needs { std.sys.Env, std.sys.Fs, std.sys.Stdio }
    fails { std.sys.IoError, std.Malformed, std.json.Bad }
```

`needs` 里的三个服务分别提供命令行参数、文件读写和终端输出。代码中两处 `return 1` 都表示程序已经识别并报告了参数错误。读写文件失败、文件含有无效的 UTF-8 或 JSON 解码失败，则由 `?` 沿着 `fails` 声明的路径传出。

这段程序适合顺序使用。两个进程若同时读取同一份旧清单，各自添加一项再写回，后写入的进程就可能覆盖先写入的改动。只跳过 `list` 的写入还解决不了并发更新问题。

## 在一次测试里启动两次

前面的测试直接调用 `complete`，能验证第二项确实被修改，却不能证明这次修改会保存到文件。我们可以让两次 `main` 共享一个内存文件系统，同时各自得到一组独立的命令行参数。

```rust
test "add and done persist tasks across runs" {
    provide { std.sys.MemFs } {
        provide { std.sys.Env.Test, std.sys.Stdio.Capture } {
            std.sys.Env.Test.push_arg("add")
            std.sys.Env.Test.push_arg("买书")
            assert main()? == 0
        }
        provide { std.sys.Env.Test, std.sys.Stdio.Capture } {
            std.sys.Env.Test.push_arg("done")
            std.sys.Env.Test.push_arg("1")
            assert main()? == 0
        }
        assert std.sys.Fs.exists("tasks.json")?
        let tasks = std.json.decode<Vec<Task>>(std.sys.Fs.read_text("tasks.json")?)?
        assert tasks.len() == 1
        assert tasks[0].title == "买书"
        assert tasks[0].done
    }
}
```

最外面的 `provide` 只建了一份 `MemFs`。第一次调用时，`Env.Test.push_arg` 依次放入 `add` 和 `买书`，程序写出清单。第二个代码块换了一份新的 `Env.Test` 和 `Stdio.Capture`，参数变成 `done` 和 `1`，文件系统却还是刚才那一份。最后重新读文件，才能确认第二次调用既读到了旧任务，也保存了完成状态。

另一个容易漏掉的行为是 `list` 不应重新格式化文件。可以预先写入一份带空格的 JSON，执行不带参数的查询，再比较原文。

```rust
test "list does not rewrite the file" {
    provide { std.sys.Env.Test, std.sys.MemFs, std.sys.Stdio.Capture } {
        let original = r#"[ { "title": "买书", "done": false } ]"#
        std.sys.write_text("tasks.json", original)?
        assert main()? == 0
        assert std.sys.Fs.read_text("tasks.json")? == original
    }
}
```

[第 03 章](../03-config/)做编解码往返测试，只比较字段。这次恰好相反。如果查询误把清单重新编码后写回去，字段值照样正确，原来的空格却会消失。

## 动手练习

从仓库根目录进入[练习包](starter/)。这次任务逻辑、入口和测试分在三个文件中。它们都声明 `namespace lesson04`，因此入口和测试可以直接用 `Task`、`complete` 和 `render` 这些名字。

```sh
cd 04-todo/starter
blood check
blood test --list
blood test --tag step1
```

练习起点共 5 条测试。第一组检查合法编号时会失败，`complete` 目前只返回 `false`。

| 位置 | 实现与验收 |
|---|---|
| [tasks.blood](starter/tasks.blood) 的 Step 1 | 补全 `complete`。`blood test --tag step1` 检查非法编号不修改清单，合法编号能更新原记录 |
| 同一文件的 Step 2 | 补全 `render`。`blood test --tag step2` 的 2 条测试检查空清单、编号、标记和末尾换行 |
| [main.blood](starter/main.blood) 的 Step 3 | 区分文件缺失与损坏，读取命令及其参数。这一步没有独立的 `step3` 标签 |
| 同一文件的 Step 4 | 完成命令分发、写回和退出码。`blood test --tag step4` 的 2 条测试检查非法编号不创建文件，以及两次运行之间能保存任务 |

[原有测试](starter/tasks_tests.blood)不含上面的只读查询测试。先核对 5 条，自己加上那一条后应有 6 条。

```sh
blood test
blood check
for f in main.blood tasks.blood tasks_tests.blood; do blood lint "$f"; done
blood build
diff -u tasks.blood ../solution/tasks.blood
diff -u main.blood ../solution/main.blood
```

[参考包](solution/)只有 3 条测试，不带分步标签。要在磁盘上验证入口，可以从一个新目录运行刚刚编译的程序，这样不会改动已有的 `tasks.json`。

```sh
app="$PWD/lesson04"
work=$(mktemp -d)
(
    cd "$work" || exit 1
    "$app" add 买书
    "$app" add 还书
    "$app" done 2
    "$app" list
    "$app" done 0
    echo $?
    cat tasks.json
)
```

前四次输出应与章首一致。最后一次打印「找不到这个任务编号」，退出码为 1，文件里仍只有第二项标为完成。

### 同一个命名空间里的可见性

把 `complete` 的声明从 `pub fn` 临时改为 `priv fn`，运行 `blood check`。在 Blood 0.0.25 里，同一个包、同一个命名空间的其他文件仍能直接使用这个普通函数的名字。再把入口里的调用写成 `lesson04.complete(mut tasks, number)`，检查会报 `unbound_name`，因为此时使用了带命名空间的限定名。恢复原来的声明和调用，再继续练习。

### 只显示未完成的任务

增加只读命令 `pending`。当第一项已经完成，第二项还没完成时，输出应该从 `2.` 开始。若先过滤再重新编号，用户照着屏幕上的编号执行 `done`，会改到哪一项？把这个情况写成测试，再试试[给清单加上撤销和搜索](../ROADMAP.md#让待办清单支持搜索和撤销)。需要支持更多子命令时，可用 `blood show --docs cli.Command` 查阅自动生成参数解析器的办法。

[上一章 · 读写 JSON 配置](../03-config/) · [目录](../README.md#章节目录) · [下一章 · 用 HTTP 读取一本书](../05-client/)
