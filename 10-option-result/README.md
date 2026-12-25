# 10 · 给命令行端口设默认值

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../09-injection/) · [下一章](../11-ownership/)

[用双问号指定默认值](#用双问号指定默认值) · [区分格式错误和端口越界](#区分格式错误和端口越界) · [问号用法速查](#问号用法速查) · [源码和练习](#源码和练习)

这一章专门啃透 Blood 里最常见也最容易混用的三个符号：`Option`、`Result` 和问号一家子（`?`、`??`）。我们拿一个“读取命令行端口并拼出地址”的小工具当例子，把“没传”、“传了空值”和“传错了”三种情况理得清清楚楚。

## 没传参数和传了空格

规则很简单：用户压根没传端口时，默认用 `8080`；只要传了，哪怕只传了两个空格，也要认真检查它是不是合法端口。

```blood
test "blank port" {
    assert endpoint(.None).value()? == "http://localhost:8080"
    assert endpoint(.Some("  ")).error()? == .Invalid
    assert endpoint(.Some(" 80 ")).value()? == "http://localhost:80"
}
```

只有在 `.None` 时才会启用默认值 `8080`。如果是 `.Some("  ")`，去掉首尾空格后变成 `.Some("")`——它依然是“有值”，照样会送进解析器，而空字符串读不出数字，所以最终判为 `.Invalid`。

## 从命令行读端口

下面几条命令可以挨个试一遍（程序只打印拼好的 URL，不会真去监听端口）：

```sh
blood run
blood run -- " 3000 "
blood run -- ""
blood run -- abc
blood run -- 0
blood run -- 65536
blood test
```

| 命令行输入 | `arg(0)` 拿到的值 | 终端输出 | 退出码 |
|---|---|---|---|
| 不传参数 | `.None` | `http://localhost:8080` | 0 |
| `" 3000 "` | `.Some(" 3000 ")` | `http://localhost:3000` | 0 |
| `""` | `.Some("")` | 端口格式错误 | 1 |
| `abc` | `.Some("abc")` | 端口格式错误 | 1 |
| `0` 或 `65536` | 有值，但超出 `1..=65535` | 端口应在 1 到 65535 之间 | 1 |

每跑完一条，顺手敲一下 `echo $?` 就能看到退出码（`$?` 是 shell 自己的变量）。从 `main` 往里顺着读，数据一共经过四道关卡：

```text
std.sys.Env.arg(0)         Option<str>               用户到底传参数了吗？
        ↓
normalize                  Option<str>               有值就先把首尾空白修剪掉
        ↓
configured_port            u64 fails { PortError }   缺省用 8080，填错就按原因报错
        ↓
endpoint                   Result<str, PortError>    把拼好的地址或错误包装成值交给 main
```

## 用 Option 表示缺省参数

Blood 里的普通 `str` 没有 Java 那种随处可见的 `null`。如果一个字符串“可能不存在”，就必须显式把类型写成 `Option<str>`。以点号开头的 `.Some` 和 `.None` 是枚举分支的简写，编译器会根据上下文自动推断它属于 `Option`。

```blood
let missing: Option<str> = .None
let empty: Option<str> = .Some("")
let actual: Option<str> = .Some("3000")
```

| 我想表达什么 | Blood | Java |
|---|---|---|
| 没有值 | `.None` | `Optional.empty()` |
| 有一个空字符串 | `.Some("")` | `Optional.of("")` |
| 只想问有没有值 | `opt.is_some()` | `opt.isPresent()` |
| 只想问是不是空的 | `opt.is_none()` | `opt.isEmpty()` |
| 有值时才做某件事 | `if opt is .Some(x) { … }` | `opt.ifPresent(x -> …)` |
| 转换里面的值 | `opt.map(...)` | `opt.map(...)` |
| 转换函数本身也返回可选值 | `opt.and_then(...)` | `opt.flatMap(...)` |

为什么非要把“没传参数”和“传了空字符串”分这么开？因为空字符串是用户实实在在敲进来的内容。`trim()` 把全空白修成空字符串后，它到底算不算“缺省”，应该由业务规则说了算，而不是让类型系统替你偷偷吞掉。

### Option 上的单问号

```blood
priv fn normalize(move raw: Option<str>) -> Option<str> {
    let text = raw?
    .Some(text.trim())
}
```

这里的 `raw?` 就像个小开关：如果 `raw` 是 `.Some(" 3000 ")`，就把里面的字符串取出来赋给 `text`；要是碰上 `.None`，整个 `normalize` 直接在原地返回 `.None`，下面那行压根不执行。把它拆开写成等价的控制流，其实就是：

```blood
let .Some(text) = raw else { return .None }
```

顺便分清两个概念：`move raw` 说的是把所有权交给这个函数，而 `?` 决定控制流要不要提前返回，它们各自管一件事。在 Java 里，同样的效果通常用 `map` 来写：

```java
static Optional<String> normalize(Optional<String> raw) {
    return raw.map(String::strip);
}
```

记住一个小前提：只有当外层函数也返回 `Option<...>` 时，你才能在里面对 `Option` 用 `?` 提前返回；要是外层必须返回普通的 `str`，那就要么给个默认值，要么改改外层签名，把“有没有”交给调用方处理。

## 用双问号指定默认值

先看下面这两行代码，心里猜一下：如果用户输入 `"abc"`，两行分别会算出什么？

```blood
let text = normalize(move raw) ?? "8080"
let port = parse_port(text) ?? 8080
```

第一行在 `Option<str>` 上兜底，只处理“没传”的情况——`"abc"` 显然是传了的，所以会被原样送去解析并报错；第二行直接给可能失败的 `parse_port` 兜底，结果无论是格式写错了还是端口号越界了，统统都会悄悄变成 `8080`！**所以本章正式代码里只采用了第一种策略，绝不掩盖用户的拼写错误。**

另外，`.Some(0)`、`.Some(false)`、`.Some("")` 都属于“已经有值”，`??` 会忠实地把它们留下来，而且只要左边有值，右边的兜底表达式压根不会被执行（[测试文件](port_tests.blood)最后一条专门用计数器验证了这种惰性求值）。

```java
String text = normalize(raw).orElse("8080");
String other = normalize(raw).orElseGet(() -> loadDefault());
```

如果默认值是个死常量，Java 的 `orElse("8080")` 就够用；可要是默认值需要现场算出来，Blood 的 `opt ?? load_default()` 行为其实更像 Java 的 `orElseGet`——Java 如果错写成 `orElse(loadDefault())`，不管需不需要默认值都会先把 `loadDefault()` 跑一遍。

## 区分格式错误和端口越界

`Option` 只能告诉你“没有”，却没法说清“为什么错”。这时候就要先定义自己的错误枚举，并在函数签名里声明可能抛出它：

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

这里有两道检查：`std.num.parse_u64` 先把文本转成无符号整数——像 `"abc"` 或 `"-1"` 这种格式不对的会报 `std.Malformed`，像 `"18446744073709551616"` 这种连 `u64` 都装不下的会报 `std.Overflow`。紧接着 `catch` 把这两种底层错误翻译成业务自己的 `PortError`。最后再加一道端口范围检查：`0` 和 `65536` 虽然都是合法的 `u64`，但超出本例要求的 `1..=65535`，照样 `fail .OutOfRange`。

- `fails { PortError }` 写在签名里，相当于 Java 的 `throws PortException`。
- `fail .Invalid` 用来主动触发错误，相当于 `throw new PortException(...)`。
- `catch` 负责在当场拦截错误；这里的用法是把底层错误“翻译”成更贴合业务的错误再往上抛。

### 可能失败的调用后面也能写 ?

```blood
priv fn configured_port(move raw: Option<str>) -> u64 fails { PortError } {
    let text = normalize(move raw) ?? "8080"
    parse_port(text)?
}
```

成功时 `parse_port(text)?` 直接算出端口号；失败时，这个 `?` 会把 `PortError` 沿着 `fails` 通道往外送。Java 方法只要声明了 `throws`，内部调别的抛异常方法通常不用加任何符号；而 Blood 要求写上 `?`，让你一眼就能看清哪一行可能中途跳出。

## 用 Result 返回地址或错误

比比看下面这两个函数签名：

```blood
// parse_port(text: str) -> u64 fails { PortError }
// endpoint(move raw: Option<str>) -> Result<str, PortError>
```

第一种用 `fails` 走错误通道，调用方必须接住错误或继续往上抛；第二种干脆把成败打包成一个普通的 `Result<str, PortError>` 返回值——拿到手以后，想存进列表、慢慢检查或者延后处理都随你。

`Result<T, E>` 有 `.Ok(T)` 和 `.Err(E)` 两个分支，两边都带着数据。能把具体的出错原因带在身上，正是它和 `Option<T>` 最大的区别。

```blood
priv fn endpoint(move raw: Option<str>) -> Result<str, PortError> {
    let result: Result<u64, PortError> = try configured_port(move raw)
    let port = result?
    .Ok("http://localhost:$port")
}
```

1. 先用 `try configured_port(...)` 把单错误类型的失败“装进盒子里”，成功变成 `.Ok(port)`，失败变成 `.Err(error)`。正因为当场装盒了，`endpoint` 自己的签名也就不再需要写 `fails { PortError }`。
2. 接着 `result?` 试着拆开盒子：拿到端口就继续往下走；要是 `.Err(e)`，就直接提前返回 `.Err(e)`，后面的字符串拼接根本不跑。注意这里外层的成功类型从 `u64` 变成了 `str`，错误类型 `PortError` 保持不变。
3. 最后 `main` 用 `match` 分别接住 `.Ok(url)`、`.Err(.Invalid)` 和 `.Err(.OutOfRange)`，打印不同文案并返回对应的退出码。

其实上面第 2、3 两行合在一起，等价于下面这段更直白的 `match`：

```blood
match result {
    .Ok(port) => .Ok("http://localhost:$port"),
    .Err(error) => .Err(error),
}
```

### 一个编译器会拦住的误用

在 Blood 0.0.23 中，下面这两种“失败时用 8080 兜底”的写法都能编译通过，但注意它们左边的类型完全不同：

```blood
let a = parse_port("abc") ?? 8080

let result: Result<u64, PortError> = try parse_port("abc")
let b = result.unwrap_or(8080)
```

如果你手滑直接写 `result ?? 8080`，编译器会报 `type_mismatch` 把你拦下——因为 `try` 已经把失败变成了携带错误信息的 `Result` 值，而不是 `fails` 调用或 `Option`。如果你后面还要根据不同错误做区分，就用 `match`；只有确定真的不在乎具体原因时，才用 `.unwrap_or(8080)`。

此外，两者之间还能随时互转：`option.ok_or(error)` 可以把 `.None` 补上原因变成 `.Err(error)`；反过来 `result.ok()` 会把 `.Err` 扔掉原因变成 `.None`——不过一旦丢了错误原因，可就找不回来了。

## Java 对照

下面这段对照片段可以直接放进 Java 17 的类里（需导入 `java.util.Optional` 和 `java.math.BigInteger`）。Java 用受检异常往外传错误原因；为了让超长整数也能顺利走到越界分支，这里借用了 `BigInteger`（只针对本章这组示例输入做对比）。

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

两边思路其实很一致：把“没填”交给可选值，把“填错了”交给带原因的错误。区别只在于代码组织：Java 版一路把异常抛到 `main` 才 `try/catch`；Blood 版则在 `endpoint` 里用 `try` 转成了 `Result`。当然，Blood 也完全可以一路用 `fails` + `?` 透传到入口再 `catch`，全看调用方需要怎么消费。

回头看看[第 8 章的批量下载](../08-download/main.blood)，那里正是因为每个请求都必须保留各自的成败结果（不能因为第一个请求挂了就让后面成功的请求白跑），才用 `Result` 把每条请求的结果装进列表里。

## 问号用法速查

| 左边是什么类型 | 后面写 `?` 会怎样 | 想要默认值时写什么 |
|---|---|---|
| `Option<T>` | 拆出 `T`；遇到 `.None` 就让当前函数提前返回 `.None` | `opt ?? fallback` |
| `Result<T, E>` | 拆出 `T`；遇到 `.Err(e)` 就让当前函数提前返回 `.Err(e)` | `result.unwrap_or(fallback)` |
| `f() -> T fails { E }` 的调用 | 拿到 `T`；失败时沿着 `fails` 通道继续往外抛 | `f() ?? fallback` |

记住一点：用 `?` 之前，外层函数的返回值或 `fails` 签名得接得住它提前抛出的东西。排错时如果不确定该写哪一个，先在草稿纸上标出左边的实际类型，答案马上就出来了。也可以在本章目录跑这几条命令查实时文档：

```sh
blood guide effects
blood show --docs std.num.parse_u64
blood map --sig 'std.Option.*'
blood map --sig 'std.Result.*'
```

## 源码和练习

[完整示例](main.blood) · [八个测试](port_tests.blood)

1. **把全空白也当成缺省**：只改 `normalize`，让 `"   "` 和 `""` 统统返回 `.None`。更新第一条测试，确认它们都走回默认端口 `8080`，而 `"abc"` 依然报格式错误。顺便想一想：要是偷懒直接在 `parse_port` 后面接 `?? 8080`，哪条测试会挂掉？
2. **细分出第三种错误**：给 `PortError` 增加 `.Zero`，把端口 `0` 单独分出去。改完先跑一次 `blood check`，看看编译器怎么提醒你 `main` 里的 `match` 漏了一个分支；补齐提示语和测试，确认 `0`、`65536`、`abc` 会给出三种互不相同的错误。
3. **一次处理一整批端口**：依次处理 `"3000"`、`"abc"` 和 `"8080"`，把三个结果放进 `Vec<Result<str, PortError>>`。写断言验证第 1 项和第 3 项都成功了、第 2 项是 `.Invalid`——中间的失败绝不能拦住最后一个端口。
