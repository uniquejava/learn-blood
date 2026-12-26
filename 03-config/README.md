# 03 · 读写 JSON 配置

[目录](../README.md#章节目录) · [上一章](../02-grades/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../04-todo/)

写工具或后端服务时，十有八九要跟配置文件打交道。这一章我们用 `@derive(std.Json)` 让编译器自动替结构体生成 JSON 读写代码，顺便上手 Blood 的文件读写能力 `std.sys.Fs`、多错误签名 `fails` 以及内存文件系统替身 `MemFs`。

## 先看成品效果

程序启动后会读取同目录下的 [config.json](solution/config.json)（默认内容为 `{"name":"Cyper","port":18766}`），把它重新编码并写入 `config.out.json`，同时在终端打印：

```text
Cyper 将使用端口 18766
```

想提前看成品运行效果，可以先切到 `solution/` 跑一遍：

```sh
cd 03-config/solution
blood run
cat config.out.json
```

试完记得回到 `03-config/`，进入 `starter/` 亲手把读取和落盘逻辑写出来。

---

## 准备工作：进入 `starter/` 确认起点

打开 [starter/](starter/) 目录，里面有三个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson03`、入口 `lesson03.main` 和工具链版本 `0.0.23`。
- [starter/config.json](starter/config.json)：示例输入配置文件 `{"name":"Cyper","port":18766}`。
- [starter/main.blood](starter/main.blood)：源码骨架，**已经提前保留了结构体定义**：
  ```rust
  @derive(std.Json)
  priv struct Config { name: str, port: u16 }
  ```
  下面还留好了 `load` 和 `main` 的 `TODO(Step N)` 占位与两条测试。

先进入 `starter/` 确认环境是通的：

```sh
cd 03-config/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 2 条测试：

- `@tag("step1")`：`configuration survives a JSON round trip`、`wrong field type is rejected`
- `@tag("step2")`：`main reads config.json and writes config.out.json`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关**！卡壳时随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `load`——读文件并按 `Config` 类型解码 JSON

在动笔前，先看一眼骨架顶部帮我们准备好的结构体定义：

```rust
@derive(std.Json)
priv struct Config { name: str, port: u16 }
```

- `@derive(std.Json)` 是 Blood 的派生属性：编译器会在编译期按 `Config` 的字段名和类型，自动生成 JSON 编码（`std.json.encode`）和解码（`std.json.decode<Config>`）逻辑，不需要手写映射代码。
- `port` 的类型是 16 位无符号整数 `u16`，它天然只装得下 `0` 到 `65535` 之间的整数；遇到 `"abc"` 或 `65536` 时，解码器会在这一关直接拦截报错。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `load` 函数。

### 写什么

把 `load` 补全为：

```rust
priv fn load(path: str) -> Config needs { std.sys.Fs }
    fails { std.sys.IoError, std.Malformed, std.json.Bad } {
    let text = std.sys.Fs.read_text(path)?
    std.json.decode<Config>(text)?
}
```

### 为什么这样写

1. **用 `needs { std.sys.Fs }` 声明文件系统能力**：我们在[第 01 章](../01-guess/)见过 `needs`（函数在签名里显式声明自己依赖的外部能力）。`load` 要从路径读取文件，所以必须声明 `std.sys.Fs`。
2. **用 `fails` 把三条可能出错的路径全写清楚**：两行代码末尾都带着 `?`（错误传播运算符，遇到错误就立刻停止并把错误交还给调用方），三种常见事故刚好对应签名里列出的三个错误类型：

| 输入出了什么问题 | 停在哪一步 | 返回的错误 |
|---|---|---|
| 文件路径不存在或无权限 | 读文件 `read_text` | `std.sys.IoError` |
| 文件内容不是合法的 UTF-8 | 读文本 `read_text` | `std.Malformed` |
| 缺少字段或端口写成 `"abc"` | JSON 解码 `decode` | `std.json.Bad` |

3. **测试里的 `provide { std.sys.MemFs }` 和 `try`**：看看 `step1` 的两条测试——第一条用 `provide { std.sys.MemFs } { ... }` 把 `std.sys.Fs` 临时替换成了纯内存文件系统替身（关于 `provide` 依赖注入机制会在[第 09 章](../09-injection/)专门展开，在测试里用它就不会把测试文件写到真实硬盘上）；第二条测试用 `try std.json.decode<Config>(text)` 把失败接住变成 `Result` 值，再用 `.is_err()` 断言它确实拒绝了字符串端口 `"abc"`。这里还用到了原生字符串字面量 `r#"..."#`，里面的双引号不用加反斜杠转义。

### 怎么验证

运行第 1 步测试：

```sh
blood test --tag step1
```

预期 2 条测试全部通过（`passed=2 failed=0`）。

> **常见小坑**
> - 注意 `std.json.decode<Config>(text)?` 需要带上泛型参数 `<Config>`，告诉解码器要把 JSON 解析成哪种结构体。
> - 如果忘记在 `std.sys.Fs.read_text(path)` 后面加 `?`，`text` 的类型就会是带错误的结果而不是 `str`，导致下一行传给 `decode` 时报类型不匹配。

---

## Step 2：实现 `main`——读取 `config.json` 并写出 `config.out.json`

### 改哪里

继续编辑 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `main` 函数。

### 写什么

把 `main` 补全如下：

```rust
pub fn main() needs { std.sys.Fs, std.sys.Stdio }
    fails { std.sys.IoError, std.Malformed, std.json.Bad } {
    let config = load("config.json")?
    let json = std.json.encode(config)
    std.sys.write_text("config.out.json", json)?
    std.sys.Stdio.write_out("${config.name} 将使用端口 ${config.port}\n")?
}
```

### 为什么这样写

1. **能力会沿着调用链向上传递**：`main` 自己要写输出文件（`Fs`）和打印终端（`Stdio`），同时调用了同样需要 `Fs` 且可能抛出三类错误的 `load`，因此 `main` 的签名把 `needs { std.sys.Fs, std.sys.Stdio }` 和三个 `fails` 错误一并接住。
2. **先解码再写文件，失败绝不污染磁盘**：`load("config.json")?` 放在第一行。只要读取或 JSON 解码失败，`?` 就会让 `main` 直接报错退出，压根走不到 `std.sys.write_text("config.out.json", json)?`，因此磁盘上原有的 `config.out.json` 不会被坏数据覆盖。
3. **端到端测试同样可以跑在 `MemFs` 上**：`step2` 测试直接用 `provide { std.sys.MemFs, std.sys.Stdio.Capture } { main()? }` 在内存中模拟出 `config.json` 并检查生成的 `config.out.json`，完全不碰你的工作目录。

### 怎么验证

先跑第 2 步的自动化测试：

```sh
blood test --tag step2
```

接着到真实终端里跑一遍并做一次“好配置 → 坏配置”的对比实验：

```sh
cat config.json
blood check && blood run
cat config.out.json
```

默认配置会打印 `Cyper 将使用端口 18766`，`config.out.json` 内容为 `{"name":"Cyper","port":18766}`。

现在做两个终端实验（注意先确认 `config.json` 的内容）：
1. 把 `starter/config.json` 里的 `18766` 改成 `8080`，再执行 `blood run` 和 `cat config.out.json`，你会看到输出变成 `Cyper 将使用端口 8080`，且 `config.out.json` 里的端口也跟着更新成 `8080`。
2. 再把 `starter/config.json` 里的 `8080` 改成 `"abc"`（带双引号的字符串），运行 `blood run`：程序会在 `load` 这一步直接报错退出；此时再 `cat config.out.json`，你会发现文件里保留着的依然是上一次成功的 `8080`，没有被坏配置覆盖！

> 做完实验后，记得把 `starter/config.json` 改回最初的 `{"name":"Cyper","port":18766}`，免得影响后续练习。

---

## 最终验收

在 `03-config/starter` 目录下执行全套检查：

```sh
blood test
blood check
blood lint main.blood
blood build
```

全部通过后，把自己的代码和参考答案比对一下：

```sh
diff -u main.blood ../solution/main.blood
```

---

## Java / Rust 对照

把“从磁盘读 JSON 配置、改写输出并打印”放在三种语言里对比看看：

```java
// Java (Jackson)
record Config(String name, int port) {}
var mapper = new ObjectMapper();
var text = Files.readString(Path.of("config.json"));
var config = mapper.readValue(text, Config.class);
Files.writeString(Path.of("config.out.json"), mapper.writeValueAsString(config));
```

```rust
// Rust (serde_json)
#[derive(Serialize, Deserialize)]
struct Config { name: String, port: u16 }
let text = std::fs::read_to_string("config.json")?;
let config: Config = serde_json::from_str(&text)?;
std::fs::write("config.out.json", serde_json::to_string(&config)?)?;
```

- **编解码机制**：Java 的 Jackson 通常在运行时靠反射检查 `Config.class`；Blood 的 `@derive(std.Json)` 和 Rust 的 `#[derive(Serialize, Deserialize)]` 一样在编译期生成代码，且 Blood 直接把类型参数写在 `std.json.decode<Config>(text)` 上。
- **内置内存文件系统**：在 Java 或 Rust 里想不碰真实硬盘测试 `load("config.json")`，往往要把文件路径参数改成 `Reader` / `Read` 接口；而在 Blood 里直接套一层 `provide { std.sys.MemFs }`，连 `load` 的签名都不用改就能跑全套磁盘读写测试。

---

## 课后挑战

试着在 `starter/` 上继续完成下面两个扩展练习：

1. **加一个布尔开关**：给 `Config` 结构体加上 `debug: bool` 字段。同步修改 `starter/config.json`（比如加上 `,"debug":true`）以及测试里手工构造 `Config` 的地方。
   - **自测**：运行 `blood test` 和 `blood run`，确认 `config.out.json` 里的 `"debug":true` 是 JSON 布尔值，而不是带引号的字符串 `"true"`。
2. **测一测端口边界**：在 `starter/main.blood` 末尾补两条测试，分别解码端口 `65535` 和 `65536`。
   - **自测**：运行 `blood test`，确认 `65535` 能成功解码成 `u16`，而 `65536` 会被 `(try std.json.decode<Config>(...)).is_err()` 拦截。顺便想一想：为什么 JSON 解码器会放行端口 `0`，而在真实服务器程序里往往还需要额外写一条业务校验？
