# 09 · 给同一本书换运费

[目录](../README.md#章节目录) · [上一章](../08-download/) · [练习起点](starter/) · [参考答案](solution/) · [下一章](../10-option-result/)

哪怕你不靠任何第三方容器框架，Blood 本身的 `service`、`layer`、`needs` 和 `provide` 就能把依赖注入做得干脆利落（前面几章的测试里我们已经用过 `provide` 替换内存文件系统或测试桩，不过这一章会从零讲起，单独读也完全能看懂）。这一章我们用“给同一本书切换普通运费、包邮和加急费”的结账例子，亲手搭建一套可替换、可组合、在编译期就能查出漏配的依赖装配系统。

## 先看成品效果

假设一本书定价 4000 分（全章金额统一以分为单位），普通配送在未满 10000 分时收 600 分运费，满 10000 分自动免运费；包邮配送则一律免运费。运行成品程序会用同一套 `receipt(2)` 结算逻辑，依次输出两笔买 2 本书的订单：

```text
普通订单：共 2 本，实付 8600 分
包邮订单：共 2 本，实付 8000 分
```

要是把 `main.blood` 里的两处 `receipt(2)` 都改成 `receipt(3)` 再跑一遍，两行就都会变成 `12000 分`——因为买 3 本小计 12000 分，已经踩过普通配送满 10000 分自动包邮的门槛。为了把注意力集中在依赖装配上，这一章只算一种书、数量也取较小的正整数，暂不操心库存和金额溢出。

想提前试玩成品？可以先在 `solution/` 里跑一遍：

```sh
cd 09-injection/solution
blood run
```

看完效果记得回到 `09-injection/`，我们从 `starter/` 起步，一步步亲手实现它。

---

## 准备工作：认识目录结构并确认起点

打开 [starter/](starter/) 目录，里面已经放好了三个文件：

- [starter/package.blood](starter/package.blood)：包清单，声明包名 `lesson09`、入口 `lesson09.main` 和工具链版本 `0.0.23`。
- [starter/main.blood](starter/main.blood)：源码骨架，**已经提前保留好了两个服务契约 `Catalog`、`Shipping` 以及两个依赖别名 `CheckoutNeeds`、`Store`**，下面留出了 `TODO(Step 1)`、`TODO(Step 2)` 和 `TODO(Step 3)` 待你补全。
- [starter/checkout_tests.blood](starter/checkout_tests.blood)：独立测试文件，里面不仅有按步骤打好 `@tag` 的 7 条单元测试，还提前放好了测试专用价格目录 `Catalog.Fixture`（单价 5000 分）以及加急运费装饰层 `Shipping.Express`。

> **速览前置概念**：在[第 04 章](../04-todo/)我们学过，只要同目录下的多个 `.blood` 文件顶部都声明相同的 `namespace lesson09`，它们就会共享彼此的 `pub` 和同包可见定义，不用额外写 `import`。

先进入 `starter/`，确认初始环境是通的：

```sh
cd 09-injection/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 7 条测试：

- `@tag("step1")`：`standard shipping changes at the exact threshold`、`store price and free shipping layers`
- `@tag("step2")`：`subtotal only needs a catalog`、`swap only the catalog to hit the threshold`、`one checkout function supports both shipping policies`、`express wraps the existing shipping rule`、`receipt formats quantity and total`

> **动手前先跑一次 `blood test --tag step1` 看到红灯是正常的，写完代码再跑变绿才算过关。**

如果中途卡壳，随时可以对照 [solution/main.blood](solution/main.blood)。

---

## Step 1：实现 `Catalog.Store`、`Shipping.Standard` 和 `Shipping.Free`

先看一眼 [starter/main.blood](starter/main.blood) 顶部已经为你准备好的两个服务契约：

```rust
pub service Catalog {
    fn price() -> u64
}

pub service Shipping {
    fn fee(subtotal: u64) -> u64
}
```

`Catalog.price` 负责给出书的单价，`Shipping.fee` 接收小计金额并返回运费。至于最后到底按哪套规则算，全交给调用方去选实现。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的位置，准备实现三个 `layer`。

### 写什么

补全 `Catalog.Store`、`Shipping.Standard` 和 `Shipping.Free` 三个实现层：

```rust
// 2. 一种定价，两种运费策略。
pub layer Catalog.Store: Catalog {
    fn price() -> u64 { 4000 }
}

pub layer Shipping.Standard: Shipping {
    fn fee(subtotal: u64) -> u64 {
        if subtotal >= 10000 { 0 } else { 600 }
    }
}

pub layer Shipping.Free: Shipping {
    fn fee(subtotal: u64) -> u64 { 0 }
}
```

### 为什么这样写

1. **用 `layer` 兑现 `service` 契约**：冒号左边是这一层的名字，右边是它要实现的服务。`Shipping.Standard` 和 `Shipping.Free` 遵守同一份 `Shipping` 契约——前者看小计是否满 `10000` 分，后者不管买多少一律包邮。像 `Shipping.Standard` 这种带点号的名字，遵循的是 `服务名.实现名` 的命名习惯。
2. **为什么必须写 `pub layer`**：凡是要跨文件给 `checkout_tests.blood` 测试用的实现层，必须声明成 `pub`。在 Blood 0.0.23 里，如果把 `Shipping.Standard` 改成 `priv layer`，测试文件直接 `provide` 它时编译器会报 `privacy_violation`。
3. **测试文件里的 `Catalog.Fixture` 与装饰层 `Shipping.Express`**：顺手打开 [starter/checkout_tests.blood](starter/checkout_tests.blood) 看一看，里面已经写好了一个 `priv layer Catalog.Fixture: Catalog { fn price() -> u64 { 5000 } }`（买两本正好凑够 `10000` 分包邮线，不用去改线上商店 `4000` 分的定价），还有下面这个有意思的“套娃”装饰层：
   ```rust
   priv layer Shipping.Express: Shipping needs { Shipping } {
       fn fee(subtotal: u64) -> u64 { Shipping.fee(subtotal) + 200 }
   }
   ```
   留意 `Shipping.Express` 自己既实现了 `Shipping`，签名里又写着 `needs { Shipping }`！当测试里写成 `provide { Store, Shipping.Express }` 时，外层的 `Express` 里面调用 `Shipping.fee` 并不会死循环调自己，而是自动委托给下层的 `Standard`——就像 Java 里的装饰器模式（Decorator）包了一层 `Shipping delegate`：

   | 购买数量 | 书本小计 | 基础运费（Standard） | 加急费（Express） | 实付总额 |
   |---|---:|---:|---:|---:|
   | 2 | 8000 | 600 | 200 | 8800 |
   | 3 | 12000 | 0 | 200 | 12200 |

### 怎么验证

在 `09-injection/starter` 目录下运行第 1 步的测试：

```sh
blood test --tag step1
```

预期 2 条测试全部通过（`"standard shipping changes at the exact threshold"` 验证 `9999` 分收 `600`、恰好 `10000` 分免运费；`"store price and free shipping layers"` 验证 `Catalog.Store` 返回 `4000` 以及 `Shipping.Free` 始终返回 `0`）。

> **常见小坑**
> - 如果把 `if subtotal >= 10000` 错写成 `if subtotal > 10000`，临界值 `10000` 这一条断言立刻会失败。
> - 如果把三个 `layer` 漏写了 `pub`，跑测试时会因为 `checkout_tests.blood` 访问不到而报 `privacy_violation`。

---

## Step 2：实现 `subtotal`、`total` 和 `receipt`——用 `needs` 与 `bundle` 声明依赖

先看看 [starter/main.blood](starter/main.blood) 里已经预先保留好的两个 `bundle` 别名：

```rust
priv bundle CheckoutNeeds = { Catalog, Shipping }
priv bundle Store = { Catalog.Store, Shipping.Standard }
```

| 写在什么地方 | 展开之后相当于 | 回答的问题 |
|---|---|---|
| `needs { CheckoutNeeds }` | `needs { Catalog, Shipping }` | 调这个函数需要准备哪些服务？ |
| `provide { Store }` | `provide { Catalog.Store, Shipping.Standard }` | 这次打算选用哪一组具体实现？ |

语法上两边都是 `bundle`，只是按“需求”和“实现组合”分开起名。`bundle` 只是个干净的别名，背后不会暗中启动容器或扫描注解。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `subtotal`、`total` 和 `receipt` 函数。

### 写什么

把三个函数补全如下：

```rust
priv fn subtotal(quantity: u64) -> u64 needs { Catalog } {
    Catalog.price() * quantity
}

priv fn total(quantity: u64) -> u64 needs { CheckoutNeeds } {
    let amount = subtotal(quantity)
    amount + Shipping.fee(amount)
}

priv fn receipt(quantity: u64) -> str needs { CheckoutNeeds } {
    "共 $quantity 本，实付 ${total(quantity)} 分"
}
```

### 为什么这样写

1. **按需声明最小依赖**：整条调用链的依赖关系可以画成这样：
   ```text
   receipt(2)                依赖 CheckoutNeeds (Catalog, Shipping)
   └── total(2)              依赖 CheckoutNeeds (Catalog, Shipping)
       ├── subtotal(2)       只依赖 Catalog
       │   └── Catalog.price()
       └── Shipping.fee(8000)
   ```
   `subtotal` 只查书价，所以只写 `needs { Catalog }`——否则别人写单元测试只想测书价小计，却被迫还得塞一个 `Shipping` 进去。判断要不要打包成一个 `bundle`，最简单的标准就是问自己：“这些函数真的每次都必须同时用到这一整套依赖吗？”
2. **间接调用也要把下游依赖写进签名**：`receipt` 表面上只是拼字符串（字符串插值语法 `"$quantity"`、`"${...}"` 我们在[第 01 章](../01-guess/)已经用过），但插值里调了 `total`，也就必须把 `CheckoutNeeds` 声明在自己的 `needs` 里。
3. **纯函数与带依赖函数的取舍**：如果一个函数本来只是想格式化收据，也可以把算钱的部分提出来交给调用方，写出一个完全不带 `needs` 的纯函数：
   ```rust
   priv fn format_receipt(quantity: u64, amount: u64) -> str {
       "共 $quantity 本，实付 $amount 分"
   }
   ```
   测试纯函数时连假的价格目录都不用准备，直接传两个数字就能测。

### 怎么验证

运行第 2 步的 5 条专属测试：

```sh
blood test --tag step2
```

预期 5 条测试全部通过，覆盖了：

- `"subtotal only needs a catalog"`（只注入 `Catalog.Fixture`，验证最小依赖）
- `"swap only the catalog to hit the threshold"`（只把价格目录换成 `Catalog.Fixture`，买 2 本恰好 10000 分触发 `Shipping.Standard` 免运费）
- `"one checkout function supports both shipping policies"`（同一个 `total(2)` 在 `Store` 下为 `8600`，换 `Shipping.Free` 后为 `8000`）
- `"express wraps the existing shipping rule"`（`provide { Store, Shipping.Express }` 下 2 本为 `8800`、3 本为 `12200`）
- `"receipt formats quantity and total"`（验证格式化输出字符串）

> **常见小坑**：如果你漏写了 `receipt` 上的 `needs { CheckoutNeeds }`，编译器会报 `service_wiring` 诊断，并精准指向 `receipt` 里调用 `total(quantity)` 的那一行。

---

## Step 3：实现 `main`——用 `provide` 在不同作用域装配实现

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 3)` 注释的 `main` 函数。

### 写什么

把 `main` 补全为：

```rust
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

### 为什么这样写

1. **两对大括号的含义**：每个 `provide` 后面都跟着两对大括号——第一对用来挑实现（例如 `{ Store }` 或 `{ Catalog.Store, Shipping.Free }`），第二对圈出这组实现生效的词法作用域。出了这个代码块，选择就自动失效，所以两行写法一模一样的 `receipt(2)` 算出来的账却完全不同。
2. **为什么 `main` 签名里只剩下 `needs { std.sys.Stdio }`**：因为 `Catalog` 和 `Shipping` 已经在 `main` 内部通过 `provide` 自己装配完毕，不必再往外要；只有打印输出还需要宿主环境提供的 `std.sys.Stdio`。至于 `fails { std.sys.IoError }`（结合[第 01 章](../01-guess/)学过的 `?` 传播），`needs` 管“执行条件”，`fails` 管“可能出的错”，各管各的，互不干扰。
3. **编译期捕获漏配**：如果把第一处 `provide { Store }` 错改成只提供 `{ Catalog.Store }`，编译器不会等到运行时才报空指针或找不到 Bean，而是在 `blood check` 时就会在调用 `receipt(2)` 的那一行直接给出 `service_wiring` 报错！你可以故意改错试一次，看完报错再改回来。

### 怎么验证

先做静态检查，再直接运行程序：

```sh
blood check
blood run
```

预期终端打印：

```text
普通订单：共 2 本，实付 8600 分
包邮订单：共 2 本，实付 8000 分
```

---

## 最终验收

在 `09-injection/starter` 目录下跑完所有门禁检查：

```sh
blood test
blood check
blood lint main.blood
blood lint checkout_tests.blood
blood build
```

确认 7 条测试全部通过、所有 `.blood` 文件静态检查和构建都绿灯后，回到 `09-injection/` 用 `diff` 比对你的实现和参考答案：

```sh
cd ..
diff -ru starter solution
```

（只有 `TODO` 注释或空行差异属于正常现象。）

---

## Java / Rust 对照

写过 Spring 的话，把下面这段 Java 代码放在旁边对照看，概念一下子就能打通：

```java
interface Catalog {
    long price();
}

interface Shipping {
    long fee(long subtotal);
}

class Checkout {
    private final Catalog catalog;
    private final Shipping shipping;

    Checkout(Catalog catalog, Shipping shipping) {
        this.catalog = catalog;
        this.shipping = shipping;
    }

    long subtotal(long quantity) {
        return catalog.price() * quantity;
    }

    long total(long quantity) {
        long amount = subtotal(quantity);
        return amount + shipping.fee(amount);
    }

    String receipt(long quantity) {
        return "共 " + quantity + " 本，实付 " + total(quantity) + " 分";
    }
}
```

在这段代码里，`quantity` 是每笔订单随时在变的数据，调用方法时再传；而 `Catalog` 和 `Shipping` 是结账要用的协作者，构造对象时就注入进去。放到 Spring 容器里，我们可以用 `@Configuration` 同时装配出普通和包邮两个 `Checkout` Bean，共享同一个 `Catalog`（多实现之间需要靠 `@Qualifier("freeCheckout")` 按名字区分）：

```java
@Configuration
class StoreConfig {
    @Bean
    Catalog catalog() { return () -> 4000L; }

    @Bean
    Checkout standardCheckout(Catalog catalog) {
        return new Checkout(catalog, amount -> amount >= 10000 ? 0L : 600L);
    }

    @Bean
    Checkout freeCheckout(Catalog catalog) {
        return new Checkout(catalog, amount -> 0L);
    }
}
```

而在 Rust 中，标准语言本身不内置依赖注入容器，类似的抽象通常通过泛型 trait 参数（静态分发 `fn total<C: Catalog, S: Shipping>(c: &C, s: &S, quantity: u64) -> u64`）或 trait 对象（动态分发 `&dyn Shipping`）显式把实现传进函数调用链里。

| Blood | Spring / Java 中最接近的概念 | Rust 中最接近的概念 | 留心差别 |
|---|---|---|---|
| `service` | Java 接口 | `trait` | 定义一组操作契约，别和 Spring 的 `@Service` 注解搞混 |
| `layer` | 接口实现或装饰器 | `impl Trait for Type` | Blood 的 `layer` 可以继续 `needs` 下层实现，且不会全局注册实例 |
| `needs` | 构造器参数表达的依赖 | 泛型 trait 约束或显式参数 | 写在函数签名上，调用链中间漏了一环，编译期就会查出来 |
| `provide` | 工厂方法里挑选并组装具体对象 | 在调用点传入具体实现实例 | 只在紧随的代码块内生效，不像 Spring Bean 默认是全局单例 |
| `bundle` | 把一组常用依赖放一块的习惯 | 组合 trait（`trait A: B + C`）或类型别名 | 只是给成员起个合称，背后没有运行时容器 |

想了解更多细节，可以在终端跑一下 `blood guide effects`；Spring 这边可以参考官方的[构造器注入说明](https://docs.spring.io/spring-framework/reference/core/beans/dependencies/factory-collaborators.html)和 [@Bean 方法说明](https://docs.spring.io/spring-framework/reference/core/beans/java/bean-annotation.html)。

---

## 课后挑战

做完主流程后，试着继续在 `starter/` 里挑战下面三个练习：

1. **改用纯函数收据**：在 `starter/main.blood` 里用前面介绍过的 `format_receipt(quantity: u64, amount: u64) -> str` 替换掉需要 `CheckoutNeeds` 的 `receipt`。在 `starter/checkout_tests.blood` 写一条**不需要 `provide`** 的测试，验证 `format_receipt(2, 8600)` 返回 `"共 2 本，实付 8600 分"`，并跑 `blood run` 确认终端输出照旧。
2. **新增会员配送**：在 `starter/main.blood` 实现 `pub layer Shipping.Member: Shipping`——未满 `10000` 分只收 `300` 分，满额同样免运费；再定义一个包含 `Catalog.Store` 和 `Shipping.Member` 的 `bundle`。在不改动 `total` 的前提下，在 `checkout_tests.blood` 添加测试验证买 2 本实付 `8300` 分、买 3 本实付 `12000` 分。
3. **叠加上加急费**：在 `Shipping.Member` 外面再套一层 `Shipping.Express`（写成 `provide { MemberStore, Shipping.Express }`）。动手写测试前先心算一下答案——2 本应该是 `8500` 分，3 本是 `12200` 分。跑通 `blood test` 后试着用一句话解释：为什么 `Express` 里不用把免运费门槛再判断一遍？
