# 01 · 猜数字

[目录](../README.md#章节目录) · [动手练习](#动手练习) · [下一章](../02-grades/)

我们用 Blood 写一个猜数字的游戏。程序从 1 到 16 中随机选一个整数。你每猜一次，它就告诉你猜大了还是猜小了，直到你猜中为止。

下面是程序运行时的一段对话。

```text
猜一个数（1 到 16）> 8
大了
猜一个数（1 到 16）> 6
小了
猜一个数（1 到 16）> 7
猜对了
```

游戏的主循环很简单，读入一个数，跟答案比较，再打印结果。我们从中间那一步写起。它只需要两个整数，既不用访问终端，也不用生成随机数。

## 一次猜测

```rust
priv fn hint(guess: u64, secret: u64) -> str {
    if guess < secret { "小了" }
    else if guess > secret { "大了" }
    else { "猜对了" }
}
```

`hint(8, 7)` 返回 `"大了"`。这个函数没有一处写了 `return`。

在 Java 里，`if` 决定执行哪条语句。在 Blood 里，它还可以像 Java 的条件表达式 `a ? b : c` 那样产生一个值。这里三个分支的值都是字符串，整个 `if` 表达式又恰好是函数体的最后一个表达式，它的值就成了函数的返回值。

函数签名说明了输入和返回值的类型。`priv fn` 声明了一个私有函数，接收两个 `u64`（64 位无符号整数），`-> str` 指明它返回一个字符串。

把开头的三次猜测分别传给 `hint`，就能得到那三句提示。可要是第一回猜的是 17，`hint(17, 7)` 也会返回「大了」。这条提示毫无用处。哪怕不知道答案，我们也知道 17 比所有可能的答案都大。

在比较之前，先把超出范围的猜测排除掉。

```rust
priv fn hint(guess: u64, secret: u64) -> str {
    if guess < 1 || guess > 16 { "请输入 1 到 16 的整数" }
    else if guess < secret { "小了" }
    else if guess > secret { "大了" }
    else { "猜对了" }
}
```

现在 `hint` 可以处理任何一个 `u64`。接下来得从标准输入里读出这么一个数。

## 从一行文本到一个整数

终端送来的是一行文本。假定这一行已经保存在 `text` 里，下面的 `let` 把转换结果命名为 `guess`。

```rust
let guess = std.num.parse_u64(text.trim()) ?? 0
```

输入 `"8\n"` 时，`trim()` 去掉换行符，`parse_u64` 把剩下的 `"8"` 解析成整数 8。Blood 能从右侧的表达式推断出 `guess` 的类型。

如果输入的是 `"abc\n"`，解析就会失败。用 Java 写这段代码，我们大概会捕获 `NumberFormatException`，打印一条提示，然后开始下一轮。这里已经有一个函数知道该打印什么了。只要把 0 传给 `hint`，就能得到「请输入 1 到 16 的整数」。

这正是 `?? 0` 的作用。`parse_u64` 遇到格式错误或整数溢出时，表达式取值为 0。这样写的代价是，等到 `hint` 收到 0 时，已经无从知道用户输入的是 `0`、`abc` 还是空行。只要三者得到的提示相同，这个取舍就很合算。

这样处理的前提是程序确实读到了一行。假如把几次猜测写进文件，用它作为程序的标准输入，最后一行猜错了，程序就没有下一次猜测可读了。

如果把「没有下一行」也当作 0，程序就会不断提示重新输入，再读时又遇到文件末尾。我们需要一种能让循环停下来的返回值。

## 空行和文件末尾

Java 的 `BufferedReader.readLine()` 对此有个很实用的约定。读到空行返回 `""`，没有下一行才返回 `null`。即使最后一行没有换行符，它也会先把这一行交给调用方。

我们希望 `read_guess()` 保留这个区别，只是把每行文字换成解析后的整数。于是它的返回类型从设想中的 `u64` 变成了 `Option<u64>`。读到一行就返回 `.Some(guess)`，没有下一行才返回 `.None`。前导点是简写，编译器从返回类型就能确定这两个变体属于 `Option`。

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

`Bytes.new()` 创建一个空的字节缓冲区。循环把读到的字节追加进去，直到读到换行符或输入结束。只有缓冲区里一个字节也没有，函数才会返回 `.None`。

和 `hint` 相比，函数签名在返回类型后面多出了两项。用 Java 写一个承担相同职责的方法，签名大概是 `OptionalLong readGuess(BufferedReader in) throws IOException`。对照着看，最显眼的差别是 Blood 这边的参数列表空了。

输入源的依赖写在了 `needs { std.sys.Stdio }` 里。`read_guess` 需要标准输入输出服务，具体由谁提供，留给调用环境决定。稍后我们就能用同一个函数从终端和内存里读取数据。

`fails { std.sys.IoError }` 和 `throws IOException` 类似，声明读取本身可能失败。Blood 还要求在调用处表明如何处理失败。这里 `read_in_max(mut line, 1)` 后面跟着一个 `?`，读取成功就拿到字节数，失败就立刻把错误从 `read_guess` 传出去。

为什么读取用 `?`，后面两次转换却都用 `??`？即使这一行的内容有问题，下一行仍然可能是有效的猜测。于是 `line.to_str() ?? ""` 把无效的 UTF-8 当作空字符串，解析失败再用 0 代替。要是输入流本身出了故障，换个数字也无济于事，错误就交给调用方处理。

### 最后一个 7 会不会丢？

把刚才的输入缩短到最后两次猜测，写成 `"6\n7"`。注意 7 后面没有换行符。

`read_in_max(mut line, 1)` 每次向缓冲区追加至多一个字节，返回本次追加的字节数。`mut line` 表示把 `line` 可变地借给这个函数。Blood 要求在调用处也标出 `mut`，读代码时就能看出哪个参数可能被修改。

第一次调用 `read_guess()`，读到换行符就跳出循环，留下 7 等下次再读。每次只读一个字节的好处就在这里。若一次读进了整段 `"6\n7"`，函数就得想办法把多读的 7 保存到下次调用。

第二次调用，先读到 7，再读时返回了 0。这里有两个不同的长度。**最后一次读取的字节数是 0，缓冲区的长度却是 1。** 所以循环结束后，`line.is_empty()` 为假，函数照常返回 `.Some(7)`。到第三次调用，缓冲区才是空的。

同一个判断也处理了空行。只含换行符的缓冲区长度仍是 1，等 `trim()` 把它变成空字符串时，我们已经知道这次确实读到了一行。

> 精读：[逐行读懂 `read_guess`](../notes/01-read-guess.md) 把这个函数的签名和每一行拆开讲，并列出各种输入的返回值。[`Bytes` 笔记](../notes/bytes.md) 整理了字节缓冲区的常用 API，解释 `to_str()` 为什么叫「借用 + 复制」，以及什么时候改用 `into_str()` 或视图。

## 把游戏跑起来

先沿用开头那局的答案 7。程序从公开的 `main` 函数开始执行。它要向终端写提示，也要调用 `read_guess`，这两件事需要同一个 `Stdio` 服务，都可能产生 `IoError`。

```rust
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    let secret: u64 = 7
    while true {
        std.sys.Stdio.write_out("猜一个数（1 到 16）> ")?
        let .Some(guess) = read_guess()? else { return }
        std.sys.Stdio.write_out("${hint(guess, secret)}\n")?
        if guess == secret { return }
    }
}
```

循环中间那行 `let` 同时处理了两种可能中断游戏的情况。

```rust
let .Some(guess) = read_guess()? else { return }
```

右边的 `?` 先处理读取失败。只有调用成功，返回的 `Option` 才会参与左边的模式匹配。`let ... else` 在匹配成功时把里面的数绑定给 `guess`，遇到 `.None` 则执行 `return`，正常结束游戏。

如果输入 `abc`，得到的是 `.Some(0)`，匹配照样成功。下一行的 `${hint(guess, secret)}` 会把 `hint(0, 7)` 返回的范围提示插入字符串。再输入 8、6、7，就能看到开头那段对话。最后一次先输出「猜对了」，随即退出，无须再读一次来确认输入是否结束。

### 每局换一个答案

到目前为止，程序每次运行的答案都是 7。把入口的前两行换成下面的写法，循环可以原样保留。

```rust
pub fn main() needs { std.sys.Stdio, std.sys.Random } fails { std.sys.IoError, std.os.Errno } {
    let secret = std.sys.Random.bytes(1)?[0].to_u64() % 16 + 1
```

获取随机字节需要 `std.sys.Random`，还可能产生 `std.os.Errno`。和刚才的版本相比，`main` 的签名恰好多了一项依赖和一种错误。`hint` 和 `read_guess` 都不受影响。

这里选 16 有个方便之处。一个随机字节有 256 种取值，取出这个字节并转成 `u64` 后，对 16 取余再加 1，每个答案恰好对应 16 种取值。如果把上限改成 10，照搬同一个公式，答案 1 到 6 就会各比 7 到 10 多一种取法。

## 怎样验证空行不会打断游戏？

回到答案为 7 的那一局。如果玩家在 8 和 6 之间多按了一次回车，游戏应该给出范围提示，接着读 6。要验证这一点，先看 `read_guess` 交给循环的是 `.Some(0)` 还是 `.None`。单独测试这个函数，连随机数都不需要生成。

这次让测试提供输入，最后的 7 仍然不带换行符。Java 测试通常会给方法传入一个包装了 `StringReader` 的 `BufferedReader`。在 Blood 里，`read_guess` 已经用 `needs` 声明了依赖，测试就可以用 `provide` 为它选择一个在内存中工作的实现。

```rust
test "blank line and final guess" {
    provide { std.sys.Stdio.Capture } {
        std.sys.Stdio.Capture.feed_text("8\n\n6\n7")
        assert read_guess()? == .Some(8)
        assert read_guess()? == .Some(0)
        assert read_guess()? == .Some(6)
        assert read_guess()? == .Some(7)
        assert read_guess()? == .None
    }
}
```

`test` 后的字符串是测试名，`assert` 检查每次读取的结果。在 `provide` 的范围内，`Stdio.Capture` 用一段内存模拟终端，`feed_text` 写进去的内容就是 `read_guess` 的输入。测试中的 `?` 会让读取错误直接导致测试失败。读到文件末尾则是正常结果，最后一条断言检查的正是这个结果。

把这段输入交给答案为 7 的游戏，和开头那局相比，输出只会多一句「请输入 1 到 16 的整数」。如果把空行误当成输入结束，游戏就会在第一次回答「大了」之后退出。

## 动手练习

首次运行示例前，先按[快速上手](../README.md#快速上手)检查环境。从 `learn-blood` 根目录进入[练习包](starter/)，只修改 [starter/main.blood](starter/main.blood)。

```sh
cd 01-guess/starter
blood check
blood test --list
blood test --tag step1
```

起点能通过静态检查，列出 4 条测试。`hint` 暂时返回空字符串，所以最后一条命令选中的 2 条测试都会失败。

### 实现两个函数

| 位置 | 验收条件 | 命令 |
|---|---|---|
| `TODO(Step 1)` · `hint` | 答案为 7 时，0 和 17 越界，1 和 16 参与比较，7 命中 | `blood test --tag step1` |
| `TODO(Step 2)` · `read_guess` | `"8\n12"` 保留最后的 12，`"abc\n\n7"` 依次得到 0、0、7，之后才是 `.None` | `blood test --tag step2` |

每组各 2 条。此时即使 `main` 还是空的，4 条测试也能全部通过。

### 用固定输入验证入口

在 `TODO(Step 3)` 处补全主循环。先用 `let secret: u64 = 7` 固定答案，分别覆盖猜中和输入耗尽两条退出路径。

```sh
blood check
printf '8\n6\n7' | blood run
printf '6' | blood run
```

第一条管道应依次输出「大了」「小了」「猜对了」，猜中后不再输出提示符。第二条管道应输出「小了」，再打印一次提示符，然后因 EOF 退出。主循环在读取之前就写了提示符，所以这两次运行的末尾不同。

恢复随机答案，再跑一次完整检查。

```sh
printf '17\nabc\n' | blood run
blood test
blood check
blood lint main.blood
blood build
```

无论答案是多少，前两行都应得到范围提示，随后读到 EOF。4 条测试、静态检查、lint 和构建应全部通过。

用 `diff -u main.blood ../solution/main.blood` 对照[参考实现](solution/main.blood)时，保留练习包的分步标签和测试。参考实现只有 3 条测试，没有分步标签，也少了单独验证非法输入和空行的那一条。

## 进一步验证

### 把解析错误传播出去，会影响谁？

把 `read_guess` 的最后一行临时改为下面的写法。

```rust
.Some(std.num.parse_u64(text.trim())?)
```

运行 `blood check`，会看到 `unhandled_failure`。`read_guess` 只声明了 `std.sys.IoError`，而 `parse_u64` 还可能产生 `std.Malformed` 和 `std.Overflow`。

试着把这两种错误加进 `read_guess` 的 `fails`，再检查一次。报错位置会移到 `main` 的 `read_guess()?`。如果一路传播到入口，输入 `abc` 就会让程序退出。要保留输错后继续猜的行为，就得在某一层处理解析错误。做完实验后恢复原来的签名和 `?? 0`。

### 猜中之后还会多读一行吗？

把循环提取到 `play(secret: u64)`，让 `main` 只负责生成答案并调用 `play(secret)?`。这样 `play` 只需要 `std.sys.Stdio`，测试也就可以固定答案，直接检查循环退出时的输入和输出。

```rust
test "stop at the winning guess" {
    provide { std.sys.Stdio.Capture } {
        std.sys.Stdio.Capture.feed_text("7\n12\n")
        play(7)?
        assert std.sys.Stdio.Capture.stdin_left() == 3
        let output = std.sys.Stdio.Capture.stdout_text()?
        assert output == "猜一个数（1 到 16）> 猜对了\n"
    }
}
```

`stdin_left()` 返回未消费的字节数。猜中后应完整留下 `"12\n"`。试着在猜中后的 `return` 前插入 `let ignored = read_guess()?`，再运行 `blood test`。输出文本没变，第一条断言却会报 `0 != 3`。只检查标准输出，就会漏掉这次多余的读取。删掉多余的调用，确认测试重新通过。

[目录](../README.md#章节目录) · [下一章 · 学生成绩](../02-grades/)
