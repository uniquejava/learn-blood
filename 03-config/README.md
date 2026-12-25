# 03 · 读写 JSON 配置

[课程目录](../README.md) · [源码](main.blood) · [输入文件](config.json) · [下一章](../04-todo/)

## 动手改一次配置

```sh
cat config.json
blood run
cat config.out.json
blood test
```

默认输出 `Cyper 将使用端口 18766`。把 `config.json` 中的名字换成自己的，再跑一次。程序从当前目录读取配置，每次成功运行只覆盖 `config.out.json`，保留输入。比较两份文件时看字段和值，空格和换行可能不同。

## 分开理解三种失败

1. `std.sys.Fs.read_text(path)?` 读文件。文件不存在会产生 `std.sys.IoError`，无效 UTF-8 会产生 `std.Malformed`。
2. `@derive(std.Json)` 为 Config 生成 JSON 转换逻辑。`std.json.decode<Config>(text)?` 按字段类型解析。把数字端口换成 `"abc"`，文件能读到，解码却会报 `std.json.Bad`。
3. `std.json.encode(config)` 返回字符串。写入文件是另一步，写入失败也会传播 IO 错误。解析失败时不会执行写入，磁盘上可能还留着上次的输出。

`u16` 限制端口的数值范围为 0 到 65535。业务上是否允许 0 仍要单独判断。运行 `blood show --docs std.json.decode` 查看函数签名。

## Java 对照

```java
record Config(String name, int port) {}
var mapper = new ObjectMapper();
var text = Files.readString(Path.of("config.json"));
var config = mapper.readValue(text, Config.class);
Files.writeString(Path.of("config.out.json"), mapper.writeValueAsString(config));
```

Jackson 在运行时接收 `Config.class`，Blood 在调用处写类型参数 `<Config>`。`?` 表示将本次失败交给调用者。测试里的 `try` 把失败保留为结果值，方便断言 `is_err()`。`std.sys.MemFs` 让往返测试完全在内存中读写。

## 课后练习

1. 增加 `debug: bool`。同时改输入文件和测试里手工创建的 Config，确保输出中 `true` 没有引号。
2. 给端口写边界测试。分别解码 65535 和 65536，前者应成功，后者应失败。再把 0 作为业务校验练习，思考为何解码器能接受它。
