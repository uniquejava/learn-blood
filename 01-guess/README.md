# 01 · 猜数字

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [源码](main.blood) · [下一章](../02-grades/)

这一章用不到 50 行代码写一个终端猜数字游戏，顺便带你认识 Blood 的函数、`if` 表达式、循环输入和错误处理。

## 比较两个数

游戏的核心是判断“猜大还是猜小”。在 `hint(6, 7)` 里，第一个数是玩家猜的数，第二个数是正确答案。测试时把答案固定成 `7`，一次就能把三种提示语都测一遍：

```blood
test "guess one higher and one lower" {
    assert hint(6, 7) == "小了"
    assert hint(8, 7) == "大了"
    assert hint(7, 7) == "猜对了"
}
```

把上面这段 `test` 粘到 [main.blood](main.blood) 末尾，运行 `blood test`，每一条 `assert` 都会替你验证一种情况。下面就是游戏里实际用来做判断的 `hint` 函数：

```blood
priv fn hint(guess: u64, secret: u64) -> str {
    if guess < 1 || guess > 16 { "请输入 1 到 16 的整数" }
    else if guess < secret { "小了" }
    else if guess > secret { "大了" }
    else { "猜对了" }
}
```

这里 `u64` 是无符号 64 位整数，`str` 是字符串。有意思的是，Blood 里的 `if` 本身就是一个表达式，分支末尾的值会自动作为结果返回，不需要额外写 `return`。比如猜 `6` 时第二个条件成立，函数就直接返回 `"小了"`。

那要是猜 `0` 呢？虽然 `0` 也比 `7` 小，但第一行先把越界范围拦住了，所以你会收到 `"请输入 1 到 16 的整数"`。

## 读一行输入

在当前目录运行 `blood run` 启动游戏。下面是一局答案恰好为 `7` 的对话记录：

```text
猜一个数（1 到 16）> abc
请输入 1 到 16 的整数
猜一个数（1 到 16）> 6
小了
猜一个数（1 到 16）> 7
猜对了
```

负责从终端读入这一行并转成数字的函数长这样：

```blood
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

这段逻辑其实很直白：`read_in_max` 每次从标准输入读一个字节，一碰到换行符 `'\n'` 就跳出循环。接着 `trim()` 把末尾的换行和前后空白去掉，`parse_u64` 再把文本解析成数字。如果用户输入了 `abc` 这种无法解析的内容，`?? 0` 就会给它兜底成一个 `0`——正好落在 1 到 16 之外，后面自然会提示输入有误，玩家也能继续猜。

如果玩家只是直接敲了回车（空行），缓冲区里依然有一个 `'\n'` 字节，同样按无效输入处理；只有碰到文件末尾（EOF）、连一个字节都没读到时，`line.is_empty()` 才为真，函数返回 `.None`，主循环也就顺势退出了。想试试的话，可以在空提示符处按 `Ctrl+D`。

## 随机选一个答案

```blood
let secret = std.sys.Random.bytes(1)?[0].to_u64() % 16 + 1
```

一个字节共有 256 种取值，刚好是 16 的 16 倍。对 16 取余得到 `0` 到 `15`，再加 `1`，就能均匀地落到 `1` 到 `16` 上——比如随机抽到 `6` 或 `22`，算出来的答案都是 `7`。`main` 在循环外面只抽这一次，所以同一局游戏里答案不会半路变卦。

## Java 对照

```java
static String hint(long guess, long secret) {
    if (guess < 1 || guess > 16) return "请输入 1 到 16 的整数";
    if (guess < secret) return "小了";
    if (guess > secret) return "大了";
    return "猜对了";
}
```

注意一个小差别：Java 的 `long` 是有符号的，而 Blood 这里的 `u64` 无符号（最小就是 `0`）。另外，Blood 函数签名上用 `needs` 列出它要用到的外部能力（这里是标准输入输出 `std.sys.Stdio`），用 `fails` 声明可能向外抛出的错误（`std.sys.IoError`）。在这段代码里，读取终端本身出错会通过 `?` 向上退出程序，但玩家输错数字则由 `?? 0` 优雅接住，不会把游戏弄崩。

## 练习

1. **记录有效猜测次数**：在猜对的提示里加上“共猜了 N 次”。试着先输入一次 `abc` 再猜对，确认乱输的 `abc` 不会计入次数。
2. **增加“差一点”提示**：给 `hint` 加上这条分支——固定答案为 `7` 时，输入 `6` 和 `8` 都提示“差一点”，`7` 依然提示“猜对了”。提示：做差之前先比较大小，别让无符号数相减发生下溢。

改完记得跑一遍 `blood test` 检查边界条件。如果你前面把“比较两个数”那段测试也加进了源码，做第 2 题时别忘了把 `6` 和 `8` 的预期字符串同步改成 `"差一点"`。
