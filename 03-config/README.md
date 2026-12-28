# 03 · 读写 JSON 配置

[目录](../README.md#章节目录) · [上一章 · 学生成绩](../02-grades/) · [动手练习](#动手练习) · [下一章 · 命令行待办清单](../04-todo/)

启动服务之前，我们想确认配置里的服务名和监听端口是否正确。为此写一个命令行工具，读入 `config.json`，显示它读到的两个值，再把这份配置另存为 `config.out.json`，方便与原文件对照。

```json
{"name":"Cyper","port":18766}
```

用这份配置运行检查工具，终端会显示一行文字，`config.out.json` 里则是刚才那一行 JSON。

```text
Cyper 将使用端口 18766
```

把输入改成下面这样，终端输出照旧，写出的文件仍是开头那一行 JSON。

```json
{
  "port": 18766,
  "name": "Cyper"
}
```

检查工具如果只是复制文件，第二次输出也会跟着换行。它先把 JSON 读成程序里的字段，再从字段生成 JSON，因此两次输出相同。

## 从文件读出一个配置

像上一章用 `Student` 存姓名和分数一样，我们用一个结构体存服务名和端口。要让它能读写 JSON，在声明上加一行 `@derive(std.Json)`。

```rust
@derive(std.Json)
priv struct Config { name: str, port: u16 }
```

`@derive` 让编译器按字段名和类型为 `Config` 生成编解码实现。用 Java 和 Jackson 时，可以把 `Config.class` 传给 `readValue`。Blood 把目标类型写在 `decode<Config>` 的尖括号里。编译器生成的代码仍要等到运行时才能检查文件里的数据。

```rust
priv fn load(path: str) -> Config needs { std.sys.Fs }
    fails { std.sys.IoError, std.Malformed, std.json.Bad } {
    let text = std.sys.Fs.read_text(path)?
    std.json.decode<Config>(text)?
}
```

第一行函数体负责读文件，并确认文件内容是合法的 UTF-8。第二行把得到的 `str` 解码成 `Config`，所以读完之后可以直接用 `config.port` 拿到一个整数。这里选 `u16`，解码时便会拒绝小于 0 或大于 65535 的整数。至于端口 0 能不能用于当前服务，由使用配置的程序决定。对 `u16` 来说，0 是合法值。

`needs { std.sys.Fs }` 声明了读取文件所需的服务。函数用 `fails` 列出可能传给调用方的错误。两行末尾的 `?` 都表示成功就取值，失败就从 `load` 返回错误。

| 输入 | 停下的位置 | 传播的错误 |
|---|---|---|
| 找不到 `config.json` | `read_text` 读文件 | `std.sys.IoError` |
| 文件含有无效的 UTF-8 字节 | `read_text` 转成文本 | `std.Malformed` |
| `"port":"abc"`、`"port":65536` 或没有 `port` | `decode<Config>` 解码字段 | `std.json.Bad` |

第一章用 `?? 0` 把无法解析的猜测变成范围提示，让玩家继续输入。端口配置有误时，程序无法从文件中推断出用户想用哪个端口。让错误从 `load` 传出去，调用方可以报告错误并结束本次运行。

## 读到有效配置再写出

```rust
pub fn main() needs { std.sys.Fs, std.sys.Stdio }
    fails { std.sys.IoError, std.Malformed, std.json.Bad } {
    let config = load("config.json")?
    let json = std.json.encode(config)
    std.sys.write_text("config.out.json", json)?
    std.sys.Stdio.write_out("${config.name} 将使用端口 ${config.port}\n")?
}
```

`decode` 要靠我们指定想读出什么类型。反过来，`encode(config)` 从实参就能推断出 `Config`，再用为它生成的编码器写出 JSON。输出中的数字来自 `config.port`，字段的排列和空白由编码器决定。

如果把文件里的 `18766` 改成 `"abc"`，`load` 会在解码时失败。`main` 第一处 `?` 会把错误传出去，后面的 `write_text` 根本不会执行，上一次成功生成的 `config.out.json` 还能读到。这里的保证只涉及输入阶段。写输出文件时发生 I/O 错误，程序会报告失败，输出文件可能已经被改动。

`main` 沿用了 `load` 的三种错误。后两次写入也可能出错，仍归在 `std.sys.IoError` 里。签名还增加了 `std.sys.Stdio`，因为文件系统负责落盘，终端输出由另一个服务负责。

## 往返之后比较字段

要验证程序能读回自己写出的配置，可以把一个 `Config` 编码后写入文件，再调用 `load` 并逐一比较字段。这样，即使以后调整了编码格式，测试检查的仍是程序真正会用到的值。

```rust
test "configuration survives a JSON round trip" {
    provide { std.sys.MemFs } {
        let original = Config { name: "Cyper", port: 18766 }
        std.sys.write_text("config.json", std.json.encode(original))?
        let copy = load("config.json")?
        assert copy.name == original.name
        assert copy.port == original.port
    }
}
```

在 `provide` 的作用范围里，`write_text` 和 `load` 用的是同一份内存文件系统。即使当前目录有一个同名文件，测试也只会读到自己刚写入的数据。`load` 只声明它需要 `Fs`，所以可以继续接收路径，无须为了测试增设传入字符串或输入流的接口。[第 09 章](../09-injection/)会展开讲怎样给自己的服务选择实现。

往返测试送去解码的都是编码器刚生成的合法数据。要检查坏配置，直接交给解码器一份写错的端口。

```rust
test "wrong field type is rejected" {
    let text = r#"{"name":"Cyper","port":"abc"}"#
    assert (try std.json.decode<Config>(text)).is_err()
}
```

`r#"..."#` 保留 JSON 里的双引号，不用逐个转义。这里希望解码失败，因此用 `try` 把成功或失败保留为一个 `Result`，再用 `.is_err()` 检查有没有失败。如果写成 `let config = std.json.decode<Config>(text)?`，解码失败就会直接判为测试失败。[第 10 章](../10-option-result/)会用命令行端口说明什么时候该保留错误，什么时候该继续传播。

## 动手练习

用 Blood 0.0.25，从仓库根目录进入练习包。两个待完成的函数和分步测试都在 [starter/main.blood](starter/main.blood) 中。

```sh
cd 03-config/starter
blood check
blood test --list
blood test --tag step1
```

起点能通过静态检查，共有 3 条测试。第一次跑 `step1` 时，拒绝字符串端口的测试已经通过，因为它直接调用解码器。往返测试会失败，因为 `load` 仍返回占位值。

| 位置 | 要实现的行为 | 验收命令 |
|---|---|---|
| `TODO(Step 1)` · `load` | 把指定文件读成 `Config`。读取和解码失败时，把相应错误交给调用方 | `blood test --tag step1`，2 条 |
| `TODO(Step 2)` · `main` | 读入 `config.json`，生成 `config.out.json`，打印服务名和端口 | `blood test --tag step2`，1 条 |

`step2` 同时提供 `MemFs` 和 `Stdio.Capture`，再调用真实的 `main`。测试读回输出文件并检查字段，终端文字则用一次实际运行确认。

```sh
blood run
cat config.out.json
```

预期打印 `Cyper 将使用端口 18766`，输出文件内容为 `{"name":"Cyper","port":18766}`。想验证坏配置会保留上次输出，可以先把输入端口改成 `8080`，运行一次确认输出已更新。再把端口改成 JSON 字符串 `"abc"`，重跑时应报 `std.json.Bad`，输出文件里的端口仍是 `8080`。实验结束后把输入端口恢复为 `18766`。

```sh
blood test
blood check
blood lint main.blood
blood build
```

3 条测试都应通过。用 `diff -u main.blood ../solution/main.blood` 对照[参考实现](solution/main.blood)时，重点比较 `load` 和 `main`。参考包只有 2 条测试，不使用分步标签。

### 给配置加一个开关

给 `Config` 增加 `debug: bool`。改好 `config.json`，再更新测试中构造的结构体、合法的 JSON 输入和往返断言。运行程序后，检查写出的字段是否为 `"debug":true`。字符串端口测试也要带上合法的 `debug`，否则即使修好端口，测试仍可能因为缺字段而通过。

### 整数范围和业务规则

分别给解码器传入端口 `65535`、`65536` 和 `0`。用 `?` 解码两个合法值并检查端口，用 `try` 断言越界值被拒绝。假设有一个部署要求端口必须是固定的非零值，这条规则放在读取 JSON 时检查，还是在启动服务前检查？考虑同一个配置读取函数能否被允许自动分配端口的服务复用。

[上一章 · 学生成绩](../02-grades/) · [目录](../README.md#章节目录) · [下一章 · 命令行待办清单](../04-todo/)
