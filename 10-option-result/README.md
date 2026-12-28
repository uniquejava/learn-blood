# 10 · 给命令行端口设默认值

[目录](../README.md#章节目录) · [上一章 · 给同一本书换运费](../09-injection/) · [动手练习](#动手练习) · [下一章 · 给学生改名](../11-ownership/)

一个命令行工具要根据端口参数拼出本地服务地址。省略参数时用 8080，传入 `" 3000 "` 则用 3000。

```text
http://localhost:3000
```

把 `3000` 末尾的数字 0 误写成字母 O，传给程序的就是 `300O`。这时程序应该报告格式错误。要是悄悄改用 8080，用户可能连到另一项服务。因此，只有省略参数时才应该使用默认端口。

## 空字符串也占了一个参数位置

`std.sys.Env.arg(0)` 返回一个 `Option<str>`。没有参数时是 `.None`。传入一个带引号的空字符串时，有一个参数，只是它的内容为空，所以是 `.Some("")`。用 Java 的 `Optional<String>` 也有同样的区分，`Optional.of("")` 仍然有值。

我们需要去掉端口两端的空白，并保留参数原本有没有出现的信息。

```rust
priv fn normalize(move raw: Option<str>) -> Option<str> {
    let text = raw?
    .Some(text.trim())
}
```

前几章用 `?` 传播错误，这里用它传递「没给参数」这个结果。`raw` 是 `.Some(text)` 时，`raw?` 取出里面的字符串。`raw` 是 `.None` 时，`normalize` 直接返回 `.None`，跳过下面的 `trim()`。

`" 3000 "` 变成 `.Some("3000")`，只含空白的字符串变成 `.Some("")`。因此可以在规范化之后再用 `??` 选择默认值，依然能区分空字符串和没传参数。

```rust
let text = normalize(move raw) ?? "8080"
```

调用方把原始参数的所有权交给 `normalize`，由它从 `Option` 里取出字符串。因此函数声明和调用处都写了 `move raw`。移交后再读原变量，编译器会报错。

当调用结果是 `.Some("")`，整行的值就是空字符串，右边的默认值不会被求值。就像 Java 的 `orElseGet` 那样，只有缺值才需要计算后备值。哪怕 `Option` 里面装的是 0 或 `false`，`??` 照样取它。

## 端口格式有误，还是数值越界？

现在端口已经是一段确定的字符串。`""`、`"300O"` 和 `"65536"` 都不能用，给用户的提示却应该有所区别。前两种要检查输入格式，后一种要换成范围内的数。

[第 03 章](../03-config/)把端口解码成 `u16`，依靠类型拦住 65535 以上的值。这里还要拒绝 0，并区分解析错误和范围错误，所以先按无符号整数解析，再检查端口的范围。

```rust
@derive(Copy, Eq)
priv enum PortError { Invalid, OutOfRange }

priv fn parse_port(text: str) -> u64 fails { PortError } {
    let n = std.num.parse_u64(text) catch {
        std.Malformed { .. } => fail .Invalid,
        std.Overflow { .. } => fail .OutOfRange,
    }
    if n == 0 || n > 65535 { fail .OutOfRange }
    n
}
```

`enum` 定义了一种枚举类型 `PortError`，它的两个变体只需要名称，不携带额外数据。`Copy` 允许复制这个简单值，`Eq` 让测试能用 `==` 比较错误。函数签名写的是 `u64 fails { PortError }`，成功会给出整数，失败会沿错误通道报告其中一个变体。

`parse_u64` 成功时，`catch` 不执行任何分支，结果直接绑定给 `n`。解析失败时，`catch` 按错误类型选分支，`{ .. }` 表示不需要错误里的其他字段。每个分支用 `fail` 结束函数，发出调用方能识别的端口错误。比如 `"-1"` 含有无符号格式不接受的负号，属于 `.Invalid`。`"18446744073709551616"` 连 `u64` 都放不下，解析时就归为 `.OutOfRange`。`"65536"` 则能读成整数，接下来才被端口范围检查拒绝。

把两个步骤合起来，先决定用哪段文字，再解析它。

```rust
priv fn configured_port(move raw: Option<str>) -> u64 fails { PortError } {
    let text = normalize(move raw) ?? "8080"
    parse_port(text)?
}
```

末尾的 `?` 延续了前几章的用法。解析失败时，它把同一个 `PortError` 沿 `fails` 传出去。要是写成 `parse_port(text) ?? 8080`，空串、拼错和越界的端口都会得到 8080，失败原因也会丢掉。在猜数字游戏里，这种合并让各种错误猜测共用一条提示。在这里，它会把用户明确指定的端口换掉。

## 把地址或错误交给程序入口

如果只处理一个端口，`main` 可以直接用 `catch` 分别处理两种错误。假如还想一次检查一批端口，第二项写错了，仍然要为第三项生成地址。用一个列表保存每项的地址或出错原因，会比遇到第一处错误就退出更合适。

`endpoint` 先处理其中一项。它返回 `Result<str, PortError>`，其中 `.Ok` 装地址，`.Err` 装端口错误。这样，不管这一项是否成功，调用方都能拿到一个值。

```rust
priv fn endpoint(move raw: Option<str>) -> Result<str, PortError> {
    let result: Result<u64, PortError> = try configured_port(move raw)
    let port = result?
    .Ok("http://localhost:$port")
}
```

`try` 把调用拿到的整数装成 `.Ok(port)`，把原本沿 `fails` 传出的错误装成 `.Err(error)`。下一行再对这个 `Result` 写 `?`。成功就取出整数并拼地址，失败就从 `endpoint` 直接返回带原错误的 `.Err`。因此不传参数会一路算出 `.Ok("http://localhost:8080")`，而传入空串则得到 `.Err(.Invalid)`。

回头看三个问号，值能否继续使用，取决于问号左边的表达式。失败或缺失该往哪里走，取决于函数签名。

| 写法 | 无法继续时 |
|---|---|
| `raw?` | 提前结束 `normalize`，返回 `.None` |
| `parse_port(text)?` | 从 `configured_port` 传播 `PortError`，由调用方处理这次失败 |
| `result?` | 提前结束 `endpoint`，返回 `.Err(error)`，错误保留在 `Result` 里 |

回到开头的命令行工具，`main` 每次只处理一个参数。假如在这里调用 `result.ok()`，两个不同的 `.Err` 就都会变成 `.None`，再也没法给出有针对性的提示。保留整个 `Result`，用 `match` 区分地址、格式错误和范围错误。

```rust
pub fn main() -> u8 needs { std.sys.Env, std.sys.Stdio } fails { std.sys.IoError } {
    let result = endpoint(std.sys.Env.arg(0))
    match result {
        .Ok(url) => {
            std.sys.Stdio.write_out("$url\n")?
            0
        },
        .Err(.Invalid) => {
            std.sys.Stdio.eprintln("端口格式错误")
            1
        },
        .Err(.OutOfRange) => {
            std.sys.Stdio.eprintln("端口应在 1 到 65535 之间")
            1
        },
    }
}
```

`match` 先区分 `.Ok` 和 `.Err`，再从 `.Err` 里区分两个具体原因。每个分支的最后一个表达式给出退出码。所有端口错误都在这里处理完毕，`main` 的 `fails` 只需要列出 `write_out` 可能传播的 `std.sys.IoError`。

## 动手练习

用 Blood 0.0.25，从仓库根目录进入练习包。在 [starter/main.blood](starter/main.blood) 完成四步，[port_tests.blood](starter/port_tests.blood) 已准备好分步测试。

```sh
cd 10-option-result/starter
blood check
blood test --list
blood test --tag step1
```

起点可以通过静态检查，共有 10 条测试。`step1` 的 3 条中，验证 `??` 的 2 条已经通过，检查 `normalize` 保留空字符串的那条会失败。

| 位置 | 验收行为 | 命令 |
|---|---|---|
| `TODO(Step 1)` · `normalize` | 传播缺失。全空白变成 `.Some("")` | `blood test --tag step1`，3 条 |
| `TODO(Step 2)` · `parse_port` | `"80"` 得到 80，非法格式与超出范围走不同错误分支 | `blood test --tag step2`，2 条 |
| `TODO(Step 3)` · `configured_port`、`endpoint` | 只在缺少参数时用 8080。接受 1 和 65535，并保留具体失败原因 | `blood test --tag step3`，5 条 |
| `TODO(Step 4)` · `main` | 读第一个参数，输出地址或具体错误，并给出相应的退出码 | `blood check` 后按下表运行 |

这 10 条测试都不调用 `main`。补完入口后，对照以下例子检查输出和退出码。错误提示应写到标准错误。

| 命令 | 输出 | 退出码 |
|---|---|---:|
| `blood run` | `http://localhost:8080` | 0 |
| `blood run -- " 3000 "` | `http://localhost:3000` | 0 |
| `blood run -- ""` | `端口格式错误` | 1 |
| `blood run -- "   "` | `端口格式错误` | 1 |
| `blood run -- abc` | `端口格式错误` | 1 |
| `blood run -- 0` | `端口应在 1 到 65535 之间` | 1 |
| `blood run -- 65536` | `端口应在 1 到 65535 之间` | 1 |

```sh
blood test
blood check
blood lint main.blood
blood lint port_tests.blood
blood build
```

验收通过后，用 `diff -u main.blood ../solution/main.blood` 对照实现。练习包的 10 条测试带分步标签，参考包将相同场景合并成 8 条测试。

### 改动一条规则

- 把显式空串也当成缺省。在 `normalize` 改一处，更新空串和全空白的测试，确认它们都得到 8080，而 `"abc"` 仍报告格式错误。把默认值改到 `parse_port` 之后，会怎样影响非法格式测试？
- 单独报告端口 0。给 `PortError` 增加 `.Zero`，让 `parse_port("0")` 发出新错误。先用 `blood check` 找到漏掉这个分支的地方，再补上提示和测试。确认 0、65536 和 `abc` 分别得到三种提示。
- 一次处理一批端口。依次把 `"3000"`、`"abc"` 和 `"8080"` 交给 `endpoint`，将三个结果都存进 `Vec<Result<str, PortError>>`。检查中间的 `.Err(.Invalid)` 和前后两个地址。若在收集前对 `Result` 使用 `?`，还会处理最后一个端口吗？

[上一章 · 给同一本书换运费](../09-injection/) · [目录](../README.md#章节目录) · [下一章 · 给学生改名](../11-ownership/)
