# 10 · 没填、填错和成功：Option、Result、? 与 ??

[课程目录](../README.md) · [上一章](../09-injection/) · [完整示例](main.blood) · [八个测试](port_tests.blood) · [下一章](../11-ownership/)

假设你在写一个本地开发工具。用户没指定端口时用 8080，指定 3000 就用 3000。如果用户写成了 `3OOO`（字母 O），程序应该提醒他改正。若把这种错误也变成 8080，用户很可能一直在访问错误的端口。

本章只生成地址，不监听端口。学完后，你应该能判断**什么时候可以给默认值，什么时候应该把错误原因交给调用者**。

## 1. 先预测，再运行

在本章目录运行。`b` 是本机的 `blood` 快捷命令，`--` 后面的参数交给示例程序。

```sh
b run
b run -- " 3000 "
b run -- ""
b run -- abc
b run -- 0
b run -- 65536
b test
```

| 输入 | 读取到的值 | 输出 | 退出码 |
|---|---|---|---|
| 不传参数 | `.None` | `http://localhost:8080` | 0 |
| `" 3000 "` | `.Some(" 3000 ")` | `http://localhost:3000` | 0 |
| `""` | `.Some("")` | 端口格式错误 | 1 |
| `abc` | `.Some("abc")` | 端口格式错误 | 1 |
| `0` 或 `65536` | 有值，但超出本例范围 | 端口应在 1 到 65535 之间 | 1 |

在任一条命令后立即运行 `echo $?` 可以查看退出码。这里的 `$?` 是 shell 语法。把程序里的代码从入口往里读，能看到数据经过四步。

```text
std.sys.Env.arg(0)         Option<str>         用户传参数了吗？
        ↓
normalize                  Option<str>         有值就去掉首尾空白
        ↓
configured_port            u64 fails { PortError }   缺省用 8080，填错就失败
        ↓
endpoint                   Result<str, PortError>    把成功地址或错误交给 main
```

## 2. Option 只回答有没有值

Blood 的普通 `str` 没有 Java 的通用 `null`。允许缺少字符串时，把类型写成 `Option<str>`。点号开头的 `.Some` 和 `.None` 是枚举分支的简写，编译器从周围的类型推断所属枚举。

```blood
let missing: Option<str> = .None
let empty: Option<str> = .Some("")
let actual: Option<str> = .Some("3000")
```

| 意图 | Blood | Java |
|---|---|---|
| 没有值 | `.None` | `Optional.empty()` |
| 有一个空字符串 | `.Some("")` | `Optional.of("")` |
| 只判断有没有 | `opt.is_some()` | `opt.isPresent()` |
| 只判断缺失 | `opt.is_none()` | `opt.isEmpty()` |
| 有值才执行一段逻辑 | `if opt is .Some(x) { … }` | `opt.ifPresent(x -> …)` |
| 转换内部值 | `opt.map(...)` | `opt.map(...)` |
| 转换函数也返回可选值 | `opt.and_then(...)` | `opt.flatMap(...)` |

为什么要区分没传参数和传了空字符串？空字符串是用户实际输入的内容。`trim()` 可以把空白变成空字符串，是否要进一步把它当作缺失由业务规则决定。

### Option 上的单问号

```blood
priv fn normalize(move raw: Option<str>) -> Option<str> {
    let text = raw?
    .Some(text.trim())
}
```

执行 `raw?` 时，如果拿到 `.Some(" 3000 ")`，局部变量 `text` 就是里面的字符串；遇到 `.None`，整个 `normalize` 立即返回 `.None`，下一行不会执行。把这一行展开来读，就是下面的控制流。

```blood
let .Some(text) = raw else { return .None }
```

`move raw` 表示把这个可选字符串的所有权交给函数。`?` 负责决定后续控制流，两者解决的问题不同。Java 里可以用 `map` 表达相同的转换。

```java
static Optional<String> normalize(Optional<String> raw) {
    return raw.map(String::strip);
}
```

如果外层函数要返回普通 `str`，就无法直接把 `.None` 当成返回值。此时可以提供默认字符串，或者调整函数签名，让调用者来决定。

## 3. 双问号放在哪里，会改变程序行为

