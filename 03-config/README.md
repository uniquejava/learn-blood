# 03 · 读写 JSON 配置

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../02-grades/) · [源码](main.blood) · [输入文件](config.json) · [下一章](../04-todo/)

写工具或后端服务时，十有八九要跟配置文件打交道。这一章我们用 `@derive(std.Json)` 让编译器自动替结构体生成 JSON 读写代码，顺便体验一下 Blood 里怎么读文件、处理编码和解码错误。

## 从字符串读出端口

`std.json.decode<Config>` 可以把一段 JSON 文本直接转成 `Config` 结构体。只要在定义上面挂一个 `@derive(std.Json)`，编译器就会按字段名和类型帮你把序列化逻辑生成好：

```blood
@derive(std.Json)
priv struct Config { name: str, port: u16 }
```

写测试时甚至不用准备磁盘文件，直接喂一段字符串进去就能试：

```blood
test "read the port" {
    let text = r#"{"name":"Cyper","port":8080}"#
    let config = std.json.decode<Config>(text)?
    assert config.port == 8080
}
```

这里用 `r#"..."#` 这种原生字符串，里面的双引号可以直接写，省去了满屏反斜杠转义。因为 `port` 的类型是 `u16`，它天然只装得下 `0` 到 `65535` 的整数；如果你把 `8080` 改成 `"abc"` 或者超出范围的数，解码这一步就会立刻拦下来。

## 从文件读取配置

```blood
priv fn load(path: str) -> Config needs { std.sys.Fs }
    fails { std.sys.IoError, std.Malformed, std.json.Bad } {
    let text = std.sys.Fs.read_text(path)?
    std.json.decode<Config>(text)?
}
```

`read_text` 先把文件内容读成字符串，再交给 `decode` 解析。你会发现两行末尾都跟着一个 `?`——意思是这一步要是失败，就别往下走了，直接把错原封不动交给调用方。三种典型的出错情况刚好对应签名里 `fails` 列出的三个错误：

| 输入出了什么问题 | 停在哪一步 | 返回的错误 |
|---|---|---|
| 文件路径不存在 | 读文件 | `std.sys.IoError` |
| 文件内容不是合法的 UTF-8 | 读文本 | `std.Malformed` |
| 端口被写成了 `"abc"` | JSON 解码 | `std.json.Bad` |

## 把配置写回另一个文件

读完配置，程序会重新把它编码成 JSON，再写到 `config.out.json` 里：

```blood
let config = load("config.json")?
let json = std.json.encode(config)
std.sys.write_text("config.out.json", json)?
```

可以跑一跑下面几条命令对比看看：

```sh
cat config.json
blood run
cat config.out.json
```

默认配置会打印 `Cyper 将使用端口 18766`。试着把 `config.json` 里的端口改成 `8080` 再跑一次，`config.out.json` 里的端口也会跟着变成 `8080`（空格或缩进排版可能会稍有不同）。

接下来可以再做个小实验：把端口改成 `"abc"` 跑一次。这时程序会在 `load` 那一步直接报错退出，不会去覆盖磁盘上的 `config.out.json`，所以文件里留着的还是上次那份 `8080` 的旧内容。

## Java 对照

```java
record Config(String name, int port) {}
var mapper = new ObjectMapper();
var text = Files.readString(Path.of("config.json"));
var config = mapper.readValue(text, Config.class);
Files.writeString(Path.of("config.out.json"), mapper.writeValueAsString(config));
```

Jackson 是在运行时靠反射读取 `Config.class`，而 Blood 在编译期就把类型参数 `<Config>` 接过去了。代码里的 `?` 负责把失败沿着 `fails` 往外传；而在写测试时，如果专门想测“它确实应该失败”，只要在前面加一个 `try` 把失败接住变成 `Result` 值，就能方便地用 `.is_err()` 做断言。此外，单元测试里还可以提供 `std.sys.MemFs` 作为内存文件系统，整套读写测试完全不用碰真实硬盘。

## 练习

1. **加一个布尔开关**：给 `Config` 加上 `debug: bool` 字段。同步改一下 `config.json` 和测试里手工构造 `Config` 的地方，跑完后确认输出 JSON 里的 `true` 是布尔值而不是带引号的字符串 `"true"`。
2. **测一测端口边界**：写测试分别解码 `65535` 和 `65536`，确认前者通过、后者报错。再试着想想：为什么解码器会放行端口 `0`，而在真实业务里我们往往还要再加一层校验？
