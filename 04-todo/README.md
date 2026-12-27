# 04 · 命令行待办清单

[目录](../README.md#章节目录) · [上一章](../03-config/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../05-client/)

前三章都是单文件小程序。从这一章开始，我们把代码拆成入口、任务逻辑和测试三个文件，搭一个能把清单持久化到 `tasks.json` 的命令行待办工具。

## 先看成品效果

在终端里通过 `blood run -- <子命令>` 操作待办清单，数据会自动保存到同目录的 `tasks.json` 中，下次启动立刻能读回来：

```sh
blood run -- list
# 输出：还没有任务

blood run -- add "阅读 Blood 文档"
# 输出：1. [ ] 阅读 Blood 文档

blood run -- add "写一个测试"
# 输出：
# 1. [ ] 阅读 Blood 文档
# 2. [ ] 写一个测试

blood run -- done 1
# 输出：
# 1. [x] 阅读 Blood 文档
# 2. [ ] 写一个测试

cat tasks.json
# 输出：[{"title":"阅读 Blood 文档","done":true},{"title":"写一个测试","done":false}]

blood run -- done 0
echo $?
# stderr：找不到这个任务编号
# 退出码：1（且 tasks.json 保持原样不被改写）
```

如果想先体验完整版，可以到 `solution/` 里运行上面的命令（试完记得删掉生成的 `tasks.json` 或忽略即可）：

```sh
cd 04-todo/solution
blood run -- add "试用成品"
```

接下来回到 `04-todo/`，进入 `starter/` 亲手把多文件待办工具拼装起来。

---

## 准备工作：认识多文件包并确认起点

打开 [starter/](starter/) 目录，你会看到四个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson04`、入口 `lesson04.main`。
- [starter/tasks.blood](starter/tasks.blood)：纯业务模块，定义数据结构 `Task` 以及 `complete`、`render` 两个函数（不直接碰磁盘或命令行）。
- [starter/main.blood](starter/main.blood)：命令行入口，负责读写 `tasks.json`、解析参数、分发命令并决定退出码。
- [starter/tasks_tests.blood](starter/tasks_tests.blood)：独立测试文件，专门放分步单元测试和内存文件系统替身测试。

**为什么不用写 `import` 就能跨文件调用？** 因为 `tasks.blood`、`main.blood`、`tasks_tests.blood` 顶部都写了同一句 `namespace lesson04`。在 Blood 里，同一个命名空间下的文件会共享彼此的 `pub` 定义。

先进入 `starter/` 验证起点状态：

```sh
cd 04-todo/starter
blood check
blood test --list
```

你会看到 `ok: check` 以及 5 条按步骤标记的测试（`step1` 1 条、`step2` 2 条、`step4` 2 条）。**提示**：动手前先跑一次 `blood test --tag step1` 看到红灯是正常的（因为函数里还是占位代码），写完代码再跑变绿才算过关。现在让我们分 4 步把它全部点亮！参考答案随时可在 [solution/](solution/) 查看。

---

## Step 1：在 `tasks.blood` 实现 `complete`——按 1-based 编号勾选任务

先看看 [starter/tasks.blood](starter/tasks.blood) 顶部已经帮我们准备好的结构体定义：

```rust
@derive(std.Json)
pub struct Task { title: str, done: bool }
```

> **速览前置概念**：我们在[第 03 章](../03-config/)学过 `@derive(std.Json)`——只要给结构体加上这行派生属性，Blood 编译器就会自动为它以及装满它的 `Vec<Task>` 生成 JSON 编解码能力，后面就能直接调用 `std.json.encode` 和 `std.json.decode`。这里还加上了 `pub`，这样同命名空间的 `main.blood` 和 `tasks_tests.blood` 都能构造和读取 `Task`。

### 改哪里

打开 [starter/tasks.blood](starter/tasks.blood)，找到带 `// TODO(Step 1)` 的 `complete` 函数。

### 写什么

把 `complete` 补全为：

```rust
pub fn complete(mut tasks: Vec<Task>, number: u64) -> bool {
    if number == 0 || number > tasks.len() { return false }
    tasks[number - 1].done = true
    true
}
```

### 为什么这样写

1. **为什么 `mut` 既要写在定义里，又要写在调用处**：`complete` 要原地改写列表里某一项的 `done` 字段，所以参数写成 `mut tasks: Vec<Task>`；在 `tasks_tests.blood` 调用时也要显式写成 `complete(mut tasks, 1)`，读代码的人一眼就能看出 `tasks` 会被修改。
2. **先防 `0`，再做减法**：人类习惯的任务编号从 `1` 开始，而 `Vec` 下标从 `0` 开始，所以第 `number` 项在数组里的位置是 `number - 1`。因为 `number` 是无符号整数 `u64`，如果不先用 `number == 0 || number > tasks.len()` 拦住 `0`，执行 `0 - 1` 就会立刻触发无符号整数下溢并崩溃（trap）。
3. **返回 `bool` 表示成功与否**：合法编号标成 `done = true` 并返回 `true`；编号越界则返回 `false`，把“要不要报错、要不要退出”的决定权留给外层的 `main.blood`。

### 怎么验证

```sh
blood test --tag step1
```

预期 1 条测试通过（验证编号 `0` 和 `2` 会被拒绝、编号 `1` 能正确打勾）。

> **常见小坑**
> - 如果把 `number > tasks.len()` 错写成 `number >= tasks.len()`，那么列表的最后一项永远无法完成！

---

## Step 2：在 `tasks.blood` 实现 `render`——格式化待办清单

### 改哪里

继续编辑 [starter/tasks.blood](starter/tasks.blood)，找到带 `// TODO(Step 2)` 的 `render` 函数。

### 写什么

把 `render` 补全为：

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

### 为什么这样写

1. **只读借用不需要 `mut`**：`render(tasks: Vec<Task>)` 只负责读取清单并生成文本，不修改列表，所以参数不写 `mut`。
2. **空列表早返回**：当 `tasks.is_empty()` 为真时，直接 `return "还没有任务\n"`，比在屏幕上默默打印空行更友好。
3. **循环区间与行内 `if` 表达式**：`for i in 0..tasks.len()` 遍历 `0` 到 `tasks.len() - 1`；`if tasks[i].done { "x" } else { " " }` 直接求出勾选字符。
4. **字符串拼接用 `.push(...)`**：Blood 不支持用 `+` 拼接字符串，而是用 `output.push(...)` 往字符串缓冲区末尾追加；点号方法会自动完成对 `output` 的可变借用。字符串里的 `${i + 1}` 把 0-based 下标重新还原成从 1 开始的编号。

### 怎么验证

```sh
blood test --tag step2
```

预期 2 条测试通过（同时覆盖空清单，以及 `complete` 后重新 `render` 的文本输出）。

---

## Step 3：在 `main.blood` 读回历史清单并解析子命令

接下来的两步都在 [starter/main.blood](starter/main.blood) 的 `main` 函数中完成。先看一眼函数签名：

```rust
pub fn main() -> u8 needs { std.sys.Env, std.sys.Fs, std.sys.Stdio }
    fails { std.sys.IoError, std.Malformed, std.json.Bad }
```

- 返回值 `-> u8` 会直接成为程序的进程退出码（`0` 表示成功，非 `0` 表示失败）；
- `needs` 一次声明了它要用到的三个能力：命令行环境（`Env`）、文件系统（`Fs`）和标准输入输出（`Stdio`）；
- `fails` 声明了可能抛出的三类错误：磁盘读写错误、UTF-8 格式错误以及 JSON 解码错误（这几类错误我们在[第 03 章](../03-config/)见过）。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，先把 `main` 函数前半段（对应 `// TODO(Step 3)`）填入，下方先临时保留 `return 0`（或直接接着做 Step 4）：

### 写什么

在 `main` 开头写下清单加载与参数解析逻辑（先保留末尾 `0` 以便 `blood check` 通过）：

```rust
    let path = "tasks.json"
    let tasks: Vec<Task> = if std.sys.Fs.exists(path)? {
        std.json.decode<Vec<Task>>(std.sys.Fs.read_text(path)?)?
    } else { [] }

    let command = std.sys.Env.arg(0) ?? "list"
    let value = (std.sys.Env.arg(1) ?? "").trim()
```

### 为什么这样写

1. **文件不存在时从空列表起步**：第一次运行时目录下还没有 `tasks.json`。用 `std.sys.Fs.exists(path)?` 先探测一下：存在就读出文本并用 `std.json.decode<Vec<Task>>(...)` 解码；不存在就用 `[]` 作为初始空清单。
2. **`arg(0)` 是第一个业务参数**：和 C/Go/Rust 不同，Blood 的 `std.sys.Env.arg(0)` 拿到的**不是程序名本身**，而是 `blood run --` 后面的第一个真实参数（例如 `add`、`done` 或 `list`）。
3. **用 `??` 给出优雅缺省值**：我们在[第 01 章](../01-guess/)用过 `??` 兜底（当左边为 `.None` 或出错时改用右边的值）。这里如果用户只输入了 `blood run` 不带任何参数，`arg(0)` 返回 `.None`，`?? "list"` 就会默认执行查看列表；`arg(1)` 缺少时变成 `""`，再 `.trim()` 顺手去掉首尾多余空白，防止输入纯空格标题。

### 怎么验证

先跑一次类型检查，确认路径、变量类型和泛型参数 `<Vec<Task>>` 全部写对：

```sh
blood check
```

如果 `blood check` 输出 `ok: check`，就可以继续 Step 4 把剩余分支补齐。

---

## Step 4：在 `main.blood` 分发命令、按需落盘并返回退出码

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，把 Step 3 下方的 `// TODO(Step 4)` 补全。

### 写什么

完整的 `main.blood` 如下（包含 Step 3 与 Step 4）：

```rust
namespace lesson04

pub fn main() -> u8 needs { std.sys.Env, std.sys.Fs, std.sys.Stdio }
    fails { std.sys.IoError, std.Malformed, std.json.Bad } {
    let path = "tasks.json"
    let tasks: Vec<Task> = if std.sys.Fs.exists(path)? {
        std.json.decode<Vec<Task>>(std.sys.Fs.read_text(path)?)?
    } else { [] }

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

    if command != "list" {
        std.sys.write_text(path, std.json.encode(tasks))?
    }
    std.sys.Stdio.write_out(render(tasks))?
    0
}
```

### 为什么这样写

1. **错误打到标准错误流，同时早返回 `1`**：当 `done` 收到无效编号（例如 `abc` 被 `?? 0` 折算成 `0`，或者超出现有条数），或者用户输入了未知子命令时，用 `std.sys.Stdio.eprintln(...)` 把报错打到 stderr，并立刻 `return 1` 提前退出——这样**绝不会执行后面的 `write_text`**，也就守住了“失败操作绝不污染 `tasks.json`”的底线。
2. **`list` 只读不写**：只有 `command != "list"` 且上面没有早退出的成功修改命令，才会调用 `std.sys.write_text(path, std.json.encode(tasks))?` 把新清单写回磁盘。
3. **不碰真实磁盘的端到端测试**：看看 [starter/tasks_tests.blood](starter/tasks_tests.blood) 里 `@tag("step4")` 的两条测试，它们甚至直接调用了 `main()`！secret sauce 就在这行：
   ```rust
   provide { std.sys.Env.Test, std.sys.MemFs, std.sys.Stdio.Capture } { ... }
   ```
   `provide` 把命令行参数、文件系统和标准输入输出全部换成了内存替身，所以测试里反复执行 `add`、`done 1`、`done 0` 既不会读取你目录里真实的 `tasks.json`，也不会把测试垃圾留在磁盘上。

### 怎么验证

先跑第 4 步的端到端测试：

```sh
blood test --tag step4
```

预期 2 条测试全部通过（包括错误编号不写文件，以及跨次调用的 `add` → `done 1` 持久化）。

接着在终端里真实试玩一下（`--` 用来告诉 `blood run`：后面的参数归你的程序，不归 `blood` 命令行工具自己）：

```sh
blood run -- list
blood run -- add "阅读 Blood 文档"
blood run -- add "写一个测试"
blood run -- done 1
blood run -- list
cat tasks.json
blood run -- done 0
echo $?
```

你会看到退出码为 `1`，且 `tasks.json` 的内容保持在已完成第 1 项的状态。

---

## 最终验收

在 `04-todo/starter` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint tasks.blood
blood lint main.blood
blood lint tasks_tests.blood
blood build
```

5 条测试全部通过、所有静态检查和构建都绿灯后，可以用下面这条命令把你的 `starter/` 和参考答案做个对比：

```sh
diff -u main.blood ../solution/main.blood
diff -u tasks.blood ../solution/tasks.blood
```

---

## Java / Rust 对照

看看 `complete` 在三种语言里的签名和调用点对比：

```java
// Java
static boolean complete(List<Task> tasks, int number) {
    if (number < 1 || number > tasks.size()) return false;
    tasks.get(number - 1).setDone(true);
    return true;
}
// 调用：complete(tasks, 1);
```

```rust
// Rust
fn complete(tasks: &mut Vec<Task>, number: usize) -> bool {
    if number == 0 || number > tasks.len() { return false; }
    tasks[number - 1].done = true;
    true
}
// 调用：complete(&mut tasks, 1);
```

- **调用点显式可变性**：Java 调用 `complete(tasks, 1)` 时，单看调用处并不知道列表会被修改；Blood（`complete(mut tasks, 1)`）和 Rust（`complete(&mut tasks, 1)`）都要求调用方也显式标出可变借用，而只有像 `tasks.push(...)` 这样的点号方法调用才由编译器自动处理接收者的 `mut`。
- **同命名空间多文件**：Java 用 `package`、Rust 用 `mod` + `use` 来串联文件；在同一个 Blood 包里，多个 `.blood` 文件只要顶部声明相同的 `namespace lesson04`，公开符号就可以直接互相调用，测试文件 `*_tests.blood` 甚至可以像同文件一样测试当前包里的函数。

---

## 课后挑战

试着继续在 `starter/` 中扩展这个小工具（记得先做好上面 4 步并跑通所有测试）：

1. **支持取消完成 `undo 编号`**：
   - 在 `tasks.blood` 增加 `pub fn undo(mut tasks: Vec<Task>, number: u64) -> bool`，把第 `number` 项改回 `done = false`（同样拒绝 `0` 和越界）。
   - 在 `main.blood` 处理 `command == "undo"`，无效编号同样打印错误并返回 `1` 且不改写 `tasks.json`。
   - **自测**：依次跑 `blood run -- done 1`、`blood run -- undo 1`、`blood run -- list`，确认第一行变回 `[ ]`；再跑 `blood run -- undo 0` 确认退出码为 `1` 且不破坏 `tasks.json`。
2. **只看未完成 `pending`**：
   - 在 `tasks.blood` 增加 `pub fn render_pending(tasks: Vec<Task>) -> str`，只打印 `done == false` 的任务，但**保留原始编号**（例如第 1 项已完成、第 2 项未完成，只输出 `2. [ ] 写一个测试\n`；如果全部完成或为空，输出 `"没有未完成的任务\n"`）。
   - 在 `main.blood` 支持 `blood run -- pending`（注意它和 `list` 一样只读不写 `tasks.json`！）。
   - **自测**：在 `tasks_tests.blood` 里专门补一条 `test "pending keeps original numbers"`，然后运行 `blood test` 验收。
3. **进阶延伸：改用 `@derive(cli.Command)` 生成命令行解析**：
   - 本章为了先看清 `std.sys.Env.arg(0)` 与退出码，手写了简单的 `if / else if` 分发。遇到子命令和参数变多时，Blood 标准库内置了 `@derive(cli.Command)`（可派生在 `enum` 子命令或 `struct` 参数上，自动生成解析、`--help` 与补全），可以运行 `blood show --docs cli.Command` 和 `cli.Value` 查阅完整用法。