比较下面两行，先想一想输入 `abc` 时分别会发生什么。

```blood
let text = normalize(move raw) ?? "8080"
let port = parse_port(text) ?? 8080
```

第一行在 `Option<str>` 上处理缺失，得到普通 `str`。`"abc"` 是存在的值，所以它会被保留。第二行在一个可能失败的调用上处理失败，得到普通 `u64`。无论格式错误还是超出范围，都会变成 8080。**本章正式代码只使用第一行的默认策略。**

`.Some(0)`、`.Some(false)`、`.Some("")` 都会保留原值。左边已经有值时，`??` 右边的表达式不会执行。测试文件最后一例用计数器验证了这一点。

```java
String text = normalize(raw).orElse("8080");
String other = normalize(raw).orElseGet(() -> loadDefault());
```

对于固定常量，Java 的 `orElse("8080")` 很直观。如果默认值需要计算，Blood 的 `opt ?? load_default()` 在求值时机上更像 `orElseGet`。Java 写 `orElse(loadDefault())` 时，会先执行 `loadDefault()` 再调用 `orElse`。

## 4. 用 fails 和 fail 表达“为什么失败”

`Option` 只有一种缺失状态，无法区分格式错误与越界。先定义一个错误枚举，再让解析函数声明它可能产生这种错误。

```blood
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

这里有两层判断。`parse_u64` 负责把文本读成无符号整数。`abc` 和 `-1` 格式不对，`18446744073709551616` 超过 `u64` 上限。`catch` 把这两种底层错误转成程序自己的错误。之后再检查业务范围，`65536` 虽然能放进 `u64`，仍然不是本例允许的端口。

- `fails { PortError }` 写在签名里，类似 Java 的 `throws PortException`。
- `fail .Invalid` 在执行时产生一次失败，类似 `throw new PortException(...)`。
- `catch` 在当前位置处理错误。本例的处理方式是把底层错误转换后继续抛出。

### 可能失败的调用后面也能写 ?

```blood
priv fn configured_port(move raw: Option<str>) -> u64 fails { PortError } {
    let text = normalize(move raw) ?? "8080"
    parse_port(text)?
}
```

成功时 `parse_port(text)?` 的值就是端口号。失败时 `PortError` 沿 `fails` 通道交给调用者。Java 中声明 `throws` 后通常直接调用即可；Blood 在这里用 `?` 明确标出传播点。

## 5. Result 把成功和失败都变成值

对比两个签名。第一种调用需要处理它可能产生的失败。第二种直接返回一个枚举值，调用方可以保存它、放进集合，或者稍后再决定怎么办。

```blood
// parse_port(text: str) -> u64 fails { PortError }
// endpoint(move raw: Option<str>) -> Result<str, PortError>
```

`Result<T, E>` 的两个分支分别是 `.Ok(T)` 和 `.Err(E)`。二者都带数据。能拿到错误原因，正是它和 `Option<T>` 的重要区别。

```blood
priv fn endpoint(move raw: Option<str>) -> Result<str, PortError> {
    let result: Result<u64, PortError> = try configured_port(move raw)
    let port = result?
    .Ok("http://localhost:$port")
}
```

1. `try configured_port(...)` 把单一错误类型的失败捕获为 `.Err(error)`，成功则产生 `.Ok(port)`。所以 `endpoint` 不必再声明 `fails { PortError }`。
2. `result?` 取得成功值。遇到 `.Err(e)` 时提前返回 `.Err(e)`，跳过地址拼接。这里内外成功类型从 `u64` 变成了 `str`，错误类型仍为 `PortError`。
3. `main` 用 `match` 区分 `.Ok(url)`、`.Err(.Invalid)` 和 `.Err(.OutOfRange)`，最后选择输出内容和退出码。

把第 2、3 行合起来，可以用显式分支表达同样的逻辑。

```blood
match result {
    .Ok(port) => .Ok("http://localhost:$port"),
    .Err(error) => .Err(error),
}
```

### 一个编译器会拦住的误用

在 Blood 0.0.22 中，下面两种写法都能提供默认端口。请留意左边的类型。

```blood
let a = parse_port("abc") ?? 8080

