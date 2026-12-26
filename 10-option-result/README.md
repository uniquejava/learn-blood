# 10 · 给命令行端口设默认值

[目录](../README.md#章节目录) · [上一章](../09-injection/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../11-ownership/)

这一章专门啃透 Blood 里最常见也最容易混用的三个概念：`Option`、`Result` 和问号一家子（`?`、`??`）。我们拿一个“读取命令行端口并拼出地址”的小工具当例子，把“没传”、“传了空值”和“传错了”三种情况理得清清楚楚。

## 先看成品效果

这个命令行工具会从参数里读取端口号，校验它在 `1..=65535` 范围内后拼出地址并打印（不会真去监听端口）；如果参数不合法，则往标准错误输出具体原因并返回退出码 `1`：

```sh
blood run
# 输出：http://localhost:8080（退出码 0）

blood run -- " 3000 "
# 输出：http://localhost:3000（退出码 0）

blood run -- "   "
# stderr：端口格式错误（退出码 1）

blood run -- abc
# stderr：端口格式错误（退出码 1）

blood run -- 0
# stderr：端口应在 1 到 65535 之间（退出码 1）

blood run -- 65536
# stderr：端口应在 1 到 65535 之间（退出码 1）
```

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

想先体验成品？可以先到 `solution/` 里跑一轮上面的命令：

```sh
cd 10-option-result/solution
blood run
blood run -- " 3000 "
```

体验完记得回到 `10-option-result/`，我们从 `starter/` 开始分 4 步亲手把它写出来。

---

## 准备工作：认识起点文件并运行初始检查

打开 [starter/](starter/) 目录，里面有三个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson10`、入口 `lesson10.main` 和工具链版本 `0.0.23`。
- [starter/main.blood](starter/main.blood)：源码骨架，**已经提前为你保留好了错误枚举 `@derive(Copy, Eq) priv enum PortError { Invalid, OutOfRange }`**，以及留着 `TODO(Step 1)` ~ `TODO(Step 4)` 标记的五个函数位置。
- [starter/port_tests.blood](starter/port_tests.blood)：独立测试文件，包含 10 条按步骤打好 `@tag` 的测试（覆盖缺失与空串、边界端口、惰性兜底、`Option`/`Result` 互转等）。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 10-option-result/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的分步测试：

- `@tag("step1")`：`normalize keeps empty string distinct from missing`、`a default keeps zero and false`、`option fallback runs only when missing`
- `@tag("step2")`：`parse_port separates invalid format from out of range`、`defaulting a failure discards the reason`
- `@tag("step3")`：`missing is different from an empty string`、`trim and accept both endpoints`、`result propagates the reason`、`convert between missing and failed`、`result default`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `normalize`——用 `Option` 区分“没传”和“空字符串”

Blood 里的普通 `str` 没有 Java 那种随处可见的 `null`。如果一个字符串“可能不存在”，就必须显式把类型写成 `Option<str>`。以点号开头的 `.Some` 和 `.None` 是枚举分支的简写，编译器会根据上下文自动推断它属于 `Option`。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `normalize` 函数。

### 写什么

把 `normalize` 补全为：

```rust
// 只去掉首尾空白。显式传入的空字符串仍然是一个值。
priv fn normalize(move raw: Option<str>) -> Option<str> {
    let text = raw?
    .Some(text.trim())
}
```

### 为什么这样写

1. **为什么把“没传参数”和“传了空格”分这么开**：如果用户只传了 `"  "`，去掉首尾空白后会变成 `.Some("")`——它依然代表“用户确实传了一个参数”，只是内容为空。我们不想让类型系统偷偷把空字符串吞成 `.None` 进而静默用上默认端口，而是交给后续解析器按 `.Invalid` 诚实报错。
2. **Option 上的单问号 `?`**：这里的 `raw?` 就像个小开关：如果 `raw` 是 `.Some(" 3000 ")`，就把里面的字符串取出来赋给 `text`；要是碰上 `.None`，整个 `normalize` 直接在原地返回 `.None`，下面那行压根不执行。把它拆开写成等价的控制流，其实就是：
   ```rust
   let .Some(text) = raw else { return .None }
   ```
   （我们在[第 01 章](../01-guess/)已经用过 `let ... else` 解构 `Option`。）
3. **分清 `move` 和 `?`**：`move raw` 说的是把所有权交给这个函数，而 `?` 决定控制流要不要提前返回，它们各自管一件事。记住前提：只有当外层函数也返回 `Option<...>` 时，才能在里面对 `Option` 用 `?` 提前返回。
4. **顺便认识 `Option` 常用写法**：

   | 我想表达什么 | Blood | Java |
   |---|---|---|
   | 没有值 | `.None` | `Optional.empty()` |
   | 有一个空字符串 | `.Some("")` | `Optional.of("")` |
   | 只想问有没有值 | `opt.is_some()` | `opt.isPresent()` |
   | 只想问是不是空的 | `opt.is_none()` | `opt.isEmpty()` |
   | 有值时才做某件事 | `if opt is .Some(x) { … }` | `opt.ifPresent(x -> …)` |
   | 转换里面的值 | `opt.map(...)` | `opt.map(...)` |
   | 转换函数本身也返回可选值 | `opt.and_then(...)` | `opt.flatMap(...)` |

### 怎么验证

在 `10-option-result/starter` 目录下运行第 1 步的测试：

```sh
blood test --tag step1
```

预期 3 条测试全部通过：除了验证 `normalize(.Some("   ")) == .Some("")`，测试还会确认 `.Some(0)`、`.Some(false)` 在 `??` 下不会被当成缺省值吞掉，且 `??` 右边的兜底函数只在左边为 `.None` 时才会被求值（惰性求值，类似 Java 的 `orElseGet` 而不是急切的 `orElse`）。

> **常见小坑**：如果你习惯性地在 `normalize` 里顺手加了 `if text.trim().is_empty() { return .None }`，那测试里验证空字符串的断言就会失败！

---

## Step 2：实现 `parse_port`——用 `fails` 与 `catch` 区分失败原因

`Option` 只能告诉你“没有”，却没法说清“为什么错”。前面保留的 `@derive(Copy, Eq) priv enum PortError { Invalid, OutOfRange }` 正是用来把“格式不对”和“数字越界”分开。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `parse_port` 函数。

### 写什么

把 `parse_port` 补全为：

```rust
// 数字格式错误和数值太大是两类不同的失败。
priv fn parse_port(text: str) -> u64 fails { PortError } {
    let n = std.num.parse_u64(text) catch {
        std.Malformed { .. } => fail .Invalid,
        std.Overflow { .. } => fail .OutOfRange,
    }
    if n == 0 || n > 65535 { fail .OutOfRange }
    n
}
```

### 为什么这样写

1. **错误翻译（`catch` + `fail`）**：`std.num.parse_u64`（我们在[第 01 章](../01-guess/)、[第 03 章](../03-config/)都见过它）把文本转成无符号整数时，像 `"abc"` 或 `"-1"` 会报 `std.Malformed`，像 `"18446744073709551616"` 这种连 `u64` 都装不下的大数会报 `std.Overflow`。紧接着 `catch` 把这两种底层错误当场翻译成业务自己的 `.Invalid` 和 `.OutOfRange` 再往上抛。
2. **业务范围校验**：`0` 和 `65536` 虽然都是合法的 `u64`，但超出端口号要求的有效范围 `1..=65535`，同样需要主动 `fail .OutOfRange`。
3. **签名里的 `fails { PortError }`**：相当于 Java 的 `throws PortException`，`fail .Invalid` 相当于 `throw`。这样调用方一眼就知道这个函数可能因为哪些业务原因失败。

### 怎么验证

运行第 2 步的 2 条测试：

```sh
blood test --tag step2
```

预期 2 条测试全部通过（一条验证 `"abc"`/`"-1"`/`"0"`/`"65536"`/`"18446744073709551616"`/`" 1 "`/`"65535"` 的精确分类，另一条验证 `parse_port("abc") ?? 8080` 虽然能直接给失败兜底，但会扔掉具体错误原因）。

> **常见小坑**：如果忘了写 `std.Overflow { .. } => fail .OutOfRange` 而把两种错误都笼统映射成 `.Invalid`，超大整数就会走错分支。

---

## Step 3：实现 `configured_port` 和 `endpoint`——用 `??`、`try` 和 `Result` 组装结果

先看清这两个函数在设计上的分工：

```rust
// configured_port(move raw: Option<str>) -> u64 fails { PortError }
// endpoint(move raw: Option<str>) -> Result<str, PortError>
```

前者走 `fails` 错误通道，调用方必须接住错误或继续往上抛；后者用 `try` 把成败打包成一个普通的 `Result<str, PortError>` 值——拿到手以后，想存进列表（就像[第 08 章](../08-download/)批量下载把每条请求的结果装进列表那样）、慢慢检查或者延后处理都随你。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `configured_port` 和 `endpoint` 函数。

### 写什么

把这两个函数补全如下：

```rust
// 只有缺少参数时才选默认端口。
priv fn configured_port(move raw: Option<str>) -> u64 fails { PortError } {
    let text = normalize(move raw) ?? "8080"
    parse_port(text)?
}

// 把可能失败的调用变成一个可以传递的值。
priv fn endpoint(move raw: Option<str>) -> Result<str, PortError> {
    let result: Result<u64, PortError> = try configured_port(move raw)
    let port = result?
    .Ok("http://localhost:$port")
}
```

### 为什么这样写

1. **双问号 `??` 放在 `normalize` 后面，绝不放在 `parse_port` 后面**：比较一下：
   ```rust
   let text = normalize(move raw) ?? "8080"
   let port = parse_port(text) ?? 8080
   ```
   第一行只给“没传参数（`.None`）”兜底——用户传了 `"abc"` 时，它依然会被原样送去 `parse_port` 并诚实报错；第二行直接给可能失败的 `parse_port` 兜底，结果无论是格式错了还是端口越界，统统都会悄悄变成 `8080`！**所以这里必须把 `?? "8080"` 放在 `normalize` 后面，绝不掩盖用户的拼写错误。**
2. **可能失败的调用后面写 `?`**：Java 方法只要声明了 `throws`，内部调别的抛异常方法通常不用加符号；而 Blood 要求在 `parse_port(text)?` 末尾写出 `?`，让你一眼就能看清哪一行会沿着 `fails` 通道中途跳出。
3. **`try` 装盒 + `Result` 上的 `?`**：`try configured_port(move raw)` 把单错误类型的失败“装进盒子里”，成功变成 `.Ok(port)`，失败变成 `.Err(error)`，因此 `endpoint` 签名里就不再需要 `fails { PortError }`。紧接着 `let port = result?` 试着拆开盒子：拿到端口就拼出 `.Ok("http://localhost:$port")`；要是 `.Err(e)`，就直接提前返回 `.Err(e)`。这两行等价于：
   ```rust
   match result {
       .Ok(port) => .Ok("http://localhost:$port"),
       .Err(error) => .Err(error),
   }
   ```
4. **一个编译器会拦住的误用**：在 Blood 0.0.23 中，`parse_port("abc") ?? 8080` 可以编译，但如果你手滑对 `Result` 变量写 `result ?? 8080`，编译器会报 `type_mismatch` 把你拦下——对 `Result` 兜底要用 `result.unwrap_or(8080)`。此外，两者还能随时互转：`option.ok_or(error)` 把 `.None` 补上原因变成 `.Err(error)`；反过来 `result.ok()` 会把 `.Err` 扔掉原因变成 `.None`。

### 怎么验证

运行第 3 步的 5 条测试：

```sh
blood test --tag step3
```

预期 5 条测试全部通过（`"missing is different from an empty string"`、`"trim and accept both endpoints"`、`"result propagates the reason"`、`"convert between missing and failed"`、`"result default"`）。

---

## Step 4：实现 `main`——用 `match` 分支处理结果并设置退出码

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 4)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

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

### 为什么这样写

1. **`std.sys.Env.arg(0)` 返回 `Option<str>`**：我们在[第 04 章](../04-todo/)用过它——和 C/Go/Rust 不同，Blood 的 `arg(0)` 拿到的**不是程序名本身**，而是 `blood run --` 后面的第一个业务参数；没传参数时正好返回 `.None`，无缝对接 `endpoint`！
2. **穷尽匹配 `Result<str, PortError>`**：`match result` 把 `.Ok(url)`、`.Err(.Invalid)` 和 `.Err(.OutOfRange)` 全部覆盖到位。正常情况往标准输出打印 URL 并返回退出码 `0`；异常情况用 `eprintln` 把可读提示写到标准错误流并返回 `1`。

### 怎么验证

在 `10-option-result/starter` 目录下依次检查并测试五组典型输入：

```sh
blood check
blood run
blood run -- 3000
blood run -- "   "
blood run -- 0
blood run -- abc
```

预期依次输出：

- `blood run` → `http://localhost:8080`
- `blood run -- 3000` → `http://localhost:3000`
- `blood run -- "   "` → 标准错误打印 `端口格式错误`，退出码为 `1`
- `blood run -- 0` → 标准错误打印 `端口应在 1 到 65535 之间`，退出码为 `1`
- `blood run -- abc` → 标准错误打印 `端口格式错误`，退出码为 `1`

---

## 最终验收

在 `10-option-result/starter` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood lint port_tests.blood
blood build
```

10 条测试全部通过、静态检查和构建全绿之后，回到 `10-option-result/` 用 `diff` 检查你的代码和参考答案：

```sh
cd ..
diff -ru starter solution
```

---

## Java / Rust 对照

下面这段 Java 17 代码实现了完全相同的逻辑（需导入 `java.util.Optional` 和 `java.math.BigInteger`）。为了让超长整数也能顺利走到越界分支而不是在 `Integer.parseInt` 里抛出同一种 `NumberFormatException`，这里借用了 `BigInteger`：

```java
// Java 17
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

再对照一下 Rust 的等价写法（Rust 没有独立的 `fails` 通道，统一用 `Result<T, E>` 返回并配合 `?` 传播）：

```rust
// Rust
fn normalize(raw: Option<String>) -> Option<String> {
    Some(raw?.trim().to_string())
}

fn parse_port(text: &str) -> Result<u16, PortError> {
    // 在 Rust 里若需区分空串/非法字符和 Overflow，通常检查 IntErrorKind
    let n: u64 = text.parse().map_err(|_| PortError::Invalid)?;
    if n == 0 || n > 65535 { return Err(PortError::OutOfRange); }
    Ok(n as u16)
}

fn endpoint(raw: Option<String>) -> Result<String, PortError> {
    let text = normalize(raw).unwrap_or_else(|| "8080".to_string());
    let port = parse_port(&text)?;
    Ok(format!("http://localhost:{port}"))
}
```

### 问号用法速查

| 左边是什么类型 | 后面写 `?` 会怎样 | 想要默认值时写什么 |
|---|---|---|
| `Option<T>` | 拆出 `T`；遇到 `.None` 就让当前函数提前返回 `.None` | `opt ?? fallback` |
| `Result<T, E>` | 拆出 `T`；遇到 `.Err(e)` 就让当前函数提前返回 `.Err(e)` | `result.unwrap_or(fallback)` |
| `f() -> T fails { E }` 的调用 | 拿到 `T`；失败时沿着 `fails` 通道继续往外抛 | `f() ?? fallback` |

记住一点：用 `?` 之前，外层函数的返回值或 `fails` 签名得接得住它提前抛出的东西。也可以在 `starter/` 目录下运行下面几条命令查实时文档：

```sh
blood guide effects
blood show --docs std.num.parse_u64
blood map --sig 'std.Option.*'
blood map --sig 'std.Result.*'
```

---

## 课后挑战

做完主流程后，继续在 `starter/` 里挑战下面三个升级练习：

1. **把全空白也当成缺省**：只改 `starter/main.blood` 里的 `normalize`，让 `"   "` 和 `""` 统统返回 `.None`。同步更新 `starter/port_tests.blood` 里对应的测试，确认它们都走回默认端口 `8080`，而 `"abc"` 依然报格式错误。顺便想一想：要是偷懒直接在 `parse_port` 后面接 `?? 8080`，哪条测试会挂掉？
2. **细分出第三种错误**：给 `PortError` 增加 `.Zero`，把端口 `0` 单独分出去。改完先跑一次 `blood check`，看看编译器怎么提醒你 `main` 里的 `match` 漏了一个分支；补齐提示语和测试，运行 `blood test` 和 `blood run -- 0` 确认 `0`、`65536`、`abc` 会给出三种互不相同的错误。
3. **一次处理一整批端口**：在 `port_tests.blood` 里写一条新测试，依次调用 `endpoint` 处理 `"3000"`、`"abc"` 和 `"8080"`，把三个结果放进 `Vec<Result<str, PortError>>`。写断言验证第 1 项和第 3 项都成功了、第 2 项是 `.Invalid`——中间的失败绝不能拦住最后一个端口。
