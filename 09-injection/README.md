# 09 · 给同一本书换运费

[目录](../README.md#已有章节) · [运行示例](../README.md#运行书里的小例子) · [上一章](../08-download/) · [下一章](../10-option-result/)

[用 needs 声明依赖](#用-needs-声明依赖) · [用 provide 选择实现](#用-provide-选择实现) · [Spring 构造器注入](#spring-构造器注入) · [源码和练习](#源码和练习)

哪怕你不靠任何第三方容器框架，Blood 本身的 `service`、`layer`、`needs` 和 `provide` 就能把依赖注入做得干脆利落（前面几章的测试里也用过 `provide` 替换内存文件系统或测试桩，不过这一章从零讲起，单独读也完全能看懂）。

假设一本书定价 4000 分，普通配送要收 600 分运费。用 `provide` 把运费策略换成包邮，算总价的函数依然是同一个 `total`：

```blood
test "one book with two shipping policies" {
    provide { Catalog.Store, Shipping.Standard } {
        assert total(1) == 4600
    }
    provide { Catalog.Store, Shipping.Free } {
        assert total(1) == 4000
    }
}
```

两段代码块都用 `Catalog.Store` 决定单价，唯一的区别只是替 `Shipping` 选了不同的实现，结账总价就正好相差 600 分。

## 买两本和买三本

在本章目录运行 `blood run`，会打印出买两本书时的两种收据：

```text
普通订单：共 2 本，实付 8600 分
包邮订单：共 2 本，实付 8000 分
```

要是把 [main.blood](main.blood) 里的两处 `receipt(2)` 都改成 `receipt(3)`，再跑一遍，两行就都会变成 `12000 分`——因为普通配送满 10000 分也会自动免运费。

为了把注意力集中在依赖装配上，这一章只算一种书、数量也取较小的正整数，暂不操心库存和金额溢出。

## 用 service 声明价格和运费

先把“查单价”和“算运费”两件事抽象成服务接口：

```blood
pub service Catalog {
    fn price() -> u64
}

pub service Shipping {
    fn fee(subtotal: u64) -> u64
}
```

`Catalog.price` 负责给出书的单价，`Shipping.fee` 接收小计金额并返回运费。至于最后到底按哪套规则算，全交给调用方去选实现。

## 用 layer 实现两种运费

契约定好了，接下来用 `layer` 写出具体实现：

```blood
pub layer Shipping.Standard: Shipping {
    fn fee(subtotal: u64) -> u64 {
        if subtotal >= 10000 { 0 } else { 600 }
    }
}

pub layer Shipping.Free: Shipping {
    fn fee(subtotal: u64) -> u64 { 0 }
}
```

冒号左边是这一层的名字，右边是它要实现的服务。`Shipping.Standard` 和 `Shipping.Free` 遵守同一份契约——前者看小计是否满 10000 分，后者不管买多少一律包邮。

打开[源码](main.blood)还能看到 `Catalog.Store`，它给出固定单价 `4000`。而在[测试文件](checkout_tests.blood)里，我们又另写了一个 `Catalog.Fixture`，单价定为 `5000`——这样买两本恰好踩在 `10000` 分的免运费门槛上，写测试时就不用去改线上商店的价格了。

顺便注意两点小细节：像 `Shipping.Standard` 这种带点号的名字，只是遵循 `服务名.实现名` 的命名习惯；另外，凡是要跨文件给测试用的实现，记得声明成 `pub`。在 Blood 0.0.23 里，如果把 `Shipping.Standard` 改成 `priv layer`，测试文件直接 `provide` 它时编译器会报 `privacy_violation`。

## 用 needs 声明依赖

先把源码里的 `CheckoutNeeds` 展开，看看这一串调用链里每个函数到底依赖谁：

```blood
priv fn subtotal(quantity: u64) -> u64 needs { Catalog } {
    Catalog.price() * quantity
}

priv fn total(quantity: u64) -> u64 needs { Catalog, Shipping } {
    let amount = subtotal(quantity)
    amount + Shipping.fee(amount)
}

priv fn receipt(quantity: u64) -> str needs { Catalog, Shipping } {
    "共 $quantity 本，实付 ${total(quantity)} 分"
}
```

画成调用树就很一目了然：

```text
receipt(2)                依赖 Catalog、Shipping
└── total(2)              依赖 Catalog、Shipping
    ├── subtotal(2)       只依赖 Catalog
    │   └── Catalog.price()
    └── Shipping.fee(8000)
```

`subtotal` 只查书价，所以只需要 `Catalog`；`total` 既要调 `subtotal` 又要算运费，于是把两个服务都写进 `needs`；`receipt` 表面上只是拼字符串，但插值里调了 `total`，也就同样需要把两个服务接进来。

好处在于：每个函数只要把自己的需要老老实实写在签名上，最外层的 `main` 一次性 `provide` 好，整条链就通了。

当然，如果一个函数本来只是想格式化收据，完全没必要把服务依赖背在身上——把算钱的部分提出来交给调用方，就能写出一个干干净净的纯函数：

```blood
priv fn format_receipt(quantity: u64, amount: u64) -> str {
    "共 $quantity 本，实付 $amount 分"
}
```

这样一来，测试 `format_receipt` 时连假的价格目录都不用准备，直接传两个数字就能测。

## 用 bundle 给一组依赖命名

如果好几个函数老是成双成对地用到同一批服务，写起来难免啰嗦。[源码](main.blood)里用 `bundle` 给这两组常客各自起了个好记的名字：

```blood
priv bundle CheckoutNeeds = { Catalog, Shipping }
priv bundle Store = { Catalog.Store, Shipping.Standard }
```

| 写在什么地方 | 展开之后相当于 | 回答的问题 |
|---|---|---|
| `needs { CheckoutNeeds }` | `needs { Catalog, Shipping }` | 调这个函数需要准备哪些服务？ |
| `provide { Store }` | `provide { Catalog.Store, Shipping.Standard }` | 这次打算选用哪一组具体实现？ |

语法上两边都是 `bundle`，只是按“需求”和“实现组合”分开起名，读起来更直观。`CheckoutNeeds` 只列出缺什么服务，不绑定具体规则；`Store` 则把普通商店那套实现打包好了。`bundle` 只是个干净的别名，背后不会暗中启动容器或扫描注解。

这里还有个小讲究：`total` 和 `receipt` 共用 `CheckoutNeeds` 很合适，但 `subtotal` 还是老实写 `needs { Catalog }`——否则别人写个单测只想测书价小计，却被迫还得塞一个运费服务进去。判断要不要打包成一个 `bundle`，最简单的标准就是问自己：“这些函数真的每次都必须同时用到这一整套依赖吗？”

## 用 provide 选择实现

```blood
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    provide { Store } {
        std.sys.Stdio.write_out("普通订单：${receipt(2)}\n")?
    }
    provide { Catalog.Store, Shipping.Free } {
        std.sys.Stdio.write_out("包邮订单：${receipt(2)}\n")?
    }
}
```

每个 `provide` 后面都跟着两对大括号：第一对用来挑实现，第二对圈出这组实现生效的作用域。第一笔订单按普通规则结算，第二笔保留同一家书店的价格目录，单把运费换成了包邮。出了这个代码块，选择就自动失效——所以两个 `receipt(2)` 写法一模一样，算出来的账却完全不同。

细心的你可能会问：为什么 `main` 的签名里只剩下 `needs { std.sys.Stdio }` 了？因为 `Catalog` 和 `Shipping` 已经在 `main` 内部通过 `provide` 自己搞定了，不必再往外要；只有打印还需要外层默认提供的标准输出。至于后面的 `fails { std.sys.IoError }`，则是说明写终端可能出 I/O 错，末尾的 `?` 会把它往外传。`needs` 管“执行条件”，`fails` 管“可能出的错”，各管各的，互不干扰。

## 测试免运费的临界值

回到刚刚提到的 `Catalog.Fixture`（单价 5000 分）。买两本正好凑够 10000 分包邮线，于是测试里只需换掉价格目录，运费照旧用 `Shipping.Standard`：

```blood
test "swap only the catalog to hit the threshold" {
    provide { Catalog.Fixture, Shipping.Standard } {
        assert total(2) == 10000
    }
}
```

跑一遍 `blood test`，再去看看 [checkout_tests.blood](checkout_tests.blood)。那里的 5 个测试分别覆盖了：最小依赖、`9999` 与 `10000` 的临界值、替换价格目录、同一函数切换运费策略，以及下面这个有意思的“套娃”玩法——加急配送。

### 在普通运费上加收加急费

```blood
priv layer Shipping.Express: Shipping needs { Shipping } {
    fn fee(subtotal: u64) -> u64 { Shipping.fee(subtotal) + 200 }
}
```

留意它自己既实现了 `Shipping`，签名里又写着 `needs { Shipping }`！当代码写成 `provide { Store, Shipping.Express }` 时，外层的 `Express` 里面调用 `Shipping.fee`，并不会死循环调自己，而是自动委托给下层的 `Standard`——就像 Java 里的装饰器模式（Decorator）包了一层 `Shipping delegate`。

| 购买数量 | 书本小计 | 基础运费 | 加急费 | 实付总额 |
|---|---:|---:|---:|---:|
| 2 | 8000 | 600 | 200 | 8800 |
| 3 | 12000 | 0 | 200 | 12200 |

这也说明了为什么包装层必须依托一个基础实现。哪怕把底下的基础层换成 `Shipping.Free`，这 200 分加急费照样会加上去。

## 检查缺失的依赖

依赖注入最怕跑到线上才报 `NullPointerException` 或找不到 Bean，而 Blood 在编译期就会把漏掉的服务拦下来。可以亲手试两个小实验（每次只改一处，跑完 `blood check` 记得撤销再试下一处）：

| 故意怎么改 | 编译器会在哪报错 | 修复思路 |
|---|---|---|
| 删掉 `receipt` 签名里的 `needs { CheckoutNeeds }` | `receipt` 里调用 `total(quantity)` 的那一行 | 把下游函数需要的服务补回签名 |
| 把 `main` 第一处 `provide { Store }` 改成 `provide { Catalog.Store }` | `main` 里调用 `receipt(2)` 的那一行 | 补齐 `Shipping.Standard` 或恢复 `Store` |

在 Blood 0.0.23 中，这两种漏配都会给出 `service_wiring` 诊断。排查时顺着报错指向的调用者看就行：如果它是个普通函数，检查签名上是不是少列了 `needs`；如果它是 `main` 或测试这种装配入口，检查 `provide` 里是不是漏选了对应实现。（一次编译可能只报出最先发现的那个缺口。）

## Spring 构造器注入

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

在这段代码里，`quantity` 是每笔订单随时在变的数据，调用方法时再传；而 `Catalog` 和 `Shipping` 是结账要用的协作者，构造对象时就注入进去。分清这两类参数，读 Blood 的 `needs` 就非常自然了。

放到 Spring 容器里，我们可以用 `@Configuration` 同时装配出普通和包邮两个 `Checkout` Bean，共享同一个 `Catalog`：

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

Spring 会自动把 `catalog()` 注入这两个工厂方法；如果别的地方只想要某一个 `Checkout`，就得靠 `@Qualifier("freeCheckout")` 按名字区分。

在 Java 这边，`Checkout` 的几个方法绑在一个类上，共享同一个对象的字段；Blood 示例里把它们拆成了独立函数，谁要用什么服务直接看签名上的 `needs`，在哪里生效直接看 `provide` 块，追踪起来反而更直接。而且在 Java 里写单测时通常可以直接 `new Checkout(...)` 而不必拉起整个 Spring 容器：

```java
var checkout = new Checkout(() -> 5000L, amount -> amount >= 10000 ? 0L : 600L);
assertEquals(10000L, checkout.total(2));
```

### Spring 与 Blood 对照

| Blood | Spring / Java 中最接近的概念 | 留心差别 |
|---|---|---|
| `service` | Java 接口 | 定义一组操作契约，别和 Spring 的 `@Service` 注解搞混 |
| `layer` | 接口实现或装饰器 | 可以继续 `needs` 下层实现，声明本身不会全局注册实例 |
| `needs` | 构造器参数表达的依赖 | 写在函数签名上，哪怕间接调用链少了一环，编译期也会查出来 |
| `provide` | 工厂方法里挑选并组装具体对象 | 只在紧随的代码块内生效，不需要按 Bean 名称去容器里找 |
| `bundle` | 把一组常用依赖放一块的习惯 | 只是给成员起个合称，没有对应的 Spring 注解 |

Spring 是在启动容器创建 Bean 时解析依赖，而 Blood 用 `blood check` 静态检查就能抓出漏配的服务；另外也要注意，Spring Bean 默认是全局单例作用域，这个直觉可不能直接套到作用域局部生效的 `provide` 上。

想了解更多细节，可以在终端跑一下 `blood guide effects`；Spring 这边可以参考官方的[构造器注入说明](https://docs.spring.io/spring-framework/reference/core/beans/dependencies/factory-collaborators.html)和 [@Bean 方法说明](https://docs.spring.io/spring-framework/reference/core/beans/java/bean-annotation.html)。

## 源码和练习

[完整示例](main.blood) · [五个测试](checkout_tests.blood)

1. **改用纯函数收据**：用前面介绍过的 `format_receipt` 换掉原来的 `receipt`。写一条不需要 `provide` 的测试，验证 `format_receipt(2, 8600)` 返回 `"共 2 本，实付 8600 分"`，并确保程序跑起来输出照旧。
2. **新增会员配送**：实现 `Shipping.Member`，未满 10000 分只收 300 分，满额同样免运费；再定义一个包含 `Catalog.Store` 和 `Shipping.Member` 的 `bundle`。在不改动 `total` 的前提下，验证买两本实付 `8300` 分、买三本实付 `12000` 分。
3. **叠加上加急费**：在 `Shipping.Member` 外面再套一层 `Shipping.Express`。动手写测试前先心算一下答案——两本应该是 `8500` 分，三本是 `12200` 分。试着用一句话解释，为什么 `Express` 里不用把免运费门槛再判断一遍？