let result: Result<u64, PortError> = try parse_port("abc")
let b = result.unwrap_or(8080)
```

直接写 `result ?? 8080` 会收到 `type_mismatch`。`try` 已经把失败捕获成了枚举，`.Err(e)` 里有错误数据，而 `.None` 不带数据。要根据错误类型采取不同措施，就用 `match`，别急着丢掉错误。

还可以主动转换。`option.ok_or(error)` 把缺失变成指定的错误，`result.ok()` 把失败变成 `.None`。后者会丢掉错误原因，来回转换也找不回来。

## 6. 用 Java 写同一条处理链

下面是可放入 Java 17 类中的对照片段，需导入 `java.util.Optional` 和 `java.math.BigInteger`。Java 用受检异常把原因交给调用者。这里用 `BigInteger` 让超长的十进制整数也能走越界分支，对比范围限于本章示例输入。

```java
enum Reason { INVALID, OUT_OF_RANGE }

static class PortException extends Exception {
    final Reason reason;
    PortException(Reason reason) { this.reason = reason; }
}

static int parsePort(String text) throws PortException {
    // 和 Blood 的无符号十进制解析一致，允许前导加号。
    if (!text.matches("[+]?[0-9]+")) {
        throw new PortException(Reason.INVALID);
    }
    BigInteger n = new BigInteger(text);
    if (n.signum() <= 0 || n.compareTo(BigInteger.valueOf(65535)) > 0) {
        throw new PortException(Reason.OUT_OF_RANGE);
    }
    return n.intValue();
}

static String endpoint(Optional<String> raw) throws PortException {
    String text = raw.map(String::strip).orElse("8080");
    return "http://localhost:" + parsePort(text);
}

public static void main(String[] args) {
    Optional<String> raw = args.length == 0
        ? Optional.empty() : Optional.of(args[0]);
    try {
        System.out.println(endpoint(raw));
    } catch (PortException e) {
        System.err.println(e.reason == Reason.INVALID
            ? "端口格式错误" : "端口应在 1 到 65535 之间");
        System.exit(1);
    }
}
```

两版都把“缺少配置”交给可选值处理，把“配置有误”交给具名错误处理。Java 版一直传播异常到 `main`；Blood 版在 `endpoint` 里用 `try` 把失败变成了返回值。这是代码组织上的选择。若只需一路向上传播，Blood 也可以一直用 `fails` 和 `?`，到入口再 `catch`。

回看[第 8 章](../08-download/main.blood)的批量下载，每个请求都需要保留各自的结果。若第一个请求失败就退出，后面的成功结果也没机会写入文件。这就是把错误保存成 `Result` 值很有用的场景。

## 7. 看到问号先看左边

| 左边是什么 | 写 `?` 时 | 希望使用默认值时 |
|---|---|---|
| `Option<T>` | 取出 T，缺失则提前返回 `.None` | `opt ?? fallback` |
| `Result<T, E>` | 取出 T，失败则提前返回 `.Err(e)` | `result.unwrap_or(fallback)` |
| `f() -> T fails { E }` 的调用 | 取得 T，失败沿错误通道传播 | `f() ?? fallback` |

外层签名要能接住相应的返回值或失败。排错时先在纸上标出每一步的类型，再决定该用哪个问号。可以在本章运行以下命令查本机文档。

```sh
b guide effects
b show --docs std.num.parse_u64
b map --sig 'std.Option.*'
b map --sig 'std.Result.*'
```

## 课后练习

1. **允许空白表示缺省**。只改 `normalize`，让 `"   "` 和 `""` 都返回 `.None`。更新第一条测试，确认两者都会得到 8080，`"abc"` 仍报格式错误。想一想，若在 `parse_port` 后面直接加 `?? 8080`，哪个测试会失败？
2. **增加第三种错误**。把 0 单独映射为 `.Zero`。先执行 `b check`，观察 `main` 的 `match` 缺了哪个分支。补齐提示和测试后，确认 0、65536、abc 得到三个不同的错误。
3. **保留整批结果**。依次处理 `"3000"`、`"abc"` 和 `"8080"`，将三个结果存入 `Vec<Result<str, PortError>>`。断言第 1、3 项成功，第 2 项为 `.Invalid`。不要让中间一次失败阻止最后一项执行。
