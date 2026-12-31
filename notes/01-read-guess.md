# 逐行读懂 `read_guess`

[精读笔记](README.md) · 出自 [01 · 猜数字](../01-guess/README.md#空行和文件末尾) · 相关笔记：[`Bytes`](bytes.md)

第 01 章用下面这个函数从标准输入读一行，再解析成猜测的数字。正文只讲了它在游戏里起什么作用，这篇笔记逐行拆开来看。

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

## 函数签名

```rust
priv fn read_guess() -> Option<u64> needs { std.sys.Stdio } fails { std.sys.IoError }
```

| 部分 | 含义 |
|---|---|
| `priv` | 只在本模块可见（`pub` 才会导出） |
| `-> Option<u64>` | `.Some(n)` 表示读到一行，`.None` 表示已到输入末尾（EOF） |
| `needs { std.sys.Stdio }` | 声明要用标准输入输出这个能力。调用方必须在能提供它的环境里调用，例如程序入口，或者测试里的 `provide { std.sys.Stdio.Capture } { ... }` |
| `fails { std.sys.IoError }` | 可能抛出 I/O 错误，调用方要用 `?`、`catch` 或 `??` 处理 |

Blood 的写法是先写 `-> 返回类型`，再写 `needs`/`fails`。

## 逐行解释

```rust
let line = std.bytes.Bytes.new()
```

新建一个空的可增长字节缓冲区。Blood 没有 `let mut`，变量本身就能改，修改的权限在调用时用 `mut line` 交出去。

```rust
while std.sys.Stdio.read_in_max(mut line, 1)? > 0 {
```

- 签名：`read_in_max(mut into: Bytes, max_bytes: u64) -> u64 fails { IoError }`。
- 它从 stdin 读一次，把**最多 `max_bytes` 个字节追加**到 `line` 末尾，返回实际读到的字节数，返回 `0` 就是 EOF。
- `mut line` 把 `line` 的独占可变借用交给函数。
- 后缀 `?` 遇到 `IoError` 时直接把错误传给调用方。
- **为什么一次只读 1 字节？** stdin 可能是管道，读进来的数据退不回去。如果一次读 4096 字节，下一行的内容会被这一次吃掉然后丢失。每次读 1 字节可以保证正好停在 `\n` 处，代价是每个字节一次系统调用。对交互式猜数游戏来说完全够用。

```rust
    if line.byte(line.len() - 1) == '\n' { break }
}
```

- `byte(i) -> u8` 取第 `i` 个字节，越界会 trap。
- 循环体只有在刚读到 1 个字节时才会执行，所以这时 `len() ≥ 1`，`len() - 1` 不会下溢。
- `'\n'` 是 `u8` 字面量。读到换行就结束本行。

```rust
if line.is_empty() { return .None }
```

一个字节都没读到就遇到 EOF（比如用户按了 Ctrl-D，或管道已经读完），返回 `.None`，调用方可以据此退出游戏循环。

```rust
let text = line.to_str() ?? ""
```

- `to_str() -> str fails { std.Malformed }` 校验 UTF-8，然后复制出一个**拥有所有权的** `str`。「借用 + 复制」具体指什么、还有哪些写法，见 [`Bytes` 笔记](bytes.md#to_str-的借用--复制是什么意思)。
- `?? ""` 表示失败时用默认值，非法 UTF-8 就当成空串。

```rust
.Some(std.num.parse_u64(text.trim()) ?? 0)
```

- `trim()` 去掉首尾空白，包括 `\n` 和 Windows 的 `\r`。
- `parse_u64(str) -> u64 fails { Malformed, std.Overflow }`，解析失败或溢出时用 `?? 0` 兜底。
- 最后一个表达式就是返回值，不需要写 `return`。

## 行为一览

| 输入 | 返回 |
|---|---|
| `42\n` | `.Some(42)` |
| `  7 \r\n` | `.Some(7)` |
| `abc\n` 或空行 `\n` | `.Some(0)` ⚠️ |
| 末尾没有换行的 `15` 后直接 EOF | `.Some(15)` |
| 直接 EOF | `.None` |
| 读取出错 | 抛出 `IoError` |

想自己确认，可以照正文里的测试，用 `Stdio.Capture` 喂一段输入：

```rust
test "read_guess table" {
    provide { std.sys.Stdio.Capture } {
        std.sys.Stdio.Capture.feed_text("42\n  7 \r\nabc\n\n15")
        assert read_guess()? == .Some(42)
        assert read_guess()? == .Some(7)
        assert read_guess()? == .Some(0)
        assert read_guess()? == .Some(0)
        assert read_guess()? == .Some(15)
        assert read_guess()? == .None
    }
}
```

⚠️ **设计上的取舍：** 非法输入会被当成 `0`，和用户真的输入 `0` 分不清。猜数字的范围从 1 开始，两者得到同一句提示，所以这里可以接受。如果想区分，可以把返回类型改成 `Option<Option<u64>>`，或者把 `std.Malformed` 和 `std.Overflow` 都加进 `read_guess` 的 `fails`，再用 `parse_u64(text.trim())?` 往上抛。正文的[「把解析错误传播出去，会影响谁？」](../01-guess/README.md#把解析错误传播出去会影响谁)演示了后一种改法的连锁反应。

## 一个小优化：省掉一次复制

`line` 在 `to_str()` 之后就不再使用了。这时可以把缓冲区直接变成字符串，不再另外复制一份：

```rust
let text = line.into_str() ?? ""
```

`into_str` 会拿走 `line`，之后再用 `line` 会编译报错。三种写法的区别见 [`Bytes` 笔记](bytes.md#怎么选)。

[精读笔记](README.md) · [回到第 01 章](../01-guess/README.md#空行和文件末尾)
