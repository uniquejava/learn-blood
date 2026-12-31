# `Bytes`：字节缓冲区与三种取字符串的方式

[精读笔记](README.md) · 出自 [01 · 猜数字](../01-guess/README.md#空行和文件末尾) · 相关笔记：[逐行读懂 `read_guess`](01-read-guess.md)

第 01 章的 `read_guess` 把标准输入逐字节追加到一个 `std.bytes.Bytes` 里，读完一行再 `line.to_str()` 转成字符串。这篇笔记先整理 `Bytes` 的常用 API，再解释 `to_str()` 的「借用 + 复制」，以及另外两种不复制的写法。

完整签名可以在任一包目录下运行 `blood map --sig 'std.bytes.Bytes*'` 查看，配套说明见 `blood guide bytes`。

## 常用 API

`Bytes` 是可增长的 `u8` 缓冲区，可以自动借用为 `[u8]` 切片。参数默认是只读借用，标了 `mut`/`move` 的除外。

**创建**

| API | 说明 |
|---|---|
| `Bytes.new()` | 空缓冲区 |
| `Bytes.with_capacity(n)` | 预先分配容量，长度仍是 0 |
| `Bytes.zeroed(len)` | 长度为 `len`、全部填 0 |
| `Bytes.from_vec(move v: Vec<u8>)` | 从 `Vec` 转换，不复制 |

**查询**

| API | 说明 |
|---|---|
| `.len()` / `.cap()` / `.is_empty()` | 长度、容量、是否为空 |
| `.byte(i) -> u8` | 取单个字节，越界 trap |
| `.view_of() -> [u8]` | 整体只读视图 |
| `.view_range(from, to) -> [u8]` | 区间视图 |

**追加（都要 `mut`）**

| API | 说明 |
|---|---|
| `.push_byte(u8)` / `.push_bytes([u8])` / `.push_str(str)` | 追加原始内容 |
| `.push_u64(x)` / `.push_i64(x)` | 追加**十进制文本**，例如 `42` 变成 `"42"` |
| `.push_u{16,24,32,64}_{le,be}(v)` | 按小端/大端追加**原始二进制**，用于协议编码 |
| `.push_hex(x, width, case)` | 追加十六进制文本 |

**原地修改（都要 `mut`）**

| API | 说明 |
|---|---|
| `.set(i, v)` | 改单个字节 |
| `.put_u32_le(at, v)` 等 | 在指定位置覆盖写入二进制数 |
| `.clear()` | 清空但保留容量，适合循环里反复使用 |
| `.truncate(len)` | 截短 |
| `.resize(len, fill)` | 调整长度，多出的部分用 `fill` 填充 |
| `.consume(n)` | 丢掉开头 `n` 个字节，适合解析流 |
| `.reserve(spare)` | 预留空闲空间 |
| `.slice_mut(from, to) -> [u8]` | 可变切片 |
| `.zeroize()` / `.truncate_zeroize(len)` | 清零敏感数据 |

**转换**

| API | 说明 |
|---|---|
| `.to_str()` | 借用 + 复制，`fails { Malformed }` |
| `.to_str_range(from, to)` | 只转换一段 |
| `.to_str_ascii()` | 只接受 ASCII |
| `.into_str()` | 拿走所有权、不复制，失败抛 `Malformed` |
| `.into_str_lossy()` | 非法 UTF-8 替换成 �，不会失败 |
| `.into_vec()` / `.into_buf()` | 转成 `Vec<u8>` / `buf<u8>`，不复制 |

`into_*` 的签名都是 `move b: Bytes`。写成点调用 `line.into_str()` 时，编译器自动移动 `line`。写成 `std.bytes.Bytes.into_str(move line)` 则要自己标出 `move`。两种写法效果相同。

**I/O 相关**

- `std.sys.Stdio.read_in(mut b)` 一次尽量多读，`read_in_max(mut b, n)` 最多读 `n` 字节，都是追加到 `b`，返回 `0` 表示 EOF。
- `.read_from_fd(...)` 等底层函数需要 `std.os.Libc`，不在 `Host` 里。
- `std.sys.Stdio.write_out(b)?` 可以直接传 `Bytes`，会自动借用为 `[u8]`。

## `.to_str()` 的「借用 + 复制」是什么意思

先看签名：

```rust
pub fn std.bytes.Bytes.to_str(b: Bytes) -> str fails { std.Malformed }
```

这句话说的是两件事：

- **借用**：参数 `b` 前面没有 `mut` 或 `move`，表示函数只临时读一下。调用结束后，调用方的 `line` 还在、还能用。
- **复制**：返回的 `str` 保存了一份独立的字节副本。短字符串（最多 23 字节）可以直接放在 `str` 内部，无需另行分配堆内存。它和 `line` 互不相干，以后清空或改写 `line` 都不会影响它。

所以 `.to_str()` 的意思是：**只读原数据，另外做一份独立的副本。**

## 三种方式对比

参数前面的标记决定了所有权怎么处理：什么都不写是借用，`mut` 是独占可变借用，`move` 是把所有权交出去。

### 1. 借用 + 复制：`.to_str()`

```rust
let text = line.to_str() ?? ""
line.clear()              // ✅ line 还能接着用
```

**适用场景：** 缓冲区还要反复使用，而这段字符串要单独留下来。比如循环读多行，每读一行先存一份，再 `clear()` 掉继续读下一行。

### 2. 仅移动、不复制：`.into_str()`

```rust
let text = line.into_str() ?? ""
// line 已经交出去了，再用会编译报错
```

缓冲区本身直接变成 `str`，没有额外分配和拷贝。如果之后还写 `line.len()`，`blood check` 会拒绝：

```text
[access] rejected use_after_move: use of moved value `line` (moved at expr 9) — `.clone()` `line` before moving it
```

**适用场景：** 缓冲区用完就不要了。[`read_guess`](01-read-guess.md#一个小优化省掉一次复制) 就属于这种情况，是最省资源的写法。

相关的还有：

- `.into_str_lossy()`：遇到非法 UTF-8 替换成 �，不会失败。
- `.into_vec()`：转成 `Vec<u8>`。

### 3. 仅借用、不复制：拿 `[u8]` 视图

```rust
let v: [u8] = line.view_of()          // 整个缓冲区
let w = line.view_range(0, 3)         // 第 0~2 个字节
if std.bytes.is_valid_utf8(v) { ... }
```

视图只是指向原缓冲区的一个窗口，没有任何分配。不过有两个限制：

- 视图**不会让缓冲区一直活着**。视图还要用的时候，原缓冲区不能被修改或移走，编译器会检查。比如在 `v` 最后一次使用之前调用 `line.clear()`，会得到：

  ```text
  [access] rejected live_view: cannot mutate or move `line` while view `v` borrows it (borrowed at expr 7) — finish using `v` first or `.to_vec()` it
  ```

- 如果要把视图长期保存下来，得调用 `.to_vec()`，这又回到了「复制」。

**适用场景：** 临时看一眼或扫描一遍，比如判断最后一个字节是不是 `'\n'`、校验 UTF-8、查找分隔符、按协议逐字节解析。`read_guess` 里的 `line.byte(i)`、`line.len()` 也都是这种只借不拷的读法。

⚠️ 标准库**没有从 `Bytes` 零拷贝得到 `str` 视图的 API**。想要 `str`，只能在 `to_str()`（复制）和 `into_str()`（移动）之间选。在纯字节层面处理时用 `[u8]` 视图。

## 怎么选

| 需求 | 写法 | 是否复制字节 | 原缓冲区之后 |
|---|---|---|---|
| 缓冲区还要用，字符串要单独保留 | `b.to_str()` | 是 | 可继续用 |
| 缓冲区用完就丢 | `b.into_str()` | 否 | 不能再用 |
| 临时查看、不需要 `str` | `b.view_of()` / `b.view_range(a, z)` | 否 | 可用，但视图还在用时不能修改或移走缓冲区 |

经验法则：**先考虑移动，缓冲区还要复用再用 `to_str()`，只是临时看看就用视图。**

借用、移动和视图在[第 11 章 · 给学生改名](../11-ownership/README.md)有系统的讲解。

[精读笔记](README.md) · [回到第 01 章](../01-guess/README.md#空行和文件末尾)
