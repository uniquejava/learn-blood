# 22 · 让 C 和 Blood 一起结账

[目录](../README.md#章节目录) · [上一章](../21-verify/) · [动手练习](#动手练习) · [跨章练习](../ROADMAP.md)

书店准备把结账逻辑迁到 Blood。门店里还有一批用 C 写的收银台，换掉它们要花不少时间。负责配送的承运商也提供了一个 C 函数，运费调整时由他们更新。我们能只换掉中间算总价的那一段吗？

先让店员试三次。清空购物车，放入一本 99 元的书，再添一张 1 元的书签。收银台依次显示：

```text
书款 0 元，实付 0 元
书款 99 元，实付 105 元
书款 100 元，实付 100 元
```

加一张书签，反而少付了 5 元。这里沿用[第 09 章](../09-injection/)的普通配送规则，金额按整元算，满 100 元免邮，差 1 元也要付 6 元运费。为了让收银台只传一个数，约定所有商品单价都大于零，书款为零就表示购物车为空。

## 承运商只知道书款

承运商给的函数只有一行计算。

```c
#include <stdint.h>

uint64_t shipping_fee(uint64_t subtotal) {
    return subtotal >= 100 ? 0 : 6;
}
```

把 0 传进去，答案是 6。站在承运商的角度，既然来询价，就有一件东西要寄。只有收银台知道，店员清空了购物车，根本不需要寄件。我们得在询价之前作出这个判断。

先从 Blood 调用这个 C 函数。连接两种语言的接口叫 FFI（Foreign Function Interface）。在 Java 里见过 `native` 方法的读者会认出下面的写法，只有签名，函数体在别处。

```rust
pub extern service Shipping {
    fn fee(subtotal: u64) -> u64 = "shipping_fee"
}
```

等号左边的名字给 Blood 用，写成 `Shipping.fee(99)`。右边是链接器要在编译产物里找的符号名 `shipping_fee`。C 的 `uint64_t` 和 Blood 的 `u64` 都是 64 位无符号整数，参数按值传递，返回值也一样。要是把 C 的返回类型抄错了，链接器仍有可能找到同名符号。**名字对得上，只解决了去哪里找函数的问题。** 两边还得按相同的约定传参和取回结果，这些二进制层面的约定叫 ABI。

能写出签名，编译器就能检查调用时传入的类型。要真正运行，还得告诉构建工具哪些外部符号可以使用，哪份代码提供了它们。把下面这项放进包的 `Package { ... }` 里。

```rust
ffi: Ffi {
    symbols: ["shipping_fee"]
    links: [Link { c_sources: ["shipping.c"] }]
}
```

`symbols` 列出允许使用的名字。`links` 让构建工具把包目录里的 `shipping.c` 一起编译、链接。这里每个平台用同一份 C 文件，所以省略了 `target`。如果承运商专门给了 Mac 版实现，可以给那条 `Link` 加上 `target: "macos"`。多条规则同时匹配时会按书写顺序合并，别把定义同一个函数的通用版和 Mac 版一起编进去。

## 先让 Blood 算对总价

在 `namespace lesson22` 中，紧接着 `Shipping` 的声明写 `total`。当书款为零时直接返回，余下的订单才去询价。

```rust
pub fn total(subtotal: u64) -> u64 needs { Shipping } {
    if subtotal == 0 { return 0 }
    subtotal + Shipping.fee(subtotal)
}
```

第 09 章用 `provide { Shipping.Standard }` 选定一个用 Blood 写的实现。这里的 `extern service` 已经指明 C 符号，在入口直接提供 `Shipping` 就可以了。

```rust
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    provide { Shipping } {
        for amount in [0u64, 99u64, 100u64] {
            std.sys.Stdio.write_out("书款 $amount 元，实付 ${total(amount)} 元\n")?
        }
    }
}
```

算 99 元这一单时，Blood 把 99 交给 C，拿回 6，再把 105 交给打印收据的代码。算 100 元时，收银台少收的 5 元正好是省下的 6 元运费减去 1 元书签钱。

现在从 Blood 运行，三张收据都对了。门店的收银台却还用不了这段代码。它已经有自己的 `main`，要的是一个能传入书款、取回总价的函数。

## 把入口交还给收银台

在刚才的 `total` 上加一行，函数体原样保留。

```rust
@export("checkout_total")
pub fn total(subtotal: u64) -> u64 needs { Shipping } {
    if subtotal == 0 { return 0 }
    subtotal + Shipping.fee(subtotal)
}
```

`pub` 决定 Blood 代码能否看到这个函数。`@export` 再给 C 一个能链接的名字。把包里的符号列表改为 `symbols: ["shipping_fee", "checkout_total"]`。前一个符号由 C 提供，后一个由 Blood 提供。

构建库时可以同时生成 C 头文件。里面有这样一行：

```c
extern uint64_t checkout_total(uint64_t subtotal);
```

为什么这里只有一个参数？`needs { Shipping }` 指向直接绑定 C 符号的外部服务，库在链接时就能找到它。C 调用方无须传入一个服务对象。普通的 Blood `layer` 不能这样留给 C 来选，带 `fails` 的函数也不能直接这样导出。遇到可能缺货的下单操作，就得先约定怎样用 C 能读懂的状态码表示结果。

现在可以沿着一笔订单走完来回两趟：

```text
C 收银台                Blood 结账函数              C 运费函数
   │ checkout_total(99)      │                         │
   ├────────────────────────→│  shipping_fee(99)       │
   │                         ├────────────────────────→│
   │                         │←────────────────────── 6┤
   │←────────────── 99 + 6 ──┤                         │
```

## 收到 0 就能打印零元收据吗？

清空购物车时，0 是正确答案。但普通原生库的导出函数如果在运行时触发陷阱，例如断言失败，这个整数返回值也会是 0。收银台必须在**同一线程上，紧接着这次调用**读取 `blood_last_trap_code()`。错误码为零时，才能拿刚才的金额结账。

下面是收银台循环里处理一笔书款的代码。`subtotal` 是本轮书款，`checkout.h` 由 Blood 生成，`<inttypes.h>` 提供打印固定宽度整数的格式宏。

```c
uint64_t total = checkout_total(subtotal);
int32_t trap = blood_last_trap_code();
if (trap != 0) {
    fprintf(stderr, "结账失败，错误码 %" PRId32 "\n", trap);
    return 1;
}
printf("书款 %" PRIu64 " 元，实付 %" PRIu64 " 元\n", subtotal, total);
```

这里的错误码只回答导出调用有没有触发陷阱。假如把免邮条件错写成大于 100，函数仍能正常返回 106，错误码也会是零。要抓住这种错误，得拿刚好 100 元的订单核对实付金额。

## 动手练习

从仓库根目录进入[练习包](starter/)。保留承运商的 [shipping.c](starter/shipping.c) 和门店的 [checkout.c](checkout.c)，只修改 [package.blood](starter/package.blood) 和 [main.blood](starter/main.blood)。下面的收银台脚本面向 macOS 和 Linux，需要 Clang。

```sh
cd 22-ffi/starter
blood check
blood test --list
blood test --engine native --tag step1
```

起点能通过静态检查，列出 3 条测试。最后一条命令要生成可执行文件，链接时找不到 `shipping_fee`。在 macOS 上会看到 `Undefined symbols` 和 `_shipping_fee`。开头的下划线是这个平台显示符号的方式，保留声明中的原名。

1. **接上承运商。** 在 `Ffi` 里补上 `links`，重新跑第一组。应有 1 条通过。再运行 `blood test --engine native --tag step2`，两条里只有空购物车通过。现在的占位实现照原样退回了书款。
2. **算出实付金额。** 修改 `total`，使 `blood test` 的 3 条都通过。运行 `blood run` 核对章首三行。此时运行 `../run.sh starter`，仍会看到 `no @export functions found`。Blood 的测试只调用了本包里的函数。
3. **交给门店。** 为 `total` 加上导出名，补全 `symbols`，再运行下面的命令。脚本用静态库和动态库分别编译同一个 C 收银台，逐行核对两份输出和 Blood 程序的输出。

```sh
blood check
blood test
blood lint main.blood
../run.sh starter
diff -u main.blood ../solution/main.blood
```

参考包由工作区指定工具链。比较清单时只看两个包的 `ffi` 部分。想先看完整结果，可以在当前目录执行 `../run.sh solution`。

### 收银台拿到哪些文件？

仍在练习包里，下面的命令把静态库和头文件放进一个新目录。要看生成的声明，直接打开其中的 `checkout.h`。

```sh
out=$(mktemp -d)
blood build lesson22 --emit staticlib --emit-header "$out/checkout.h" -o "$out/libcheckout.a"
clang -I"$out" ../checkout.c "$out/libcheckout.a" -lm -lpthread -ldl -o "$out/register"
"$out/register"
```

`-I` 让 Clang 找到头文件，静态库提供要链接进收银台的实现。交付这个可执行文件后，单独换一份 `.a` 不会改变它的行为，需要重新链接。改用 `--emit cdylib`，收银台启动时还要能找到相应的动态库。脚本把它和收银台放在同一目录，用 macOS 的 `@loader_path` 或 Linux 的 `$ORIGIN` 指向这个目录。两种构建的完整命令在 [run.sh](run.sh) 里。

在自己的练习副本里，临时把 `assert subtotal != 0` 加到 `total` 的第一行，放在提前返回之前。重新执行上面的静态库构建、链接和运行命令。第一笔交易就会报告「结账失败」，进程退出码为 1。删掉断言后再构建，确认空购物车又能正常显示 0 元。这里直接跑 C，避免先被 Blood 入口里的同一条断言打断。

### 换成手机上的收银台

Flutter 项目也能通过 Dart 的 `dart:ffi` 调用同一个导出函数。先在装有 Dart 的电脑上验证调用约定，暂时不用做界面。运行 `VERIFY_DART=1 ../run.sh starter`，脚本让 [Dart 收银台](checkout.dart) 加载本轮给 C 用的动态库，再核对同样三张收据。

`lib` 是 `DynamicLibrary.open` 打开这份库后返回的句柄。用它按导出名查找函数。

```dart
final total = lib.lookupFunction<Uint64 Function(Uint64), int Function(int)>(
  'checkout_total',
);
```

第一个类型照着头文件写，第二个类型给 Dart 调用方用。这里只传小额、非负的整元书款。要搬到手机上，还得为设备的目标架构构建库、随应用打包，并让进程能找到导出符号。桌面测试验证了这三笔金额的调用约定，手机上的装载还要[在设备上单独验证](../ROADMAP.md#把收银台搬到手机上)。

[上一章 · 属性测试与模型检查](../21-verify/) · [目录](../README.md#章节目录) · [跨章练习](../ROADMAP.md)
