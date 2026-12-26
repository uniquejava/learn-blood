# 01 · 猜数字

[目录](../README.md#已有章节) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../02-grades/)

这一章我们用不到 50 行代码写一个终端猜数字游戏，在实战中认识 Blood 的函数、`if` 表达式、循环读输入、`Option` 兜底以及 `needs` / `fails` 声明。

## 先看成品效果

游戏启动后，程序会从 1 到 16 之间随机抽一个秘密数字，然后不断请你输入猜测。下面是一局答案恰好为 `7` 的真实对话：

```text
猜一个数（1 到 16）> 17
请输入 1 到 16 的整数
猜一个数（1 到 16）> abc
请输入 1 到 16 的整数
猜一个数（1 到 16）> 6
小了
猜一个数（1 到 16）> 7
猜对了
```

输入越界的 `17` 或乱输入的 `abc` 时，程序都不会崩溃，而是友好地给出范围提示并让你继续猜；如果想中途退出，在空提示符处按 `Ctrl+D` 即可。

想提前试玩成品？可以先在 `solution/` 里跑一遍：

```sh
cd 01-guess/solution
blood run
```

玩完记得回到 `01-guess/`，我们正式从 `starter/` 起步，一步步把它亲手写出来。

---

## 准备工作：进入 `starter/` 确认起点

打开 [starter/](starter/) 目录，里面已经放好了两个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson01`、入口 `lesson01.main` 和工具链版本 `0.0.23`。
- [starter/main.blood](starter/main.blood)：源码骨架，已经搭好了函数签名、`TODO(Step N)` 注释和 4 条分步引导测试。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 01-guess/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 4 条测试：

- `@tag("step1")`：`compare with a known secret`、`range check comes first`
- `@tag("step2")`：`read one guess per line including the final unterminated line`、`invalid input and blank line fall back to zero`

接下来我们按 **Step 1 → Step 2 → Step 3** 的顺序把 `starter/main.blood` 里的 `TODO` 逐个补全；每完成一步就跑对应的 `--tag stepN` 测试验证。**提示**：动手前先跑一次 `blood test --tag step1` 看到红灯是正常的（因为函数里还是占位代码），写完代码再跑变绿才算过关。如果中途卡壳，随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `hint`——判断越界、偏小、偏大与猜对

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `hint` 函数。

### 写什么

把 `hint` 的函数体替换成下面这段代码：

```rust
priv fn hint(guess: u64, secret: u64) -> str {
    if guess < 1 || guess > 16 { "请输入 1 到 16 的整数" }
    else if guess < secret { "小了" }
    else if guess > secret { "大了" }
    else { "猜对了" }
}
```

### 为什么这样写

1. **可见性修饰符 `priv`**：Blood 要求函数明确声明可见性。`priv` 表示它只在当前包内部可见（同包内的 `test` 和 `main` 都能调用），对外暴露的入口才需要写 `pub`。
2. **无符号整数 `u64` 与字符串 `str`**：`guess` 和 `secret` 都是 64 位无符号整数（最小值是 `0`，没有负数）。
3. **`if / else` 是表达式**：Blood 里的 `if` 分支本身就会求值并作为函数的返回值，所以每个分支末尾既不需要写 `return`，也**不要加分号 `;`**（加上分号就变成了语句，而不是返回值）。
4. **越界检查必须写在第一行**：注意 `0` 同样满足 `0 < secret`。如果把 `guess < secret` 放在前面，`0` 就会被误判成 `"小了"`；把 `guess < 1 || guess > 16` 放在最前面，就能先把所有合法区间外的数字拦住。

### 怎么验证

在 `01-guess/starter` 目录下运行第 1 步的专属测试：

```sh
blood test --tag step1
```

预期会看到 2 条测试全部通过（`passed=2 failed=0`）。

> **常见小坑**
> - 如果你手滑把分支末尾加上了 `;`，`blood test` 会报类型不匹配（期望 `str`，实际得到了 `()`）。去掉分号即可。
> - 不妨故意把测试或代码改错一次（比如把 `"小了"` 改成 `"太小了"`）再跑一遍 `blood test --tag step1`，看看 Blood 是如何把期望值和实际值打印出来帮你定位的，看完再改回 `"小了"`。

---

## Step 2：实现 `read_guess`——逐字节读一行并安全转成数字

### 改哪里

继续打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `read_guess` 函数。

### 写什么

把 `read_guess` 的函数体补全为：

```rust
priv fn read_guess() -> Option<u64> needs { std.sys.Stdio } fails { std.sys.IoError } {
    let line = std.bytes.Bytes.new()
    while std.sys.Stdio.read_in_max(mut line, 1)? > 0 {
        if line.byte(line.len() - 1) == '\n' { break }
    }
    if line.is_empty() { return .None }
    let text = line.to_str() ?? ""
    .Some(std.num.parse_u64(text.trim()) ?? 0)
}
```

### 为什么这样写

1. **能力 `needs` 与错误 `fails` 写在 `-> Option<u64>` 后面**：
   - `needs { std.sys.Stdio }` 表示这个函数要读写标准输入输出；
   - `fails { std.sys.IoError }` 表示底层 I/O 出错时会把 `IoError` 向上抛出。
   把副作用和失败路径直接写在函数签名上，调用方一眼就能看清它依赖什么、可能怎么失败。
2. **显式可变借用 `mut line`**：`read_in_max(mut line, 1)` 会往 `line` 缓冲区里追加字节，因此除了函数定义处外，**普通函数调用点也必须写出 `mut`**。末尾的 `?` 表示：如果底层读取发生 I/O 错误，立刻把错误向上交给调用方处理。
3. **为什么要区分“空行 / 乱输”和“EOF（文件结束）”**：
   - 玩家直接敲回车时，缓冲区里至少有一个 `'\n'` 字节，`line.is_empty()` 为 `false`；
   - 玩家输入 `abc` 时，`parse_u64("abc")` 会失败，后面的 `?? 0` 会接住失败并把它折算成 `0`——正好落进 Step 1 的 `"请输入 1 到 16 的整数"` 范围里，游戏可以继续；
   - 只有真正遇到输入流结束（例如终端按下 `Ctrl+D`），一个字节都没读到，`line.is_empty()` 才为 `true`，这时返回 `.None` 通知主循环退出。
4. **`Option<u64>` 的 `.Some(...)` 与 `.None`**：Blood 枚举变体在目标类型已知时可以直接用点号简写（`.Some(...)`、`.None`），不用写冗长的前缀。

### 怎么验证

运行第 2 步的引导测试：

```sh
blood test --tag step2
```

预期 2 条测试全部通过。你可以顺便看一眼 `starter/main.blood` 末尾这两个测试的写法：它们用 `provide { std.sys.Stdio.Capture } { ... }` 把真实键盘替换成了内存输入流，喂入 `"8\n12"` 和 `"abc\n\n7"` 来自动测试，根本不用人工敲键盘。

---

## Step 3：实现 `main`——生成随机答案并串起主循环

### 改哪里

在 [starter/main.blood](starter/main.blood) 中找到带 `// TODO(Step 3)` 注释的 `main` 函数。

### 写什么

把 `main` 补全如下：

```rust
pub fn main() needs { std.sys.Stdio, std.sys.Random } fails { std.sys.IoError, std.os.Errno } {
    // 一个字节有 256 种取值，每个答案正好对应 16 种。
    let secret = std.sys.Random.bytes(1)?[0].to_u64() % 16 + 1
    while true {
        std.sys.Stdio.write_out("猜一个数（1 到 16）> ")?
        let .Some(guess) = read_guess()? else { return }
        std.sys.Stdio.write_out("${hint(guess, secret)}\n")?
        if guess == secret { return }
    }
}
```

### 为什么这样写

1. **为什么随机数写 `% 16 + 1`**：`Random.bytes(1)?[0]` 取出一个 `0..=255` 的随机字节（共 256 种等概率取值）。因为 `256 / 16 = 16` 恰好整除，对 16 取余会均匀得到 `0` 到 `15`，再加 `1` 就是均匀的 `1` 到 `16`（不会像 `% 10` 那样存在取模偏差）。把它放在 `while true` 外面，确保一局内答案固定不变。
2. **`let ... else` 守卫解构**：
   ```rust
   let .Some(guess) = read_guess()? else { return }
   ```
   这一行干了两件事：先用 `?` 处理掉可能发生的 `IoError`，再用模式匹配拆开 `Option<u64>`。如果是 `.Some(guess)`，就把值绑给 `guess` 继续往下走；如果是 `.None`（玩家按了 `Ctrl+D`），立刻执行 `else { return }` 结束游戏。
3. **字符串插值 `"${...}"`**：可以在字符串里直接嵌入任意表达式，比如 `"${hint(guess, secret)}\n"`。
4. **注意 `main` 上的 `needs`**：`main` 自己用到了 `Stdio` 和 `Random`，也调用了同样需要 `Stdio` 的 `read_guess()`，因此签名声明 `needs { std.sys.Stdio, std.sys.Random }`。运行 `blood run` 时，运行时会自动注入真实宿主环境。

### 怎么验证

先检查类型和签名，再亲自启动玩一局：

```sh
blood check
blood run
```

依次输入 `17`、`abc`，再根据提示二分猜中答案；接着再跑一次 `blood run`，在空提示符处按 `Ctrl+D` 确认也能安静退出。

---

## 最终验收

四项门禁全部通过，说明你的第 1 章已经圆满完成：

```sh
blood test
blood check
blood lint main.blood
blood build
```

你还可以用 `diff` 检查一下自己的代码和参考答案有什么差别（注意注释差异属于正常现象）：

```sh
diff -u main.blood ../solution/main.blood
```

---

## Java / Rust 对照

把核心判断函数 `hint` 放在三种语言里对照一下：

```java
// Java
static String hint(long guess, long secret) {
    if (guess < 1 || guess > 16) return "请输入 1 到 16 的整数";
    if (guess < secret) return "小了";
    if (guess > secret) return "大了";
    return "猜对了";
}
```

```rust
// Rust
fn hint(guess: u64, secret: u64) -> &'static str {
    if !(1..=16).contains(&guess) { "请输入 1 到 16 的整数" }
    else if guess < secret { "小了" }
    else if guess > secret { "大了" }
    else { "猜对了" }
}
```

- **整数符号**：Java 没有原生无符号整数，`long` 可以是负数；Blood 的 `u64` 与 Rust `u64` 一样无符号（最小值是 `0`），做减法前要格外留心下溢。
- **能力与异常**：Java 靠 `throws` 声明受检异常但不会在签名里列出“读写了终端”；Blood 把 `needs { std.sys.Stdio }` 和 `fails { std.sys.IoError }` 一并写进签名，而玩家输错数字这种常见分支则交给 `Option` + `?? 0` 平滑处理。

---

## 课后挑战

做完主流程后，试着直接在 `starter/main.blood` 上挑战两个小升级：

1. **统计有效猜测次数**：在猜对的提示里加上“共猜了 N 次”。要求先输入 `abc` 或 `17` 时**不计入**次数，只有 `1..=16` 之间的有效猜测才累加。
   - **自测**：启动 `blood run`，先输 `abc`、再输 `17`，然后猜中，确认统计次数只算有效猜测。
2. **增加“差一点”提示**：修改 `hint`——当 `secret == 7` 时，猜 `6` 和 `8` 都返回 `"差一点"`，`7` 依然返回 `"猜对了"`。
   - **提示**：别忘了 `u64` 是无符号数，计算差值前先比较 `guess` 和 `secret` 的大小，避免 `6 - 7` 发生下溢。
   - **自测**：顺手更新 `starter/main.blood` 末尾的 `step1` 测试并运行 `blood test --tag step1` 验证！
