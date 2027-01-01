# 09 · 给同一本书换运费

[目录](../README.md#章节目录) · [上一章](../08-download/) · [完整示例](#完整示例) · [动手练习](#动手练习) · [下一章](../10-option-result/)

网上书店有本书卖 40 元。店里满 100 元包邮，不满 100 元收 6 元运费。

两位顾客各买了两本，第二位结账时用了张包邮券。来看看他们的收据。

```text
普通订单：共 2 本，实付 86 元
包邮订单：共 2 本，实付 80 元
```

第二位顾客省了 6 元运费。可生成收据时，程序两次调用的都是 `receipt(2)`，连个表示「用了券」的参数都没有。

**同样一行代码，怎么打出了两个不同的金额？**

## 先算一笔普通订单

先算算没用券的顾客要付多少钱。这个例子里的书价和运费都是整数，代码里直接用元来算。

```rust
priv fn total(quantity: u64) -> u64 {
    let amount = 40 * quantity
    let fee = if amount >= 100 { 0 } else { 6 }
    amount + fee
}
```

买两本书要 80 元，加上 6 元运费，一共付 86 元。买三本就满 100 元了，只付 120 元书款。

要支持包邮券，给 `total` 加一个 `free_shipping: bool` 参数就能解决。如果书店永远只有这两种情况，我会选这个写法。

下个月，会员可以享受运费减半的优惠，所有顾客还可以加 2 元选加急配送。这两条规则可以叠加。给 `total` 再添两个布尔参数，连「先打折还是先加急」也要由结账函数来决定。

回看 `total` 的最后一行，无论哪两条规则叠加，**实付金额始终等于小计加运费**。能不能保留这个公式，把会变的运费算法单独写出来？

## 谁来算运费？

结账时，`total` 已经算出了 80 元的书款。要算出实付金额，它只差一个数。我们把这项计算交给运费服务 `Shipping`，用 `service` 声明它提供的操作 `fee`。调用方传入书款，服务返回运费。

```rust
pub service Shipping {
    fn fee(subtotal: u64) -> u64
}
```

留意 `fee` 这一行，写到返回类型就结束了。这里的 `service` 类似 Java 的 `interface` 或 Rust 的 `trait`，先约定调用方式，具体怎么算还没定。

两张收据对应两套运费规则，可以各写成一个 `layer`，为同一个 `fee` 提供不同的实现。先把 `total` 里那条满额包邮的规则搬过来。

```rust
pub layer Shipping.Standard: Shipping {
    fn fee(subtotal: u64) -> u64 {
        if subtotal >= 100 { 0 } else { 6 }
    }
}
```

把第一行读成「`Shipping.Standard` 实现了 `Shipping`」。冒号左边是这套实现的名字，右边是它遵守的服务契约。这里的关系类似 Java 的 `class Standard implements Shipping`，也类似 Rust 的 `impl Shipping for Standard`。

用了包邮券，运费就与书款无关了。冒号右边仍然是 `Shipping`，左边换成 `Shipping.Free`，这次让 `fee` 直接返回 0。

```rust
pub layer Shipping.Free: Shipping {
    fn fee(subtotal: u64) -> u64 { 0 }
}
```

### 谁来选这笔订单的运费规则？

处理订单时，调用方已经知道顾客有没有用券，可以在调用 `total` 之前选好运费规则。这样 `total` 只管按选定的规则计算运费。

在返回类型后面加上 `needs { Shipping }`，意思是「调用这个函数时，得有一套可用的运费规则」。

```rust
priv fn total(quantity: u64) -> u64 needs { Shipping } {
    let amount = 40 * quantity
    amount + Shipping.fee(amount)
}
```

为什么大括号里写的是 `Shipping`？因为 `total` 只要求能调用 `fee`，两种配送规则都满足这个要求。

在 Java 里，可以把选好的 `Shipping` 实例传给结账对象的构造器。在 Blood 里，调用方用 `provide` 为一段代码选好实现，再调用 `total(2)`。

下面让两位顾客依次结账。看第一处 `provide` 后面的两对大括号。第一对选定普通配送，第二对圈出这个选择生效的范围。

```rust
test "two orders" {
    provide { Shipping.Standard } {
        assert total(2) == 86
    }
    provide { Shipping.Free } {
        assert total(2) == 80
    }
}
```

第一笔订单里，`total` 调用 `Shipping.fee(80)` 时，执行的是 `Shipping.Standard` 里的 `fee`，收 6 元运费。第二笔订单换成 `Shipping.Free`，同样的调用返回 0。

这就是**依赖注入**。`total` 用 `needs { Shipping }` 声明自己依赖什么，调用方用 `provide` 指定这笔订单用哪一种实现。这里假定调用方已经核实了包邮券，`Shipping.Free` 只负责计算优惠后的运费。

如果两位顾客都买三本，用券还能省下这 6 元吗？

这次两人都付 120 元。即使不用券，买三本也够包邮了。这就是为什么刚才的测试要选两本。

## 刚好买满 100 元，怎么算运费？

如果把 `>= 100` 写成了 `> 100`，刚才两本、三本的例子都会通过。只有小计恰好等于 100 元，才能看出错误。

单独测试普通配送时，在 `provide { Shipping.Standard }` 里断言 `Shipping.fee(100) == 0` 就够了。但如果还想检查 `total` 在门槛上算出的实付金额，单价 40 元的书无论买几本都凑不出 100 元。

把书价也交给调用方提供，就能在测试里让这本书卖 50 元，两本正好 100 元。这里的 `Catalog` 只为这一种书报价，所以 `price()` 无须接收书号。

```rust
pub service Catalog {
    fn price() -> u64
}

pub layer Catalog.Store: Catalog {
    fn price() -> u64 { 40 }
}

// 这份价目表只在测试里用。
priv layer Catalog.Fixture: Catalog {
    fn price() -> u64 { 50 }
}
```

把查价和计算小计放进 `subtotal`，再让 `total` 用这个小计结账。下面这版替换前面写死单价的 `total`。

```rust
priv fn subtotal(quantity: u64) -> u64 needs { Catalog } {
    Catalog.price() * quantity
}

priv fn total(quantity: u64) -> u64 needs { Catalog, Shipping } {
    let amount = subtotal(quantity)
    amount + Shipping.fee(amount)
}
```

为什么 `total` 没有直接调用 `Catalog.price()`，签名里还要写 `Catalog`？

沿着 `total → subtotal → Catalog.price` 看，真正查价的是 `subtotal`。它要用的价目表得由调用方提供，所以 `total` 的 `needs` 里也要带上 `Catalog`。反过来，`subtotal` 只算书款，单独调用它时连运费规则都不用选。

现在可以把「乘法算得对吗」和「满额免邮了吗」分开测。

```rust
test "exactly 100 yuan" {
    provide { Catalog.Fixture } {
        assert subtotal(2) == 100
    }
    provide { Catalog.Fixture, Shipping.Standard } {
        assert total(2) == 100
    }
}
```

第一段只提供价目表就够了。第二段沿用书店真正的普通配送规则，只换了书价。如果有人把 `>=` 改成 `>`，第二笔订单就会算成 106 元，多收了 6 元运费。

## 回到开头的两张收据

收据上要写实付金额，`receipt` 就得调用 `total`。这意味着两个函数的签名里都要写 `needs { Catalog, Shipping }`。以后每多一个调用结账逻辑的函数，都得再抄一遍这两个名字吗？

可以用 `bundle` 给一组服务起个别名，比如把结账需要的服务统称为 `CheckoutNeeds`。书店平时总按原价卖书、用普通配送，这一组常用的实现也可以起个名字，叫 `Store`。

```rust
priv bundle CheckoutNeeds = { Catalog, Shipping }
priv bundle Store = { Catalog.Store, Shipping.Standard }
```

把两个别名分别代回 `needs` 和 `provide`，就能看出它们各自省去了哪些重复的代码。

| 简写 | 展开后 | 含义 |
|---|---|---|
| `needs { CheckoutNeeds }` | `needs { Catalog, Shipping }` | 结账要查书价、算运费 |
| `provide { Store }` | `provide { Catalog.Store, Shipping.Standard }` | 这次用书店原价和普通配送 |

现在两个函数都可以写 `needs { CheckoutNeeds }`。算钱的那两行代码原样保留。

```rust
priv fn total(quantity: u64) -> u64 needs { CheckoutNeeds } {
    let amount = subtotal(quantity)
    amount + Shipping.fee(amount)
}

priv fn receipt(quantity: u64) -> str needs { CheckoutNeeds } {
    "共 $quantity 本，实付 ${total(quantity)} 元"
}
```

再看开头那两笔订单。普通订单直接用 `Store`。包邮订单也用书店原价，但要换掉运费规则，所以我们把两项实现分开写。

```rust
provide { Store } {
    assert receipt(2) == "共 2 本，实付 86 元"
}
provide { Catalog.Store, Shipping.Free } {
    assert receipt(2) == "共 2 本，实付 80 元"
}
```

两次从 `Catalog.Store` 查到的单价都是 40 元。直到 `total` 调用 `Shipping.fee`，两笔订单的计算才出现差别。

```text
receipt(2)
└── total(2)
    ├── subtotal(2)        40 × 2 = 80
    └── Shipping.fee(80)
        ├── Standard       80 + 6 = 86
        └── Free           80 + 0 = 80
```

如果你用过 Spring，可以想象给两个结账对象注入同一份价目表、不同的运费实现。这里选好实现后，整个代码块里的调用都能用它，连中间负责拼收据的函数也不用逐层传递对象。

## 完整示例

最后把断言换成打印。下面是程序入口。两次调用都把 `receipt(2)` 的结果插进字符串，末尾的 `\n` 让下一张收据另起一行。

```rust
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    provide { Store } {
        std.sys.Stdio.write_out("普通订单：${receipt(2)}\n")?
    }
    provide { Catalog.Store, Shipping.Free } {
        std.sys.Stdio.write_out("包邮订单：${receipt(2)}\n")?
    }
}
```

为什么 `main` 的 `needs` 里只剩下 `std.sys.Stdio`？它自己已经选好了书价和运费，只有写终端还需要外部提供服务。写入可能失败，所以签名用 `fails` 列出错误，调用末尾用 `?` 把错误传出去。

<details>
<summary>展开完整的 main.blood，连起来读一遍</summary>

```rust
namespace lesson09

// 1. 两个契约。本例只用整数金额，单位为元。
pub service Catalog {
    fn price() -> u64
}

pub service Shipping {
    fn fee(subtotal: u64) -> u64
}

// 2. 一种定价，两种运费策略。
pub layer Catalog.Store: Catalog {
    fn price() -> u64 { 40 }
}

pub layer Shipping.Standard: Shipping {
    fn fee(subtotal: u64) -> u64 {
        if subtotal >= 100 { 0 } else { 6 }
    }
}

pub layer Shipping.Free: Shipping {
    fn fee(subtotal: u64) -> u64 { 0 }
}

// 3. 一个名字概括依赖，另一个名字选定实现。
priv bundle CheckoutNeeds = { Catalog, Shipping }
priv bundle Store = { Catalog.Store, Shipping.Standard }

priv fn subtotal(quantity: u64) -> u64 needs { Catalog } {
    Catalog.price() * quantity
}

priv fn total(quantity: u64) -> u64 needs { CheckoutNeeds } {
    let amount = subtotal(quantity)
    amount + Shipping.fee(amount)
}

priv fn receipt(quantity: u64) -> str needs { CheckoutNeeds } {
    "共 $quantity 本，实付 ${total(quantity)} 元"
}

// 4. 同一段结算逻辑，在两个作用域内选择不同实现。
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    provide { Store } {
        std.sys.Stdio.write_out("普通订单：${receipt(2)}\n")?
    }
    provide { Catalog.Store, Shipping.Free } {
        std.sys.Stdio.write_out("包邮订单：${receipt(2)}\n")?
    }
}
```

</details>

## 包邮的订单选了加急，还收钱吗？

书店的包邮优惠只免普通运费。买三本书，普通配送一共付 120 元，选加急再付 2 元，一共 122 元。

一种写法是把普通配送的满额判断复制过来，在两个分支里各加 2 元。可是下次书店改了包邮门槛，就得记得改两处。换成会员配送，又得再写一遍。

加急费其实跟包邮门槛无关。**先按原来的规则算出运费，再加 2 元就行。**

前面是 `total` 需要一套运费规则。现在加急配送自己也得先问一句「按原来的规则收多少钱？」所以这次我们把 `needs { Shipping }` 写在 `layer` 上，声明这套实现本身依赖的服务。

```rust
priv layer Shipping.Express: Shipping needs { Shipping } {
    fn fee(subtotal: u64) -> u64 {
        Shipping.fee(subtotal) + 2
    }
}
```

第一行里，冒号和 `needs` 后面都写了 `Shipping`。为什么要写两遍？

- `Shipping.Express: Shipping` 表示它对外实现了运费服务，`total` 可以找它算运费。
- `needs { Shipping }` 表示它还要向下调用已有的运费服务，算出加急前的运费。

那 `fee` 里面再调 `Shipping.fee`，会不会调到自己？要看这两层是怎么组合的。

```rust
provide { Store, Shipping.Express } {
    assert total(2) == 88
    assert total(3) == 122
}
```

展开 `Store`，这行就成了 `provide { Catalog.Store, Shipping.Standard, Shipping.Express }`。Blood 按从左到右的顺序把加急规则包在普通配送外面。

买两本时，`total` 先调用最外面的 `Express`。在 `Express` 内部，`Shipping.fee(80)` 调用的是下一层 `Standard`，得到 6 元。加上 2 元加急费，运费一共 8 元。

| 数量 | 书款（元） | 普通运费（元） | 加急后的运费（元） | 实付（元） |
|---|---:|---:|---:|---:|
| 2 本 | 80 | 6 | 6 + 2 = 8 | 88 |
| 3 本 | 120 | 0 | 0 + 2 = 2 | 122 |

这就是装饰器模式。以后即使基础运费换成会员价，`Express` 仍然只做一次加法。

## 谁可以增加一种运费规则？

假设把结账程序交给另一家门店使用。门店的程序放在另一个包里，店长希望促销期间所有订单都只收 1 元运费。只要能看到 `lesson09.Shipping`，门店就能写出自己的实现。

```rust
namespace plugin

pub layer Promotion: lesson09.Shipping {
    fn fee(_subtotal: u64) -> u64 { 1 }
}
```

如果总部允许各店自定运费，保留这个扩展点就好。如果总部只允许在它提供的几种规则里选，门店还要能选普通配送和包邮，却不能自己写 `Promotion`。把原来的服务声明改成下面这样。

```rust
@sealed
pub service Shipping {
    fn fee(subtotal: u64) -> u64
}
```

`pub` 让门店能看到服务，`@sealed` 把定义新 `layer` 的位置限定在服务自己的包和命名空间里。原有的 `Shipping.Standard` 和 `Shipping.Free` 仍然有效。门店再声明上面的 `Promotion`，编译器就会报告 `privacy_violation`。这也意味着门店不能随手写一个假的运费服务来做测试。决定封闭接口时，测试需要的替代实现也得一起考虑。

Java 的 `sealed interface` 可以用 `permits` 列出允许的实现类。这里判断的是实现写在哪里。Blood 也能用 `@sealed` 限制谁可以为 `trait` 写 `impl`，或谁可以直接构造、更新和拆开一个 `struct`。

## 动手练习

这次要完成开头的收银程序。从 `learn-blood` 仓库根目录进入练习包，接下来的命令都在这个目录里运行。

```sh
cd 09-injection/starter
blood check
blood test --list
blood test --tag step1
```

起点能通过静态检查，能列出 7 条测试。最后一条命令会跑其中的 2 条，两条都会失败。此时书价和普通运费都还返回 0。

只需编辑 [starter/main.blood](starter/main.blood)。服务声明、两个 `bundle` 和函数签名已经写好。[练习测试](starter/checkout_tests.blood)里有一份把书价定为 50 元的价目表，还写好了加急配送规则。

### 先让两套规则各自算对

在 `TODO(Step 1)` 处补好书价和普通配送。每本书定价 40 元。普通订单满 100 元包邮，哪怕只差 1 元，也要收 6 元运费。`Shipping.Free` 已经返回 0，保留即可。

```sh
blood test --tag step1
```

预期 2 条通过。如果只有恰好 100 元的断言失败，检查比较符号。

### 再让同一笔订单用上不同的规则

在 `TODO(Step 2)` 处补全三个函数。可以用下面的问题检查自己有没有把具体规则写进结账逻辑。

- `subtotal` 从哪儿取单价？只给它一份测试价目表，两本书的书款应该是 100 元。
- `total` 把哪个数传给 `Shipping.fee`？同样买两本，普通配送付 86 元，用包邮券付 80 元，普通配送加急付 88 元。
- `receipt` 打印的是小计还是实付？普通订单的完整文本应为 `共 2 本，实付 86 元`。

```sh
blood test --tag step2
```

预期 5 条通过。如果包邮订单也收了 6 元，检查 `total` 是否自己判断了包邮门槛。

### 最后打印两张收据

在 `TODO(Step 3)` 的 `main` 里写两个 `provide` 块。第一笔用 `Store`，第二笔保留书店原价，改用包邮配送。两次都调用 `receipt(2)`。

```sh
blood check
blood run
```

终端应当逐行打印以下内容。

```text
普通订单：共 2 本，实付 86 元
包邮订单：共 2 本，实付 80 元
```

**试着故意漏掉一个服务。** 把第一处 `provide { Store }` 改成 `provide { Catalog.Store }`，再跑 `blood check`。编译器会在调用 `receipt(2)` 的地方报 `service_wiring`，指出缺少 `Shipping`。即使收据函数自己只拼字符串，编译器也能发现它背后的结账过程需要运费。看完把 `Store` 改回来。

如果测试报告 `privacy_violation`，检查三个供测试直接使用的实现是否保留了 `pub layer`。测试和主程序分属两个文件，测试文件不能直接提供另一个文件里的私有实现层。

### 检查整个练习包

```sh
blood test
blood check
blood lint main.blood
blood lint checkout_tests.blood
blood build
```

确认 7 条测试全部通过，静态检查、lint 和构建都成功。想和[参考实现](solution/main.blood)逐行对照，可以运行 `diff -u main.blood ../solution/main.blood`。两个包的测试文件有意采用不同的组织方式，分步标签只在练习包里。

## 课后挑战

### 门店的促销规则能通过检查吗？

在 `09-injection/` 运行 [`./lab.sh`](lab.sh)。脚本把参考程序和门店放进两个临时包，先验证门店可以定义 `Promotion`，再给总部的 `Shipping` 加上 `@sealed`。第二次检查应该只拒绝门店的实现。两个包仍然引用同一份服务声明，练习文件不会改变。

### 会员运费减半，加急费怎么算？

新增 `Shipping.Member`。会员买书不满 100 元收 3 元运费，满 100 元包邮。给书店原价和会员配送的组合起名 `MemberStore`。保留原来的 `total` 和 `Shipping.Express`，在练习测试里验证下面四笔订单。

| 测试中提供的实现 | 买 2 本 | 买 3 本 |
|---|---:|---:|
| `provide { MemberStore }` | 83 元 | 120 元 |
| `provide { MemberStore, Shipping.Express }` | 85 元 | 122 元 |

如果这四个结果都对，回头看看新增的代码。哪一行决定了加急费要加在会员运费上？

### 只想检查收据上的文字，还要准备两套服务吗？

从 `receipt` 中提取一个只管排版的函数，让它直接接收已经算好的金额。

```rust
priv fn format_receipt(quantity: u64, amount: u64) -> str {
    "共 $quantity 本，实付 $amount 元"
}
```

保留 `receipt(quantity)`，把函数体改成 `format_receipt(quantity, total(quantity))`。再写一条不含 `provide` 的测试，验证 `format_receipt(2, 86)` 返回 `"共 2 本，实付 86 元"`。运行 `blood test` 和 `blood run`，确认原来的测试仍然通过，两张收据也和开头一样。

同样是打印收据，`receipt(2)` 还要去查价、算运费，`format_receipt(2, 86)` 已经拿到了全部数据。**一个函数需要哪些服务，取决于你让它做多少事。**

[上一章 · 并发下载两本书](../08-download/) · [目录](../README.md#章节目录) · [下一章 · 给命令行端口设默认值](../10-option-result/)
